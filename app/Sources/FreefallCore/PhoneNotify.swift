import CryptoKit
import Foundation

/// Push to the phone when a task finishes, fails, stalls or waits for a yes.
/// Pure logic: what is said, the HTTP request each service wants, how its
/// answer is read, and when a task counts as stuck. The app decides when to
/// send (PhoneNotifier) and keeps the addresses in the Keychain.
///
/// Off by default. A push goes to a third party (Bark's server and Apple,
/// Feishu, or WeCom), so it carries words only: never a screenshot, never the
/// pairing key.
public enum PhoneNotify {
    public enum Channel: String, CaseIterable, Codable, Sendable {
        case off, bark, feishu, wecom

        public var title: String {
            switch self {
            case .off: return "关闭"
            case .bark: return "Bark"
            case .feishu: return "飞书机器人"
            case .wecom: return "企业微信机器人"
            }
        }

        /// Who receives the words of a push, for the note in Settings.
        public var recipient: String {
            switch self {
            case .off: return ""
            case .bark: return "Bark 的服务器（默认 api.day.app，或你自建的服务器）和 Apple 的推送服务"
            case .feishu: return "飞书的服务器，以及这个机器人所在的群"
            case .wecom: return "企业微信的服务器，以及这个机器人所在的群"
            }
        }

        /// The Keychain account that holds this channel's key or address.
        public var account: String? {
            switch self {
            case .off: return nil
            case .bark: return "FREEFLY_NOTIFY_BARK"
            case .feishu: return "FREEFLY_NOTIFY_FEISHU"
            case .wecom: return "FREEFLY_NOTIFY_WECOM"
            }
        }
    }

    /// Feishu's optional signing secret ("签名校验").
    public static let feishuSecretAccount = "FREEFLY_NOTIFY_FEISHU_SECRET"

    // MARK: - What is said

    public enum Event: Equatable, Sendable {
        case done(task: String, answer: String?)
        case failed(task: String, reason: String?)
        case stuck(task: String, why: StuckWatch.Reason)
        case confirm(summary: String)
        case test

        public var kind: String {
            switch self {
            case .done: return "done"
            case .failed: return "failed"
            case .stuck: return "stuck"
            case .confirm: return "confirm"
            case .test: return "test"
            }
        }
    }

    public struct Message: Equatable, Sendable {
        public var title: String
        public var body: String
        /// The phone remote page on the LAN, when it is on. Never with the key.
        public var link: String?
        /// A confirmation waits for seconds, not minutes.
        public var urgent: Bool
    }

    public static let maxTaskCharacters = 60
    public static let maxDetailCharacters = 120

    /// Cuts to `limit` characters on one line, with an ellipsis when cut.
    public static func clip(_ text: String, _ limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.count <= limit ? line : String(line.prefix(limit - 1)) + "…"
    }

    /// - Parameter details: false keeps the task's words, the answer and the
    ///   confirmation's words on this Mac; the push only says what happened.
    public static func message(_ event: Event, details: Bool, link: String?) -> Message {
        func named(_ task: String) -> String { details && !task.isEmpty ? "“\(clip(task, maxTaskCharacters))”" : "任务" }
        func detail(_ text: String?) -> String? {
            guard details, let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return clip(text, maxDetailCharacters)
        }
        switch event {
        case .done(let task, let answer):
            return Message(title: "自由飞：已完成", body: [named(task) + "做完了。", detail(answer)].compactMap { $0 }.joined(separator: "\n"),
                           link: link, urgent: false)
        case .failed(let task, let reason):
            return Message(title: "自由飞：出错了", body: [named(task) + "没有做完。", detail(reason)].compactMap { $0 }.joined(separator: "\n"),
                           link: link, urgent: false)
        case .stuck(let task, let why):
            let what: String
            switch why {
            case .quiet(let seconds): what = "已经 \(seconds) 秒没有进展"
            case .failures(let n): what = "连续 \(n) 步没有成功"
            }
            return Message(title: "自由飞：可能卡住了", body: named(task) + what + "，去看一眼。", link: link, urgent: false)
        case .confirm(let summary):
            let what = detail(summary).map { "要执行：\($0)" } ?? "有一步要你确认。"
            let how = link == nil ? "请回到电脑上确认，超时会自动放弃这一步。" : "点开在手机上确认，超时会自动放弃这一步。"
            return Message(title: "自由飞：等你确认", body: what + "\n" + how, link: link, urgent: true)
        case .test:
            return Message(title: "自由飞：测试推送", body: "收到这条，说明推送已经配好。", link: link, urgent: false)
        }
    }

    // MARK: - Requests

    public struct Request: Equatable, Sendable {
        public var url: URL
        public var headers: [String: String]
        public var body: Data
    }

    public enum SetupError: Error, Equatable, Sendable {
        case empty
        case badAddress
        /// A webhook over plain http would show the words to the network.
        case notHTTPS

        public var text: String {
            switch self {
            case .empty: return "还没有填地址或 key。"
            case .badAddress: return "地址或 key 的格式不对。"
            case .notHTTPS: return "地址必须以 https:// 开头。"
            }
        }
    }

    static func isLoopback(_ host: String) -> Bool { host == "127.0.0.1" || host == "localhost" || host == "::1" }

    /// https, or http to this Mac itself (a self-hosted relay, the tests).
    static func webURL(_ text: String) throws -> URLComponents {
        guard let c = URLComponents(string: text), let scheme = c.scheme?.lowercased(), let host = c.host, !host.isEmpty,
              scheme == "https" || scheme == "http" else { throw SetupError.badAddress }
        guard scheme == "https" || isLoopback(host) else { throw SetupError.notHTTPS }
        return c
    }

    static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    static let jsonHeaders = ["Content-Type": "application/json; charset=utf-8"]

    /// Bark. `target` is the device key, or the push address the Bark app
    /// shows ("https://api.day.app/KEY/..." or a self-hosted server's).
    public static func bark(target: String, message: Message) throws -> Request {
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw SetupError.empty }
        var server = "https://api.day.app"
        var key = t
        if t.contains("://") {
            let c = try webURL(t)
            guard let first = c.path.split(separator: "/").first else { throw SetupError.badAddress }
            key = String(first)
            server = "\(c.scheme!.lowercased())://\(c.host!)" + (c.port.map { ":\($0)" } ?? "")
        }
        guard key.count >= 8, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              let url = URL(string: server + "/push") else { throw SetupError.badAddress }
        var body: [String: Any] = ["device_key": key, "title": message.title, "body": message.body, "group": "自由飞"]
        if let link = message.link { body["url"] = link }
        if message.urgent { body["level"] = "timeSensitive" }
        return Request(url: url, headers: jsonHeaders, body: json(body))
    }

    /// Feishu's signature: HMAC-SHA256 with "timestamp\nsecret" as the key
    /// and an empty message, in Base64.
    public static func feishuSign(timestamp: Int, secret: String) -> String {
        let key = SymmetricKey(data: Data("\(timestamp)\n\(secret)".utf8))
        return Data(HMAC<SHA256>.authenticationCode(for: Data(), using: key)).base64EncodedString()
    }

    static func text(_ m: Message) -> String {
        [m.title, m.body, m.link].compactMap { $0 }.joined(separator: "\n")
    }

    /// Feishu custom bot. `webhook` is the address Feishu gives for the bot;
    /// `secret` only when "签名校验" is on for it.
    public static func feishu(webhook: String, secret: String?, message: Message, now: Date = Date()) throws -> Request {
        let t = webhook.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw SetupError.empty }
        guard let url = try webURL(t).url else { throw SetupError.badAddress }
        var body: [String: Any] = ["msg_type": "text", "content": ["text": text(message)]]
        if let secret = secret?.trimmingCharacters(in: .whitespacesAndNewlines), !secret.isEmpty {
            let ts = Int(now.timeIntervalSince1970)
            body["timestamp"] = String(ts)
            body["sign"] = feishuSign(timestamp: ts, secret: secret)
        }
        return Request(url: url, headers: jsonHeaders, body: json(body))
    }

    /// WeCom group bot. `target` is the webhook address, or only its key.
    public static func wecom(target: String, message: Message) throws -> Request {
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw SetupError.empty }
        var c: URLComponents
        if t.contains("://") {
            c = try webURL(t)
            guard c.queryItems?.contains(where: { $0.name == "key" && !($0.value ?? "").isEmpty }) ?? false else { throw SetupError.badAddress }
        } else {
            guard t.count >= 8, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { throw SetupError.badAddress }
            c = URLComponents(string: "https://qyapi.weixin.qq.com/cgi-bin/webhook/send")!
            c.queryItems = [URLQueryItem(name: "key", value: t)]
        }
        guard let url = c.url else { throw SetupError.badAddress }
        return Request(url: url, headers: jsonHeaders, body: json(["msgtype": "text", "text": ["content": text(message)]]))
    }

    public static func request(_ channel: Channel, target: String, secret: String?, message: Message, now: Date = Date()) throws -> Request {
        switch channel {
        case .off: throw SetupError.empty
        case .bark: return try bark(target: target, message: message)
        case .feishu: return try feishu(webhook: target, secret: secret, message: message, now: now)
        case .wecom: return try wecom(target: target, message: message)
        }
    }

    /// Reads a service's answer. nil: delivered. Otherwise why not, in words
    /// that never include the address.
    public static func failure(_ channel: Channel, status: Int, body: Data) -> String? {
        guard (200..<300).contains(status) else { return "服务器返回 \(status)" }
        let o = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        func int(_ k: String) -> Int? { (o[k] as? Int) ?? (o[k] as? NSNumber)?.intValue }
        let (code, okCode, why): (Int?, Int, String?)
        switch channel {
        case .off: return nil
        case .bark: (code, okCode, why) = (int("code"), 200, o["message"] as? String)
        case .feishu: (code, okCode, why) = (int("code") ?? int("StatusCode"), 0, (o["msg"] as? String) ?? (o["StatusMessage"] as? String))
        case .wecom: (code, okCode, why) = (int("errcode"), 0, o["errmsg"] as? String)
        }
        guard let code else { return "服务器的回答看不懂" }
        return code == okCode ? nil : "服务器拒绝了（\(code)）" + (why.map { "：\(clip($0, 80))" } ?? "")
    }

    // MARK: - Stuck

    /// A task counts as stuck when it is running, is not waiting for a yes,
    /// and either nothing happened for `quietSeconds` (no new step, no
    /// change of label, no task update) or its last `failedSteps` steps all
    /// failed. Reported once; progress arms it again.
    public struct StuckWatch: Equatable, Sendable {
        public static let quietSeconds: TimeInterval = 90
        public static let failedSteps = 3

        var run: String?
        var mark = ""
        var since = Date.distantPast
        var reported = false

        public init() {}

        public enum Reason: Equatable, Sendable {
            case quiet(seconds: Int)
            case failures(Int)
        }

        /// Call every few seconds.
        /// - Parameters:
        ///   - run: the running task's id, nil when none runs.
        ///   - mark: anything that changes when the task moves (step count, label, state).
        ///   - waiting: a confirmation is up: the task waits for the user, it is not stuck.
        ///   - recentFailures: how many of the newest steps failed in a row.
        /// - Returns: why it is stuck, the one time it should be reported.
        public mutating func check(run: String?, mark: String, waiting: Bool, recentFailures: Int, now: Date) -> Reason? {
            guard let run else {
                self = StuckWatch()
                return nil
            }
            if run != self.run {
                self = StuckWatch()
                self.run = run
                self.mark = mark
                since = now
            } else if mark != self.mark || waiting {
                self.mark = mark
                since = now
                // Progress arms it again; one more failure in a reported run of failures is not progress.
                if recentFailures < Self.failedSteps { reported = false }
            }
            guard !reported, !waiting else { return nil }
            if recentFailures >= Self.failedSteps {
                reported = true
                return .failures(recentFailures)
            }
            let quiet = now.timeIntervalSince(since)
            if quiet >= Self.quietSeconds {
                reported = true
                return .quiet(seconds: Int(quiet))
            }
            return nil
        }
    }
}
