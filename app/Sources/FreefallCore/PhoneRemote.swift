import CryptoKit
import Foundation

/// Phone remote: the rules of the small LAN HTTP service the app runs while
/// the "手机遥控" switch is on. Pure logic (pairing key, request parsing,
/// request signing, replay guard, the status the phone shows); the listener
/// itself is in the app (PhoneRemoteServer).
///
/// The pairing flow (QR code with the key in the URL fragment, a page the
/// phone opens on the same Wi-Fi, Host and Origin checks, a single POST /api)
/// follows VoiceBridge, MIT, Copyright (c) 2026 diegoyleowu
/// (github.com/diegoyleowu/VoiceBridge); see
/// docs/licenses/VoiceBridge-LICENSE.txt. Unlike VoiceBridge the
/// key itself is never sent: every request carries an HMAC made with it.
public enum PhoneRemote {
    /// VoiceBridge listens on 48627; this starts one above it so both can run.
    public static let firstPort = 48628
    /// How many ports above `firstPort` are tried when one is taken.
    public static let portTries = 10
    /// The largest request (headers and body) the listener reads.
    /// Typed text is sent whole on every correction, so this is not small.
    public static let maxRequestBytes = 96 * 1024
    public static let maxTextCharacters = 4000

    // MARK: - Pairing key

    /// 128 random bits as 32 hex characters.
    public static func newKey() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &g)) }.joined()
    }

    public static func isValidKey(_ key: String) -> Bool {
        key.count == 32 && key.allSatisfy { $0.isHexDigit }
    }

    /// The address in the QR code. The key is in the fragment: a browser never
    /// sends a fragment to the server, so it is not in any request line.
    public static func pairURL(ip: String, port: Int, key: String) -> String { "http://\(ip):\(port)/#\(key)" }

    /// 10/8, 172.16/12, 192.168/16: the only addresses the listener binds to.
    public static func isPrivateIPv4(_ ip: String) -> Bool {
        let p = ip.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard p.count == 4, p.allSatisfy({ $0.map { (0...255).contains($0) } ?? false }),
              let a = p[0], let b = p[1] else { return false }
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
    }

    /// Picks the address to bind from (interface name, IPv4) pairs: a private
    /// address on a Wi-Fi/Ethernet interface (`en*`), en0 first.
    public static func pickAddress(_ candidates: [(name: String, ip: String)]) -> String? {
        let usable = candidates.filter { $0.name.hasPrefix("en") && isPrivateIPv4($0.ip) }
        return (usable.first { $0.name == "en0" } ?? usable.first)?.ip
    }

    // MARK: - Signing

    /// What a request signs: the listener's boot id (so nothing recorded
    /// before a restart replays after it), the page's client id, its counter,
    /// and the body.
    public static func signature(key: String, boot: String, cid: String, n: Int64, body: Data) -> String {
        var message = Data("\(boot)\n\(cid)\n\(n)\n".utf8)
        message.append(body)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: Data(key.utf8)))
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in x.indices { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    // MARK: - HTTP

    public struct Request: Equatable, Sendable {
        public var method: String
        public var path: String
        /// Header names in lower case.
        public var headers: [String: String]
        public var body: Data
        public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
            self.method = method
            self.path = path
            self.headers = headers
            self.body = body
        }
    }

    public enum Parsed: Equatable, Sendable {
        case incomplete
        case bad
        case request(Request)
    }

    /// Parses what has arrived of one HTTP/1.1 request.
    public static func parse(_ data: Data) -> Parsed {
        guard data.count <= maxRequestBytes else { return .bad }
        guard let marker = data.range(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard let head = String(data: data[data.startIndex..<marker.lowerBound], encoding: .utf8) else { return .bad }
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return .bad }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            guard pair.count == 2 else { return .bad }
            let name = pair[0].lowercased()
            // A repeated Host, Origin or signing header is never honest.
            guard headers[name] == nil else { return .bad }
            headers[name] = pair[1].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil else { return .bad }
        let path = String(first[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        var size = 0
        if let raw = headers["content-length"] {
            guard let n = Int(raw), n >= 0, n <= maxRequestBytes else { return .bad }
            size = n
        }
        let body = data[marker.upperBound...]
        if body.count < size { return .incomplete }
        return .request(Request(method: String(first[0]), path: path, headers: headers, body: Data(body.prefix(size))))
    }

    /// The bytes one complete request at the start of `data` takes (headers,
    /// blank line and body), so a connection that stays open can read the
    /// next one after it. nil while it is incomplete or when it is bad.
    public static func requestLength(_ data: Data) -> Int? {
        guard case .request(let r) = parse(data), let marker = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        return data.distance(from: data.startIndex, to: marker.upperBound) + r.body.count
    }

    /// - Parameter keepAlive: the connection stays open for the next request,
    ///   so a phone does not open a new TCP connection for every poll (a lost
    ///   SYN on Wi-Fi stalls a new connection for a second or more).
    public static func response(status: Int, contentType: String, body: Data, keepAlive: Bool = false) -> Data {
        let reason = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found"][status] ?? "Error"
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\n"
            + "Cache-Control: no-store\r\nX-Frame-Options: DENY\r\nX-Content-Type-Options: nosniff\r\n"
            + "Referrer-Policy: no-referrer\r\nConnection: \(keepAlive ? "keep-alive" : "close")\r\n\r\n"
        return Data(head.utf8) + body
    }

    // MARK: - What the phone may ask

    public enum Action: Equatable, Sendable {
        case status
        /// `id`: made by the page for each send, so a retry starts nothing twice.
        case send(text: String, id: String)
        case stop
        case confirm(id: String, approve: Bool)
        /// "打字到电脑": type at the Mac's caret, correct it, press Return.
        case type(PhoneTyping.Request)
        /// The Mac puts its clipboard back after a paste, or not.
        case setClipboardRestore(Bool)

        public init?(_ a: [String: String]) {
            switch a["action"] {
            case "paste", "edit", "enter", "new":
                guard let r = PhoneTyping.Request(a) else { return nil }
                self = .type(r)
            case "set":
                guard let v = a["restoreClipboard"], v == "yes" || v == "no" else { return nil }
                self = .setClipboardRestore(v == "yes")
            case "status": self = .status
            case "stop": self = .stop
            case "send":
                let text = (a["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, text.count <= PhoneRemote.maxTextCharacters,
                      let id = a["id"], !id.isEmpty, id.count <= 64 else { return nil }
                self = .send(text: text, id: id)
            case "confirm":
                guard let id = a["confirm_id"], !id.isEmpty, id.count <= 128,
                      let approve = a["approve"], approve == "yes" || approve == "no" else { return nil }
                self = .confirm(id: id, approve: approve == "yes")
            default: return nil
            }
        }
    }

    public enum Verdict: Equatable, Sendable {
        /// The phone page: public, it holds no secret.
        case page
        case action(Action)
        /// 401: not signed with this key, signed for an earlier boot, or a
        /// counter already used. The answer names the boot id so an honest
        /// page signs again.
        case unauthorized
        case refused(Int)
    }

    /// Decides every request. One per listener: a new listener gets a new
    /// boot id, which makes everything signed for the old one worthless.
    public struct Gate: Sendable {
        public let key: String
        /// "ip:port", exactly what a phone on the LAN puts in Host.
        public let host: String
        public private(set) var boot: String
        var last: [String: Int64] = [:]
        var sent: [String] = []
        static let maxClients = 32

        public init(key: String, host: String, boot: String = PhoneRemote.newKey()) {
            self.key = key
            self.host = host
            self.boot = boot
        }

        public mutating func check(_ r: Request) -> Verdict {
            // A page on another site that points a name at this address (DNS
            // rebinding) arrives with that name in Host.
            guard r.headers["host"] == host else { return .refused(403) }
            if r.method == "GET" { return r.path == "/" || r.path == "/index.html" ? .page : .refused(404) }
            guard r.method == "POST", r.path == "/api" else { return .refused(404) }
            if let origin = r.headers["origin"], origin != "http://\(host)" { return .refused(403) }
            guard !r.body.isEmpty,
                  let cid = r.headers["x-cid"], (8...64).contains(cid.count), cid.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                  let n = r.headers["x-n"].flatMap({ Int64($0) }), n > 0,
                  let sig = r.headers["x-sig"] else { return .unauthorized }
            let want = PhoneRemote.signature(key: key, boot: boot, cid: cid, n: n, body: r.body)
            guard PhoneRemote.constantTimeEqual(sig, want) else { return .unauthorized }
            // Signed with the key from here on; a counter that does not grow is a replay.
            guard n > (last[cid] ?? 0) else { return .unauthorized }
            if last[cid] == nil, last.count >= Self.maxClients {
                // Forgetting one page's counter would let its old requests
                // replay, so forget everything: every page signs again.
                last.removeAll()
                boot = PhoneRemote.newKey()
                return .unauthorized
            }
            last[cid] = n
            guard let args = try? JSONDecoder().decode([String: String].self, from: r.body),
                  let action = Action(args) else { return .refused(400) }
            return .action(action)
        }

        /// True the first time a send id is seen.
        public mutating func firstSend(_ id: String) -> Bool {
            if sent.contains(id) { return false }
            sent.append(id)
            if sent.count > 64 { sent.removeFirst(sent.count - 64) }
            return true
        }
    }

    // MARK: - What the phone shows

    public enum Phase: String, Codable, Sendable {
        case idle, starting, thinking, working, waiting, paused, done, stopped, failed

        public var title: String {
            switch self {
            case .idle: return "空闲"
            case .starting: return "正在启动"
            case .thinking: return "正在思考"
            case .working: return "正在操作"
            case .waiting: return "等待你确认"
            case .paused: return "已暂停"
            case .done: return "已完成"
            case .stopped: return "已停止"
            case .failed: return "出错了"
            }
        }
    }

    /// One line for the phone from what the app knows.
    /// - Parameters:
    ///   - confirming: a confirmation is waiting on the Mac.
    ///   - pending: a request is waiting for the brain to connect.
    ///   - label: the brain's label, lower case ("thinking", "working", ...).
    ///   - taskState: the newest task's state (active, queued, done, stopped), nil when it is old news.
    ///   - problem: the newest answer card is a problem, not an answer.
    public static func phase(confirming: Bool, pending: Bool, label: String, taskState: String?, problem: Bool) -> Phase {
        if confirming || label == "waiting" { return .waiting }
        if pending { return .starting }
        switch label {
        case "thinking": return .thinking
        case "working": return .working
        case "paused": return .paused
        default: break
        }
        switch taskState {
        case "active": return .working
        case "queued": return .starting
        default: break
        }
        if problem { return .failed }
        switch taskState {
        case "done": return .done
        case "stopped": return .stopped
        default: return .idle
        }
    }

    public struct Status: Codable, Equatable, Sendable {
        public struct Task: Codable, Equatable, Sendable {
            public var title: String
            public var state: String
            public var seconds: Int
            public var steps: [String]
            public var notes: [String]
            public init(title: String, state: String, seconds: Int, steps: [String], notes: [String]) {
                self.title = title
                self.state = state
                self.seconds = seconds
                self.steps = steps
                self.notes = notes
            }
        }
        public struct Confirm: Codable, Equatable, Sendable {
            public var id: String
            public var summary: String
            public var remaining: Int
            public init(id: String, summary: String, remaining: Int) {
                self.id = id
                self.summary = summary
                self.remaining = remaining
            }
        }
        public var ok = true
        public var phase: Phase
        public var title: String
        /// The mode a new task runs in, in words ("演练", "后台", ...).
        public var mode: String
        public var task: Task?
        public var answer: String?
        public var problem: Bool
        public var confirm: Confirm?
        /// Why the last tap did nothing, when it did nothing.
        public var note: String?
        /// "打字到电脑": the Mac's frontmost app and the text being typed.
        public var typing: PhoneTyping.State?
        /// The answer to a typing request.
        public var reply: PhoneTyping.Reply?
        /// The newest run receipt (运行回执): text only, no typed text, no pictures.
        public var receipt: Receipts.Brief?
        public init(phase: Phase, mode: String, task: Task? = nil, answer: String? = nil, problem: Bool = false, confirm: Confirm? = nil) {
            self.phase = phase
            self.title = phase.title
            self.mode = mode
            self.task = task
            self.answer = answer
            self.problem = problem
            self.confirm = confirm
        }
    }
}
