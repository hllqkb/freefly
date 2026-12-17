import Foundation

/// "打字到电脑": text dictated on the phone is typed at the Mac's caret, and
/// what was typed can still be corrected from the phone. Pure logic: the text
/// diff, the key steps that replay it, and the book of what was typed where.
/// The app posts the keys and owns the clipboard (PhoneTypist).
///
/// Ported from VoiceBridge-CC (mac/EditPlan.swift and the session handling
/// in mac/main.swift), MIT, Copyright (c) 2026 diegoyleowu and Copyright (c)
/// 2026 hllqkb (VoiceBridge-CC modifications); see
/// docs/licenses/VoiceBridge-LICENSE.txt.
public enum PhoneTyping {
    /// The longest text one request may carry, in UTF-8 bytes.
    public static let maxTextBytes = 48000
    /// A typed text can be corrected for this long after its last change.
    public static let idleSeconds: TimeInterval = 600

    // MARK: - Text diff (VoiceBridge-CC EditPlan.swift)

    /// How to turn `old` into `new` when the caret sits at the END of `old`:
    /// move left `suffix` times, press backspace `delete` times, insert
    /// `insert`, then move right `suffix` times to get back to the end. All
    /// counts are in Swift `Character`s (grapheme clusters), which is what one
    /// arrow-key press or one backspace covers in a standard text field.
    public struct EditPlan: Equatable, Sendable {
        public var suffix: Int
        public var delete: Int
        public var insert: String
        public init(suffix: Int, delete: Int, insert: String) {
            self.suffix = suffix
            self.delete = delete
            self.insert = insert
        }
        public var isNoop: Bool { delete == 0 && insert.isEmpty }
        /// Number of key presses the plan needs (the insert counts as one paste).
        public var keyCount: Int { isNoop ? 0 : suffix * 2 + delete + (insert.isEmpty ? 0 : 1) }
    }

    /// "\r\n" is a single Character in Swift but two caret steps in most apps,
    /// so every text is normalised to "\n" before it is stored or diffed.
    public static func normalizeNewlines(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Minimal single-range diff: longest common prefix and suffix, replace the middle.
    public static func editPlan(old: String, new: String) -> EditPlan {
        let a = Array(old), b = Array(new)
        var p = 0
        while p < a.count, p < b.count, a[p] == b[p] { p += 1 }
        var s = 0
        while s < a.count - p, s < b.count - p, a[a.count - 1 - s] == b[b.count - 1 - s] { s += 1 }
        return EditPlan(suffix: s, delete: a.count - p - s, insert: String(b[p..<(b.count - s)]))
    }

    /// Replays a plan on a model text field (caret starts at the end). Used by
    /// tests and by the dry run to show what the keystrokes would produce.
    public static func applyPlan(_ plan: EditPlan, to old: String) -> (text: String, caretAtEnd: Bool) {
        var buf = Array(old)
        var caret = buf.count
        if plan.isNoop { return (old, true) }
        for _ in 0..<plan.suffix where caret > 0 { caret -= 1 }
        for _ in 0..<plan.delete where caret > 0 {
            caret -= 1
            buf.remove(at: caret)
        }
        let ins = Array(plan.insert)
        buf.insert(contentsOf: ins, at: caret)
        caret += ins.count
        for _ in 0..<plan.suffix where caret < buf.count { caret += 1 }
        return (String(buf), caret == buf.count)
    }

    // MARK: - Key steps

    public enum Key: String, Sendable {
        case left, right, backspace, `return`
    }

    public enum Step: Equatable, Sendable {
        case keys(Key, Int)
        /// Put on the clipboard and paste (Command+V).
        case paste(String)

        /// For the log: never the text itself, only its length.
        public var summary: String {
            switch self {
            case .keys(let k, let n): return "\(k.rawValue) x\(n)"
            case .paste(let s): return "paste \(s.count) chars"
            }
        }
    }

    public static func steps(for plan: EditPlan) -> [Step] {
        var out: [Step] = []
        if plan.isNoop { return out }
        if plan.suffix > 0 { out.append(.keys(.left, plan.suffix)) }
        if plan.delete > 0 { out.append(.keys(.backspace, plan.delete)) }
        if !plan.insert.isEmpty { out.append(.paste(plan.insert)) }
        if plan.suffix > 0 { out.append(.keys(.right, plan.suffix)) }
        return out
    }

    /// Replays steps on a model text field whose caret is at the end.
    public static func apply(_ steps: [Step], to old: String) -> String {
        var buf = Array(old)
        var caret = buf.count
        for step in steps {
            switch step {
            case .keys(.left, let n): caret = max(0, caret - n)
            case .keys(.right, let n): caret = min(buf.count, caret + n)
            case .keys(.backspace, let n):
                for _ in 0..<n where caret > 0 {
                    caret -= 1
                    buf.remove(at: caret)
                }
            case .keys(.return, _): break
            case .paste(let s):
                let ins = Array(s)
                buf.insert(contentsOf: ins, at: caret)
                caret += ins.count
            }
        }
        return String(buf)
    }

    // MARK: - What the phone asks

    public struct Request: Equatable, Sendable {
        public enum Kind: String, Sendable {
            case paste, edit, enter
            /// End the current text; what comes next starts a new one.
            case new
        }
        public var kind: Kind
        /// Made by the page for each operation, so a retry types nothing twice.
        public var id: String
        public var text: String?
        public var sid: String?
        public var base: Int?

        public init(kind: Kind, id: String, text: String? = nil, sid: String? = nil, base: Int? = nil) {
            self.kind = kind
            self.id = id
            self.text = text
            self.sid = sid
            self.base = base
        }

        public init?(_ a: [String: String]) {
            guard let kind = Kind(rawValue: a["action"] ?? ""), let id = a["id"], !id.isEmpty, id.count <= 64 else { return nil }
            self.init(kind: kind, id: id, text: a["text"], sid: a["sid"], base: a["base"].flatMap { Int($0) })
        }
    }

    /// The frontmost app on the Mac, as far as typing cares.
    public struct Front: Equatable, Sendable {
        public var pid: Int32
        public var name: String
        public var bundleID: String
        /// Identifies the focused window; nil when the app does not say.
        public var window: Int?
        public init(pid: Int32, name: String, bundleID: String, window: Int? = nil) {
            self.pid = pid
            self.name = name
            self.bundleID = bundleID
            self.window = window
        }
    }

    public struct Environment: Equatable, Sendable {
        public var front: Front?
        /// Accessibility is granted, so keys can be posted.
        public var trusted: Bool
        /// Freefly is running a task or waiting for a yes: its own input and
        /// the phone's would land in the same app.
        public var agentBusy: Bool
        public init(front: Front?, trusted: Bool, agentBusy: Bool = false) {
            self.front = front
            self.trusted = trusted
            self.agentBusy = agentBusy
        }
    }

    /// Apps a paste makes no sense in (the desktop, the lock screen, a
    /// password prompt of the system).
    public static let blockedBundleIDs: Set<String> = [
        "com.apple.finder", "com.apple.systempreferences", "com.apple.loginwindow",
        "com.apple.SecurityAgent", "com.apple.ScreenSaver.Engine",
    ]

    public static func isReady(_ env: Environment, ownBundleID: String) -> Bool {
        guard let f = env.front, env.trusted else { return false }
        return !blockedBundleIDs.contains(f.bundleID) && f.bundleID != ownBundleID
    }

    // MARK: - What the phone is told

    public struct Reply: Codable, Equatable, Sendable {
        public var ok: Bool
        /// pasted, copied, no_ax, edited, enter_pressed, session_closed,
        /// expired, closed, conflict, interrupted, split_text,
        /// clipboard_busy, invalid, busy, off.
        public var code: String
        /// The app it went to.
        public var arg: String
        public var sid: String?
        public init(ok: Bool = false, code: String, arg: String = "", sid: String? = nil) {
            self.ok = ok
            self.code = code
            self.arg = arg
            self.sid = sid
        }
    }

    public struct Session: Codable, Equatable, Sendable {
        public var sid: String
        public var app: String
        /// Everything typed into this target since it got focus. The Mac's
        /// caret is assumed to sit right after it.
        public var text: String
        public var v: Int
        public var t: Double
    }

    public struct Ended: Codable, Equatable, Sendable {
        public var sid: String
        public var app: String
        public var text: String
        /// switched, window, entered, manual, idle, copied, busy.
        public var reason: String
        public var t: Double
        public var end: Double
    }

    public struct State: Codable, Equatable, Sendable {
        public var boot: String
        public var on: Bool
        public var front: String
        public var ready: Bool
        /// will_paste, no_autopaste, no_ax, busy, off.
        public var hint: String
        /// The Mac puts its own clipboard back after a paste.
        public var clip: Bool
        public var sess: Session?
        public var hist: [Ended]
    }

    /// Keys to post for one request; `Book.finish` turns the outcome into the reply.
    public struct Work: Equatable, Sendable {
        public var request: Request
        public var steps: [Step]
        public var pid: Int32
        public var app: String
        public var sid: String
        /// What the field holds once the steps ran.
        public var expect: String
    }

    public enum Outcome: Equatable, Sendable {
        case reply(Reply)
        case inject(Work)
        /// Keys cannot be posted: leave the text on the clipboard for a manual paste.
        case copy(text: String, app: String, request: Request)
    }

    // MARK: - The book

    /// Who typed what where. One open text at a time; it ends when the Mac's
    /// frontmost app or window changes, on Enter, or when the phone says so.
    public struct Book: Sendable {
        public let boot: String
        public let ownBundleID: String
        public private(set) var current: Session?
        public private(set) var ended: [Ended] = []
        var pid: Int32 = 0
        var window: Int?
        var last = Date.distantPast
        var counter = 0
        var recent: [String: Reply] = [:]
        var recentOrder: [String] = []

        public init(boot: String, ownBundleID: String) {
            self.boot = boot
            self.ownBundleID = ownBundleID
        }

        static func ms(_ d: Date) -> Double { (d.timeIntervalSince1970 * 1000).rounded() }

        /// The reply already given to this id (a retry after a lost answer).
        public func saved(_ id: String) -> Reply? { recent[id] }

        mutating func remember(_ id: String, _ reply: Reply) -> Reply {
            recent[id] = reply
            recentOrder.append(id)
            if recentOrder.count > 300 { recent.removeValue(forKey: recentOrder.removeFirst()) }
            return reply
        }

        /// Why the open text can no longer be corrected, or nil if it still can.
        func staleReason(_ env: Environment, now: Date) -> String? {
            guard current != nil else { return nil }
            guard let f = env.front, f.pid == pid else { return "switched" }
            if env.agentBusy { return "busy" }
            if now.timeIntervalSince(last) > PhoneTyping.idleSeconds { return "idle" }
            // Only when both lookups succeeded: some apps do not expose a focused window.
            if let was = window, let now = f.window, was != now { return "window" }
            return nil
        }

        public mutating func close(_ reason: String, now: Date) {
            guard let s = current else { return }
            current = nil
            if !s.text.isEmpty {
                ended.append(Ended(sid: s.sid, app: s.app, text: s.text, reason: reason, t: s.t, end: Self.ms(now)))
                if ended.count > 30 { ended.removeFirst(ended.count - 30) }
            }
        }

        /// Re-checks the open text against the frontmost app and window.
        /// - Returns: true when it was closed.
        @discardableResult
        public mutating func refresh(_ env: Environment, now: Date) -> Bool {
            guard let reason = staleReason(env, now: now) else { return false }
            close(reason, now: now)
            return true
        }

        public func state(_ env: Environment, on: Bool, restoresClipboard: Bool) -> State {
            let ready = on && !env.agentBusy && PhoneTyping.isReady(env, ownBundleID: ownBundleID)
            let hint = !on ? "off" : env.agentBusy ? "busy" : !env.trusted ? "no_ax" : ready ? "will_paste" : "no_autopaste"
            return State(boot: boot, on: on, front: env.front?.name ?? "", ready: ready, hint: hint, clip: restoresClipboard,
                         sess: current, hist: Array(ended.suffix(3)))
        }

        public mutating func begin(_ r: Request, env: Environment, now: Date) -> Outcome {
            if let saved = recent[r.id] { return .reply(saved) }
            refresh(env, now: now)
            // Never while Freefly itself is acting: two hands on one keyboard.
            if env.agentBusy, r.kind != .new { return .reply(remember(r.id, Reply(code: "busy"))) }
            let ready = PhoneTyping.isReady(env, ownBundleID: ownBundleID)
            let front = env.front
            switch r.kind {
            case .new:
                close("manual", now: now)
                return .reply(remember(r.id, Reply(ok: true, code: "session_closed")))
            case .paste:
                guard let raw = r.text, !raw.isEmpty, raw.utf8.count <= PhoneTyping.maxTextBytes else {
                    return .reply(remember(r.id, Reply(code: "split_text")))
                }
                let text = PhoneTyping.normalizeNewlines(raw)
                guard ready, let f = front else { return .copy(text: text, app: front?.name ?? "", request: r) }
                if current == nil {
                    counter += 1
                    current = Session(sid: "\(boot)-\(counter)", app: f.name, text: "", v: 0, t: Self.ms(now))
                    pid = f.pid
                    window = f.window
                }
                current!.text += text
                current!.v += 1
                last = now
                return .inject(Work(request: r, steps: [.paste(text)], pid: f.pid, app: f.name, sid: current!.sid, expect: current!.text))
            case .edit:
                guard let s = current, r.sid == s.sid, ready, let f = front else {
                    // Not editable any more: make that final so phone and Mac agree.
                    if let s = current, r.sid == s.sid { close("switched", now: now) }
                    return .reply(remember(r.id, Reply(code: "closed")))
                }
                // Not remembered: the phone syncs and sends a new edit.
                guard r.base == s.v else { return .reply(Reply(code: "conflict")) }
                guard let raw = r.text, raw.utf8.count <= PhoneTyping.maxTextBytes else {
                    return .reply(remember(r.id, Reply(code: "split_text")))
                }
                let text = PhoneTyping.normalizeNewlines(raw)
                let plan = PhoneTyping.editPlan(old: s.text, new: text)
                if plan.isNoop { return .reply(remember(r.id, Reply(ok: true, code: "edited", arg: f.name, sid: s.sid))) }
                current!.text = text
                current!.v += 1
                last = now
                return .inject(Work(request: r, steps: PhoneTyping.steps(for: plan), pid: f.pid, app: f.name, sid: s.sid, expect: text))
            case .enter:
                // Enter only follows text this phone typed into this window.
                guard let s = current, r.sid == s.sid, ready, let f = front else {
                    return .reply(remember(r.id, Reply(code: "expired")))
                }
                return .inject(Work(request: r, steps: [.keys(.return, 1)], pid: f.pid, app: f.name, sid: s.sid, expect: s.text))
            }
        }

        /// - Parameter ok: every key was posted while the app stayed in front.
        public mutating func finish(_ w: Work, ok: Bool, now: Date) -> Reply {
            guard ok else {
                if current?.sid == w.sid { close("switched", now: now) }
                return remember(w.request.id, Reply(code: "interrupted", arg: w.app))
            }
            switch w.request.kind {
            case .paste: return remember(w.request.id, Reply(ok: true, code: "pasted", arg: w.app, sid: w.sid))
            case .edit: return remember(w.request.id, Reply(ok: true, code: "edited", arg: w.app, sid: w.sid))
            case .enter:
                if current?.sid == w.sid { close("entered", now: now) }
                return remember(w.request.id, Reply(ok: true, code: "enter_pressed", arg: w.app))
            case .new: return remember(w.request.id, Reply(ok: true, code: "session_closed"))
            }
        }

        /// - Parameter ok: the text is on the Mac's clipboard.
        public mutating func finishCopy(text: String, app: String, request: Request, trusted: Bool, ok: Bool, now: Date) -> Reply {
            guard ok else { return Reply(code: "clipboard_busy") }  // not remembered: a retry may work
            counter += 1
            let t = Self.ms(now)
            ended.append(Ended(sid: "\(boot)-c\(counter)", app: app, text: text, reason: "copied", t: t, end: t))
            if ended.count > 30 { ended.removeFirst(ended.count - 30) }
            return remember(request.id, Reply(ok: true, code: trusted ? "copied" : "no_ax", arg: app))
        }
    }
}
