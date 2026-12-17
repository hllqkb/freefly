import AppKit
import Combine
import CoreImage
import FreefallClient
import FreefallCore
import Network

/// Phone remote: while the switch is on, a small HTTP service on this Mac's
/// Wi-Fi/Ethernet address only. A phone on the same network opens the page
/// from the QR code and can start a task, watch it, answer a confirmation and
/// stop. Nothing leaves the LAN; there is no account and no cloud.
///
/// The listener (NWListener bound to one LAN address, one request per
/// connection, the QR code from CoreImage) is adapted from VoiceBridge's
/// mac/main.swift, MIT, Copyright (c) 2026 diegoyleowu; see
/// docs/licenses/VoiceBridge-LICENSE.txt. The
/// rules it enforces are in FreefallCore/PhoneRemote.swift.
final class PhoneRemoteServer: ObservableObject {
    static let shared = PhoneRemoteServer()

    /// The switch. Off: nothing listens.
    @Published var on: Bool {
        didSet {
            store.set(on, forKey: "phoneRemoteOn")
            apply()
        }
    }
    /// "ip:port" while the listener is ready.
    @Published private(set) var address: String?
    /// Why it is on but not reachable, in words.
    @Published private(set) var problem: String?
    /// When a paired phone last asked for anything.
    @Published private(set) var phoneSeen: Date?
    @Published private(set) var key: String

    private let store: UserDefaults
    private weak var state: AppState?
    private var listener: NWListener?
    private var gate: PhoneRemote.Gate?
    private var ip = ""
    private var portOffset = 0
    private var openConnections = 0
    private var links: [ObjectIdentifier: Link] = [:]
    private var connectionSeq = 0
    /// The test mode logs every connection, to show they are reused.
    var logEveryConnection = false
    let typist: PhoneTypist
    static let maxConnections = 24
    private var watch: Timer?
    private var answerWatch: AnyCancellable?
    private var answerAt: Date?
    /// When the phone last started a task, and last pressed Stop.
    private(set) var sendAt: Date?
    private(set) var stopAt: Date?
    /// The confirmation whose countdown is paused for the phone, and since when.
    private var held: (id: String, since: Date, pushed: Bool)?
    /// How long a confirmation waits for a phone that is watching. The brain
    /// keeps its own request open for 60 s; this stays under it.
    static let phoneConfirmHold: TimeInterval = 40
    /// Reads this Mac's (interface, IPv4) pairs; replaced in tests.
    var addresses: () -> [(name: String, ip: String)] = PhoneRemoteServer.interfaceAddresses
    var log: (String) -> Void = { NSLog("Freefly phone remote: %@", $0) }

    init(store: UserDefaults = AppState.store, typist: PhoneTypist = .shared) {
        self.store = store
        self.typist = typist
        on = store.bool(forKey: "phoneRemoteOn")
        if let saved = store.string(forKey: "phoneRemoteKey"), PhoneRemote.isValidKey(saved) {
            key = saved
        } else {
            key = PhoneRemote.newKey()
            store.set(key, forKey: "phoneRemoteKey")
        }
    }

    /// Called once the app is up: from here on the switch decides.
    func attach(_ state: AppState) {
        self.state = state
        typist.agentBusy = { [weak self] in self?.agentBusy ?? false }
        answerWatch = state.$answer.dropFirst().sink { [weak self] _ in self?.answerAt = Date() }
        apply()
    }

    /// A new key: every phone paired before must scan again.
    func resetKey() {
        key = PhoneRemote.newKey()
        store.set(key, forKey: "phoneRemoteKey")
        phoneSeen = nil
        if let address, gate != nil { gate = PhoneRemote.Gate(key: key, host: address) }
    }

    var pairURL: String? {
        guard let address, let colon = address.lastIndex(of: ":"), let port = Int(address[address.index(after: colon)...]) else { return nil }
        return PhoneRemote.pairURL(ip: String(address[..<colon]), port: port, key: key)
    }

    var qrImage: NSImage? {
        guard let url = pairURL, let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(url.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let ci = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
        return NSImage(cgImage: cg, size: ci.extent.size)
    }

    // MARK: - Listener

    private func apply() {
        guard on, state != nil else {
            watch?.invalidate()
            watch = nil
            close()
            problem = nil
            return
        }
        if watch == nil {
            // The Mac changes network (or gets one): follow its address.
            watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.follow() }
        }
        follow()
    }

    private func follow() {
        let now = PhoneRemote.pickAddress(addresses()) ?? ""
        if now != ip || (listener == nil && !now.isEmpty) {
            ip = now
            portOffset = 0
            listen()
        }
        releaseHeldConfirm()
        closeStaleLinks()
    }

    private func close() {
        links.values.forEach { $0.c.cancel() }
        listener?.cancel()
        listener = nil
        gate = nil
        address = nil
        ip = ""
    }

    private func listen() {
        listener?.cancel()
        listener = nil
        gate = nil
        address = nil
        guard !ip.isEmpty else {
            problem = "这台 Mac 没有连上 Wi-Fi 或有线局域网。"
            return
        }
        guard portOffset < PhoneRemote.portTries, let port = NWEndpoint.Port(rawValue: UInt16(PhoneRemote.firstPort + portOffset)) else {
            problem = "端口 \(PhoneRemote.firstPort) 到 \(PhoneRemote.firstPort + PhoneRemote.portTries - 1) 都被占用了。"
            return
        }
        let params = NWParameters.tcp
        // Only this LAN address: not loopback, not every interface.
        params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(ip), port: port)
        // Each reply closes its connection from this side; without reuse a
        // restart finds the port held by sockets in TIME_WAIT.
        params.allowLocalEndpointReuse = true
        guard let service = try? NWListener(using: params) else {
            portOffset += 1
            listen()
            return
        }
        let host = "\(ip):\(port.rawValue)"
        listener = service
        service.stateUpdateHandler = { [weak self, weak service] s in
            guard let self, let service, self.listener === service else { return }
            switch s {
            case .ready:
                self.gate = PhoneRemote.Gate(key: self.key, host: host)
                self.address = host
                self.problem = nil
                self.log("listening on \(host)")
            case .failed(let error):
                self.log("listener on \(host) failed: \(error)")
                self.listener = nil
                self.address = nil
                self.portOffset += 1  // taken: try the next port
                self.listen()
            default: break
            }
        }
        service.newConnectionHandler = { [weak self] c in
            // A page polls with one connection at a time; a flood from the
            // LAN is dropped instead of piling up.
            guard let self, self.openConnections < Self.maxConnections else {
                c.cancel()
                return
            }
            self.openConnections += 1
            self.connectionSeq += 1
            let link = Link(c, self.connectionSeq)
            self.links[ObjectIdentifier(link)] = link
            c.stateUpdateHandler = { [weak self, weak link] s in
                guard let self, let link, !link.gone else { return }
                switch s {
                case .cancelled, .failed:
                    link.gone = true
                    self.openConnections -= 1
                    self.links.removeValue(forKey: ObjectIdentifier(link))
                    // How many requests one TCP connection carried: 1 means
                    // the phone is not reusing connections.
                    if link.requests > 1 || self.logEveryConnection { self.log("connection \(link.n) closed after \(link.requests) requests") }
                    if case .failed = s { c.cancel() }
                default: break
                }
            }
            // The phone's polls are small and frequent: no batching delay.
            c.start(queue: .main)
            self.read(link, Data())
        }
        service.start(queue: .main)
    }

    /// One TCP connection from a phone. It stays open between requests
    /// (HTTP keep-alive), so a poll does not need a new connection each time.
    final class Link {
        let c: NWConnection
        let n: Int
        var requests = 0
        var lastActive = Date()
        /// Bytes of a request have arrived and it is not answered yet.
        var busy = false
        var gone = false
        init(_ c: NWConnection, _ n: Int) {
            self.c = c
            self.n = n
        }
    }

    /// An open connection with nothing on it for this long is closed.
    static let idleSeconds: TimeInterval = 30
    /// A request that does not arrive whole, or is not answered, in this long.
    static let requestSeconds: TimeInterval = 15

    private func closeStaleLinks(now: Date = Date()) {
        for link in links.values where now.timeIntervalSince(link.lastActive) > (link.busy ? Self.requestSeconds : Self.idleSeconds) {
            link.c.cancel()
        }
    }

    private func read(_ link: Link, _ prior: Data) {
        if !prior.isEmpty, handle(link, prior) { return }
        link.c.receive(minimumIncompleteLength: 1, maximumLength: PhoneRemote.maxRequestBytes) { [weak self, weak link] chunk, _, _, error in
            guard let self, let link, let chunk, error == nil else {
                link?.c.cancel()
                return
            }
            // The clock for a whole request starts with its first byte.
            if !link.busy {
                link.busy = true
                link.lastActive = Date()
            }
            let data = prior + chunk
            if !self.handle(link, data) { self.receive(link, data) }
        }
    }

    /// More bytes of a request that has started.
    private func receive(_ link: Link, _ prior: Data) {
        link.c.receive(minimumIncompleteLength: 1, maximumLength: PhoneRemote.maxRequestBytes) { [weak self, weak link] chunk, _, _, error in
            guard let self, let link, let chunk, error == nil else {
                link?.c.cancel()
                return
            }
            let data = prior + chunk
            if !self.handle(link, data) { self.receive(link, data) }
        }
    }

    /// Answers the request at the start of `data` when it is complete.
    /// - Returns: false while more bytes are needed.
    private func handle(_ link: Link, _ data: Data) -> Bool {
        switch PhoneRemote.parse(data) {
        case .incomplete: return false
        case .bad: reply(link, 400, rest: nil)
        case .request(let r):
            link.requests += 1
            link.busy = true
            let used = PhoneRemote.requestLength(data) ?? data.count
            let rest = Data(data.dropFirst(used))
            // Kept open unless the phone asks otherwise.
            answer(link, r, rest: r.headers["connection"]?.lowercased() == "close" ? nil : rest)
        }
        return true
    }

    /// - Parameter rest: bytes that arrived after this request; nil closes the connection.
    private func reply(_ link: Link, _ status: Int, _ body: Data = Data(), type: String = "application/json; charset=utf-8", rest: Data?) {
        let keep = rest != nil && status != 400
        link.c.send(content: PhoneRemote.response(status: status, contentType: type, body: body, keepAlive: keep),
                    completion: .contentProcessed { [weak self, weak link] error in
                        guard let self, let link else { return }
                        guard keep, error == nil, let rest else {
                            link.c.cancel()
                            return
                        }
                        link.busy = false
                        link.lastActive = Date()
                        self.read(link, rest)
                    })
    }

    private func answer(_ link: Link, _ r: PhoneRemote.Request, rest: Data?) {
        guard var g = gate else {
            reply(link, 403, rest: nil)
            return
        }
        let verdict = g.check(r)
        gate = g
        switch verdict {
        case .page: reply(link, 200, PhoneRemotePage.data, type: "text/html; charset=utf-8", rest: rest)
        case .refused(let code): reply(link, code, rest: code == 404 ? rest : nil)
        case .unauthorized:
            let body = try? JSONSerialization.data(withJSONObject: ["code": "auth", "boot": g.boot])
            reply(link, 401, body ?? Data(), rest: rest)
        case .action(let action):
            perform(action) { [weak self, weak link] status in
                guard let self, let link, !link.gone else { return }
                self.reply(link, 200, (try? JSONEncoder().encode(status)) ?? Data(), rest: rest)
            }
        }
    }

    // MARK: - What a paired phone can do

    /// Freefly is acting, about to, or waits for a yes.
    var agentBusy: Bool {
        guard let state else { return false }
        if TaskBook.activeIndex(session: state.brainSession, in: state.tasks) != nil
            || state.overlay.model.confirm != nil || !state.pendingText.isEmpty { return true }
        if ["thinking", "working", "waiting"].contains(state.label.rawValue) { return true }
        // A task this phone just sent: the brain has not announced it yet.
        return sendAt.map { Date().timeIntervalSince($0) < 2 } ?? false
    }

    func perform(_ action: PhoneRemote.Action, done: @escaping (PhoneRemote.Status) -> Void) {
        guard let state else { return done(PhoneRemote.Status(phase: .idle, mode: "")) }
        if case .type(let request) = action {
            if phoneSeen.map({ Date().timeIntervalSince($0) > 5 }) ?? true { phoneSeen = Date() }
            typist.handle(request) { [weak self] reply in
                guard let self else { return }
                var status = self.snapshot(state)
                status.reply = reply
                done(status)
            }
            return
        }
        done(perform(action))
    }

    func perform(_ action: PhoneRemote.Action) -> PhoneRemote.Status {
        guard let state else { return PhoneRemote.Status(phase: .idle, mode: "") }
        if phoneSeen.map({ Date().timeIntervalSince($0) > 5 }) ?? true { phoneSeen = Date() }
        var note: String?
        switch action {
        case .status: break
        case .send(let text, let id):
            // Before the first-run disclosure is accepted nothing is sent to
            // a model; that page is answered on the Mac, not from a phone.
            guard state.disclosureAccepted else {
                note = "请先在电脑上完成首次设置，再从手机发任务。"
                break
            }
            // The same send again (a retry after a lost reply) starts nothing.
            if gate?.firstSend(id) ?? true {
                log("task from phone (\(text.count) characters)")
                sendAt = Date()
                let typing = state.draft  // what the user is typing on the Mac stays
                state.ask(text)
                state.draft = typing
            }
        case .stop:
            log("stop from phone")
            stopAt = Date()
            // A step waiting for a yes is answered no first: Stop from the
            // phone never leaves one that the Mac's countdown could still run.
            state.overlay.model.answerConfirm(false, source: .phone)
            held = nil
            state.stop()
        case .confirm(let id, let approve):
            let model = state.overlay.model
            if let c = model.confirm, c.id == id {
                model.answerConfirm(approve, source: .phone)
                // A yes in the first half second, or while Freefly is
                // posting input, does not count (BuddyModel.answerConfirm).
                if model.confirm != nil { note = "电脑还没准备好，请再点一次。" }
            } else {
                note = "这一步已经处理过或已超时。"
            }
            held = nil
        case .setClipboardRestore(let on):
            typist.restoresClipboard = on
        case .type: break  // answered when its keys are posted (perform(_:done:))
        }
        var status = snapshot(state)
        status.note = note
        status.receipt = ReceiptsModel.shared.brief  // read-only, cached: no file is read per request
        return status
    }

    private func snapshot(_ state: AppState) -> PhoneRemote.Status {
        let model = state.overlay.model
        let now = Date()
        var confirm: PhoneRemote.Status.Confirm?
        if let c = model.confirm {
            // A phone is watching: hold the countdown as a pointer resting
            // on the pill does, so there is time to read and tap.
            if held?.id != c.id, c.hoverStart == nil {
                model.hoverConfirm(true)
                held = (c.id, now, false)
            }
            var remaining = (model.confirm ?? c).remaining(at: BuddyModel.now)
            if let h = held, h.id == c.id { remaining += max(0, Self.phoneConfirmHold - now.timeIntervalSince(h.since)) }
            confirm = .init(id: c.id, summary: c.summary, remaining: Int(remaining.rounded(.up)))
        }
        var task: PhoneRemote.Status.Task?
        var taskState: String?
        if let t = state.tasks.first {
            let running = t.state == "active" || t.state == "queued"
            // An old finished task is history, not what the phone asked about.
            if running || (t.ended ?? t.started) >= (sendAt ?? now.addingTimeInterval(-600)) {
                taskState = t.state
                // "智谱额度用完，已换到火山方舟" leads the step list when the model changed.
                let switched = t.modelNotice.map { [$0] } ?? []
                task = .init(title: t.title, state: t.state, seconds: Int(t.duration),
                             steps: switched + t.steps.suffix(6).map { $0.text.isEmpty ? $0.line : $0.text },
                             notes: Array(t.notes.suffix(3)))
            }
        }
        let fresh = answerAt.map { $0 >= (sendAt ?? .distantPast) } ?? (sendAt == nil)
        let answer = fresh ? state.answer : nil
        let problem = answer != nil && state.answerIsProblem
        let pending = !state.pendingText.isEmpty
        let phase = PhoneRemote.phase(confirming: confirm != nil, pending: pending, label: state.label.rawValue,
                                      taskState: taskState, problem: problem)
        var status = PhoneRemote.Status(phase: phase, mode: state.effectiveMode.title, task: task, answer: answer, problem: problem, confirm: confirm)
        status.typing = typist.state()
        return status
    }

    /// A push about this confirmation is on its way to the phone: hold the
    /// countdown as for a phone that is watching, so there is time to open
    /// the page. Only while the page can be reached.
    func holdConfirmForPush(id: String) {
        guard address != nil, let model = state?.overlay.model, let c = model.confirm, c.id == id,
              held?.id != id, c.hoverStart == nil else { return }
        model.hoverConfirm(true)
        held = (id, Date(), true)
    }

    /// The page's address without the key, for a push: the phone that paired
    /// keeps the key itself, and a push passes through other companies.
    var pageURL: String? { address.map { "http://\($0)/" } }

    /// The hold ends when its time is up, or when the phone stopped asking.
    private func releaseHeldConfirm() {
        guard let h = held, let model = state?.overlay.model else { return }
        guard let c = model.confirm, c.id == h.id else {
            held = nil
            return
        }
        // A push takes a while to be opened: that hold does not need the page yet.
        let silent = !h.pushed && (phoneSeen.map { Date().timeIntervalSince($0) > 8 } ?? true)
        if Date().timeIntervalSince(h.since) >= Self.phoneConfirmHold || silent {
            model.hoverConfirm(false)
            held = (h.id, .distantPast, h.pushed)  // released; never held twice
        }
    }

    // MARK: - Addresses

    static func interfaceAddresses() -> [(name: String, ip: String)] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var found: [(name: String, ip: String)] = []
        var item = head
        while let node = item {
            defer { item = node.pointee.ifa_next }
            let flags = Int32(node.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0, (flags & IFF_LOOPBACK) == 0,
                  let addr = node.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found.append((String(cString: node.pointee.ifa_name), String(cString: host)))
        }
        return found
    }
}
