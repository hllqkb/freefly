import AppKit
import ApplicationServices
import FreefallClient
import FreefallCore

/// "打字到电脑": types what the phone sends at the Mac's caret, replays
/// corrections as arrow keys, backspaces and a paste, and presses Return.
/// It uses the Accessibility grant Freefly already has; nothing here talks to
/// the brain or a model. The rules (what is typed where, when a text can
/// still be corrected) are in FreefallCore/PhoneTyping.swift.
///
/// Key replay and the clipboard keeper are ported from VoiceBridge-CC's
/// mac/main.swift, MIT, Copyright (c) 2026 diegoyleowu and Copyright (c) 2026
/// hllqkb (VoiceBridge-CC modifications); see
/// docs/licenses/VoiceBridge-LICENSE.txt.
final class PhoneTypist: ObservableObject {
    static let shared = PhoneTypist()

    /// Off: a paired phone can start tasks but cannot type into apps.
    @Published var on: Bool { didSet { store.set(on, forKey: "phoneTypingOn") } }
    /// After a paste, put back what the user had copied on the Mac.
    @Published var restoresClipboard: Bool { didSet { store.set(restoresClipboard, forKey: "phoneTypingRestoreClipboard") } }

    /// Stand-ins for the frontmost app, the Accessibility grant and the text
    /// field: with this set nothing touches the clipboard or posts a key.
    struct Dry {
        var front = PhoneTyping.Front(pid: 4242, name: "演练App", bundleID: "test.dryrun.app", window: 1)
        var trusted = true
        var field = ""
    }
    var dry: Dry?
    /// Freefly is running a task or waits for a yes.
    var agentBusy: () -> Bool = { false }
    /// Never receives typed text, only lengths and key counts.
    var log: (String) -> Void = { NSLog("Freefly phone typing: %@", $0) }
    /// The dry run's record of what the keys would have produced.
    var dryLog: (String) -> Void = { _ in }

    private let store: UserDefaults
    private var book: PhoneTyping.Book
    private var inflight: [String: [(PhoneTyping.Reply) -> Void]] = [:]
    private let injectQ = DispatchQueue(label: "ai.freefly.phone-typing")
    private let clipboard = ClipboardKeeper()
    private var windowCache: (pid: pid_t, token: Int?, at: Date)?

    init(store: UserDefaults = AppState.store) {
        self.store = store
        on = store.object(forKey: "phoneTypingOn") as? Bool ?? true
        restoresClipboard = store.object(forKey: "phoneTypingRestoreClipboard") as? Bool ?? true
        book = PhoneTyping.Book(boot: String(PhoneRemote.newKey().prefix(8)), ownBundleID: Bundle.main.bundleIdentifier ?? "ai.freefly.app")
    }

    // MARK: - The Mac as it is now

    /// - Parameter fresh: ask the app for its focused window now (before
    ///   typing); otherwise an answer up to 1.5 s old will do (a poll).
    func environment(fresh: Bool) -> PhoneTyping.Environment {
        if let dry { return PhoneTyping.Environment(front: dry.front, trusted: dry.trusted, agentBusy: agentBusy()) }
        var front: PhoneTyping.Front?
        if let a = NSWorkspace.shared.frontmostApplication {
            front = PhoneTyping.Front(pid: a.processIdentifier, name: a.localizedName ?? "", bundleID: a.bundleIdentifier ?? "",
                                      window: focusedWindow(a.processIdentifier, fresh: fresh))
        }
        return PhoneTyping.Environment(front: front, trusted: AXIsProcessTrusted(), agentBusy: agentBusy())
    }

    /// A number that changes when the app's focused window does. Asked only
    /// while a text is open or about to be.
    private func focusedWindow(_ pid: pid_t, fresh: Bool) -> Int? {
        if !fresh {
            guard book.current != nil else { return nil }
            if let c = windowCache, c.pid == pid, Date().timeIntervalSince(c.at) < 1.5 { return c.token }
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var value: CFTypeRef?
        var token: Int?
        if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
           let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
            token = Int(bitPattern: CFHash(value))
        }
        windowCache = (pid, token, Date())
        return token
    }

    /// What the phone shows: the frontmost app and the text being typed.
    func state() -> PhoneTyping.State {
        let env = environment(fresh: false)
        if book.refresh(env, now: Date()) { log("text closed: the Mac moved on") }
        return book.state(env, on: on, restoresClipboard: restoresClipboard)
    }

    // MARK: - Requests

    func handle(_ r: PhoneTyping.Request, done: @escaping (PhoneTyping.Reply) -> Void) {
        guard on else { return done(PhoneTyping.Reply(code: "off")) }
        if let saved = book.saved(r.id) { return done(saved) }
        // The same request again while its keys are still being posted.
        if inflight[r.id] != nil {
            inflight[r.id]?.append(done)
            return
        }
        inflight[r.id] = [done]
        func finish(_ reply: PhoneTyping.Reply, _ note: String = "") {
            log("\(r.kind.rawValue) \(note)-> \(reply.code)")
            for d in inflight.removeValue(forKey: r.id) ?? [] { d(reply) }
        }
        let env = environment(fresh: true)
        switch book.begin(r, env: env, now: Date()) {
        case .reply(let reply): finish(reply)
        case .copy(let text, let app, let request):
            let ok = dry != nil ? true : clipboard.put(text, transient: false, restore: false)
            if dry != nil { dryLog("clipboard only: \(text)") }
            finish(book.finishCopy(text: text, app: app, request: request, trusted: env.trusted, ok: ok, now: Date()), "chars=\(text.count) ")
        case .inject(let work):
            run(work) { [weak self] ok in
                guard let self else { return }
                finish(self.book.finish(work, ok: ok, now: Date()), work.steps.map(\.summary).joined(separator: ", ") + " ")
            }
        }
    }

    /// Replays steps into the frontmost app on a background queue (the main
    /// queue keeps answering polls). Stops if the frontmost app changes.
    private func run(_ w: PhoneTyping.Work, _ done: @escaping (Bool) -> Void) {
        if dry != nil {
            let ok = dry?.front.pid == w.pid
            if ok {
                let field = PhoneTyping.apply(w.steps, to: dry?.field ?? "")
                dry?.field = field
                dryLog("\(w.sid) \(w.steps.map(\.summary).joined(separator: ", ")) | field=\(field)\(w.request.kind != .enter && field != w.expect ? " MISMATCH expected \(w.expect)" : "")")
                if w.request.kind == .enter { dry?.field = "" }
            }
            DispatchQueue.main.async { done(ok) }
            return
        }
        let restore = restoresClipboard
        injectQ.async { [clipboard] in
            func frontStill() -> Bool {
                DispatchQueue.main.sync { NSWorkspace.shared.frontmostApplication?.processIdentifier == w.pid }
            }
            // Freefly's own input never answers its confirmation pill, and
            // its input tap does not take these keys for the user's.
            InjectedInput.shared.begin()
            defer { InjectedInput.shared.end() }
            var ok = frontStill()
            if ok {
                outer: for (i, step) in w.steps.enumerated() {
                    switch step {
                    case .keys(let key, let count):
                        for n in 0..<count {
                            if n > 0, n % 25 == 0, !frontStill() {
                                ok = false
                                break outer
                            }
                            Self.press(key.code, key.flags, hold: count == 1 ? 12000 : 1500, gap: Self.keyGapMicroseconds)
                        }
                    case .paste(let text):
                        guard frontStill(), DispatchQueue.main.sync(execute: { clipboard.put(text, transient: true, restore: restore) }) else {
                            ok = false
                            break outer
                        }
                        usleep(40000)
                        Self.press(9, .maskCommand)  // Command+V
                        // Let the app finish inserting before the caret is moved again.
                        if i < w.steps.count - 1 { usleep(UInt32(min(600_000, 150_000 + text.count * 400))) }
                        DispatchQueue.main.async { clipboard.scheduleRestore() }
                    }
                }
            }
            DispatchQueue.main.async { done(ok) }
        }
    }

    // MARK: - Keys

    /// Gap after each key press while replaying a correction.
    static let keyGapMicroseconds: UInt32 = 2500

    static let source: CGEventSource? = {
        let s = CGEventSource(stateID: .privateState)
        s?.userData = Freefall.eventTag
        s?.localEventsSuppressionInterval = 0
        return s
    }()

    static func press(_ code: CGKeyCode, _ flags: CGEventFlags, hold: UInt32 = 12000, gap: UInt32 = 0) {
        for down in [true, false] {
            if let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) {
                event.setIntegerValueField(.eventSourceUserData, value: Freefall.eventTag)
                event.flags = flags
                event.post(tap: .cghidEventTap)
            }
            if down { usleep(hold) }
        }
        if gap > 0 { usleep(gap) }
    }
}

private extension PhoneTyping.Key {
    var code: CGKeyCode {
        switch self {
        case .left: return 123
        case .right: return 124
        case .backspace: return 51
        case .return: return 36
        }
    }
    var flags: CGEventFlags {
        switch self {
        case .left, .right: return [.maskNumericPad, .maskSecondaryFn]
        case .backspace, .return: return []
        }
    }
}

/// Puts text on the clipboard for a paste and gives the user's previous
/// clipboard back shortly after. Main thread only.
final class ClipboardKeeper {
    private var saved: [[(NSPasteboard.PasteboardType, Data)]]?
    private var ourCount = -1
    private var generation = 0
    private var restoreWanted = true

    /// - Parameter transient: this text is only on the clipboard for an automatic paste.
    func put(_ text: String, transient: Bool, restore: Bool) -> Bool {
        let pb = NSPasteboard.general
        restoreWanted = restore
        if pb.changeCount != ourCount { saved = transient && restore ? snapshot(pb) : nil }
        if !transient { saved = nil }
        pb.clearContents()
        guard pb.setString(text, forType: .string) else { return false }
        // Convention (nspasteboard.org) so clipboard managers skip short-lived content.
        if transient { pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) }
        ourCount = transient ? pb.changeCount : -1
        generation += 1
        return true
    }

    private func snapshot(_ pb: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]]? {
        var total = 0
        var items: [[(NSPasteboard.PasteboardType, Data)]] = []
        for item in pb.pasteboardItems ?? [] {
            var entry: [(NSPasteboard.PasteboardType, Data)] = []
            for type in item.types {
                guard let d = item.data(forType: type) else { continue }
                total += d.count
                if total > 20_000_000 { return nil }
                entry.append((type, d))
            }
            items.append(entry)
        }
        return items
    }

    /// Restores the saved clipboard unless a newer paste or the user changed it meanwhile.
    func scheduleRestore(after delay: Double = 1.2) {
        guard restoreWanted else { return }
        let g = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let pb = NSPasteboard.general
            guard g == self.generation, let saved = self.saved, pb.changeCount == self.ourCount else { return }
            pb.clearContents()
            let items: [NSPasteboardItem] = saved.map { entry in
                let item = NSPasteboardItem()
                for (type, data) in entry { item.setData(data, forType: type) }
                return item
            }
            if !items.isEmpty { pb.writeObjects(items) }
            self.saved = nil
            self.ourCount = -1
        }
    }
}
