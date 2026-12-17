import AppKit
import Combine
import FreefallClient
import FreefallCore

/// Sends a push to the phone when a task finishes, is cut short, stalls, or
/// waits for a yes. Off until a channel is picked in Settings. What is said
/// and how each service is called is in FreefallCore/PhoneNotify.swift; this
/// class watches the app and decides when.
///
/// The channel's key or webhook address lives in the Keychain and is read
/// only to make the request. No log line, error text or published value
/// holds it.
final class PhoneNotifier: ObservableObject {
    static let shared = PhoneNotifier()

    @Published var channel: PhoneNotify.Channel {
        didSet {
            store.set(channel.rawValue, forKey: "notifyChannel")
            lastResult = nil
        }
    }
    /// On: a push names the task and quotes the answer, the reason or the
    /// step to confirm. Off: it only says what happened.
    @Published var details: Bool { didSet { store.set(details, forKey: "notifyDetails") } }
    /// How the last push went, in words for Settings.
    @Published private(set) var lastResult: String?
    /// Bumped when a key is saved or removed, so Settings looks again.
    @Published private(set) var secretsVersion = 0

    var readSecret: (String) -> String? = { KeychainStore.read(account: $0) }
    var hasSecret: (String) -> Bool = { KeychainStore.has(account: $0) }
    var saveSecret: (String, String) -> Bool = { KeychainStore.save($0, account: $1) }
    var deleteSecret: (String) -> Void = { KeychainStore.delete(account: $0) }
    /// POSTs a request and reports (HTTP status, body), or a transport error.
    var transport: (PhoneNotify.Request, @escaping (Result<(Int, Data), Error>) -> Void) -> Void = PhoneNotifier.post
    var log: (String) -> Void = { NSLog("Freefly phone push: %@", $0) }

    /// A finished task shorter than this is not worth a push, unless the
    /// phone started it.
    static let minDoneSeconds: TimeInterval = 15

    private let store: UserDefaults
    private weak var state: AppState?
    private weak var remote: PhoneRemoteServer?
    private var watches: Set<AnyCancellable> = []
    private var timer: Timer?
    private var seen: [String: String] = [:]
    private var confirmNotified: String?
    private var problemNotified: Date?
    private var answerAt: Date?
    private var stuck = PhoneNotify.StuckWatch()

    init(store: UserDefaults = AppState.store) {
        self.store = store
        channel = PhoneNotify.Channel(rawValue: store.string(forKey: "notifyChannel") ?? "") ?? .off
        details = store.object(forKey: "notifyDetails") as? Bool ?? true
    }

    func attach(_ state: AppState, remote: PhoneRemoteServer) {
        self.state = state
        self.remote = remote
        // History from before this launch is not news.
        for t in state.tasks { if let run = t.run { seen[run] = t.state } }
        // @Published reports before the value is stored: look on the next turn.
        state.$tasks.sink { [weak self] _ in DispatchQueue.main.async { self?.tasksChanged() } }.store(in: &watches)
        state.overlay.model.$confirm.sink { [weak self] _ in DispatchQueue.main.async { self?.confirmChanged() } }.store(in: &watches)
        state.$answer.dropFirst().sink { [weak self] _ in
            self?.answerAt = Date()
            DispatchQueue.main.async { self?.problemShown() }
        }.store(in: &watches)
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
    }

    // MARK: - Keys

    func hasTarget(_ channel: PhoneNotify.Channel) -> Bool { channel.account.map(hasSecret) ?? false }
    var hasFeishuSecret: Bool { hasSecret(PhoneNotify.feishuSecretAccount) }

    /// Saves after checking the shape, so a typo is named now and not at the first push.
    func saveTarget(_ text: String, for channel: PhoneNotify.Channel) -> String? {
        guard let account = channel.account else { return nil }
        do {
            _ = try PhoneNotify.request(channel, target: text, secret: nil, message: PhoneNotify.message(.test, details: false, link: nil))
        } catch {
            return (error as? PhoneNotify.SetupError)?.text ?? "地址或 key 的格式不对。"
        }
        guard saveSecret(text.trimmingCharacters(in: .whitespacesAndNewlines), account) else { return "无法存入钥匙串，请重试。" }
        secretsVersion += 1
        return nil
    }

    func saveFeishuSecret(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { deleteSecret(PhoneNotify.feishuSecretAccount) } else { _ = saveSecret(t, PhoneNotify.feishuSecretAccount) }
        secretsVersion += 1
    }

    func removeTarget(_ channel: PhoneNotify.Channel) {
        guard let account = channel.account else { return }
        deleteSecret(account)
        if channel == .feishu { deleteSecret(PhoneNotify.feishuSecretAccount) }
        secretsVersion += 1
    }

    // MARK: - Sending

    func sendTest() { send(.test) }

    func send(_ event: PhoneNotify.Event) {
        guard channel != .off, let account = channel.account else { return }
        let channel = channel
        let link = (remote?.on ?? false) ? remote?.pageURL : nil
        let message = PhoneNotify.message(event, details: details, link: link)
        let request: PhoneNotify.Request
        do {
            let secret = channel == .feishu ? readSecret(PhoneNotify.feishuSecretAccount) : nil
            request = try PhoneNotify.request(channel, target: readSecret(account) ?? "", secret: secret, message: message)
        } catch {
            finish(event, channel, (error as? PhoneNotify.SetupError)?.text ?? "地址或 key 的格式不对。")
            return
        }
        transport(request) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let (status, body)): self?.finish(event, channel, PhoneNotify.failure(channel, status: status, body: body))
                // The system's error text can quote the address: say only that it failed.
                case .failure(let error): self?.finish(event, channel, "连不上推送服务（\((error as NSError).domain) \((error as NSError).code)）")
                }
            }
        }
    }

    private func finish(_ event: PhoneNotify.Event, _ channel: PhoneNotify.Channel, _ failure: String?) {
        log("\(event.kind) via \(channel.rawValue): \(failure ?? "delivered")")
        lastResult = failure.map { "没发出去：\($0)" } ?? "已送达（\(Self.clock.string(from: Date()))）"
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func post(_ r: PhoneNotify.Request, done: @escaping (Result<(Int, Data), Error>) -> Void) {
        var q = URLRequest(url: r.url, timeoutInterval: 10)
        q.httpMethod = "POST"
        r.headers.forEach { q.setValue($1, forHTTPHeaderField: $0) }
        q.httpBody = r.body
        session.dataTask(with: q) { data, response, error in
            if let error { return done(.failure(error)) }
            done(.success(((response as? HTTPURLResponse)?.statusCode ?? 0, data ?? Data())))
        }.resume()
    }

    /// No cookies, no cache, nothing kept on disk.
    static let session = URLSession(configuration: .ephemeral)

    // MARK: - When

    private func tasksChanged() {
        guard let state else { return }
        for t in state.tasks.prefix(8) {
            guard let run = t.run else { continue }
            let before = seen[run]
            seen[run] = t.state
            // New since launch (nil: it ended before it was ever seen running) and just ended.
            guard before == nil || before == "active" || before == "queued" else { continue }
            guard t.state == "done" || t.state == "stopped" else { continue }
            // The first-run practice and the first look show their own result.
            guard channel != .off, state.forcedMode == nil else { continue }
            let fromPhone = remote?.sendAt.map { t.started >= $0.addingTimeInterval(-1) } ?? false
            if t.state == "done" {
                guard fromPhone || t.duration >= Self.minDoneSeconds else { continue }
                // The answer card lands a moment after the task closes.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.send(.done(task: t.title, answer: self?.words(since: t.started, problem: false) ?? t.notes.last))
                }
            } else {
                // Stop pressed on the phone a moment ago: the phone knows.
                if let stop = remote?.stopAt, Date().timeIntervalSince(stop) < 5 { continue }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.send(.failed(task: t.title, reason: self?.words(since: t.started, problem: true) ?? t.notes.last))
                }
            }
        }
        if seen.count > 400 { seen = seen.filter { $0.value == "active" || $0.value == "queued" } }
    }

    /// The answer card's text when it was written during this task.
    private func words(since: Date, problem: Bool) -> String? {
        guard let state, let at = answerAt, at >= since, state.answerIsProblem == problem else { return nil }
        return state.answer
    }

    private func confirmChanged() {
        guard let state, channel != .off, let c = state.overlay.model.confirm, c.id != confirmNotified else { return }
        confirmNotified = c.id
        remote?.holdConfirmForPush(id: c.id)
        send(.confirm(summary: c.summary))
    }

    /// A request from the phone that never became a task (a missing
    /// permission, a brain that cannot be reached): the reason is on the
    /// Mac's answer card, and the phone should hear it.
    private func problemShown() {
        guard let state, channel != .off, state.answerIsProblem,
              TaskBook.activeIndex(session: state.brainSession, in: state.tasks) == nil,
              let sent = remote?.sendAt, Date().timeIntervalSince(sent) < 20, problemNotified != sent else { return }
        problemNotified = sent
        send(.failed(task: "", reason: state.answer))
    }

    private func tick() {
        guard let state, channel != .off, state.forcedMode == nil else { return }
        let model = state.overlay.model
        // This session's running task only: a record a crashed run left "active" never moves.
        let t = TaskBook.activeIndex(session: state.brainSession, in: state.tasks).map { state.tasks[$0] }
        let waiting = model.confirm != nil || state.label == .waiting || state.label == .paused
        var failures = 0
        for s in (t?.steps ?? []).reversed() {
            if s.ok { break }
            failures += 1
        }
        let mark = "\(t?.steps.count ?? 0)|\(t?.notes.count ?? 0)|\(state.label.rawValue)"
        if let why = stuck.check(run: t?.run ?? t?.id, mark: mark, waiting: waiting, recentFailures: failures, now: Date()), let t {
            send(.stuck(task: t.title, why: why))
        }
    }
}
