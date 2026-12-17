import Foundation
import Testing
@testable import FreefallCore

private typealias PT = PhoneTyping
private let own = "ai.freefly.app"
private let notes = PT.Front(pid: 100, name: "备忘录", bundleID: "com.apple.Notes", window: 1)
private let t0 = Date(timeIntervalSince1970: 1_766_000_000)

private func env(_ front: PT.Front? = notes, trusted: Bool = true, busy: Bool = false) -> PT.Environment {
    PT.Environment(front: front, trusted: trusted, agentBusy: busy)
}

private func book() -> PT.Book { PT.Book(boot: "b00t", ownBundleID: own) }

/// Runs one request the way the app does, typing into `field`.
private func run(_ b: inout PT.Book, _ r: PT.Request, _ e: PT.Environment = env(), field: inout String, at now: Date = t0, ok: Bool = true) -> PT.Reply {
    switch b.begin(r, env: e, now: now) {
    case .reply(let reply): return reply
    case .copy(let text, let app, let request):
        return b.finishCopy(text: text, app: app, request: request, trusted: e.trusted, ok: true, now: now)
    case .inject(let work):
        if ok { field = PT.apply(work.steps, to: field) }
        return b.finish(work, ok: ok, now: now)
    }
}

private func replay(_ old: String, _ new: String, suffix: Int, delete: Int, insert: String) -> Bool {
    let plan = PT.editPlan(old: old, new: new)
    let direct = PT.applyPlan(plan, to: old)
    let keyed = PT.apply(PT.steps(for: plan), to: old)
    // Scalars too: "==" on String treats canonically equivalent text as equal.
    return plan == PT.EditPlan(suffix: suffix, delete: delete, insert: insert)
        && direct.caretAtEnd && Array(direct.text.unicodeScalars) == Array(new.unicodeScalars)
        && Array(keyed.unicodeScalars) == Array(new.unicodeScalars)
}

// The cases of VoiceBridge-CC's mac/tests/main.swift.
@Test func phoneTypingEditPlanReplaysPlainEdits() {
    #expect(replay("hello", "hello world", suffix: 0, delete: 0, insert: " world"))
    #expect(replay("hello world", "hello", suffix: 0, delete: 6, insert: ""))
    #expect(replay("the quick brown fox", "the slow brown fox", suffix: 10, delete: 5, insert: "slow"))
    #expect(replay("Hello world", "Jello world", suffix: 10, delete: 1, insert: "J"))
    #expect(replay("world", "hello world", suffix: 5, delete: 0, insert: "hello "))
    #expect(replay("hello world", "world", suffix: 5, delete: 6, insert: ""))
    #expect(replay("same", "same", suffix: 0, delete: 0, insert: ""))
    #expect(replay("", "abc", suffix: 0, delete: 0, insert: "abc"))
    #expect(replay("abc", "", suffix: 0, delete: 3, insert: ""))
    #expect(replay("aaaa", "aaa", suffix: 0, delete: 1, insert: ""))
    #expect(replay("aaa", "aaaa", suffix: 0, delete: 0, insert: "a"))
    #expect(replay("line1", "line1\nline2", suffix: 0, delete: 0, insert: "\nline2"))
    #expect(replay("a\nb", "ab", suffix: 1, delete: 1, insert: ""))
}

@Test func phoneTypingEditPlanCountsOneCaretStepPerCharacter() {
    #expect(replay("今天天汽不错", "今天天气不错", suffix: 2, delete: 1, insert: "气"))
    #expect(replay("你好", "你好，世界。", suffix: 0, delete: 0, insert: "，世界。"))
    #expect(replay("打开 README 文件", "打开 README.md 文件", suffix: 3, delete: 0, insert: ".md"))
    #expect(replay("我们明天下午三点开会", "我们明天三点开会", suffix: 4, delete: 2, insert: ""))
    // Emoji and combining sequences are written as escapes on purpose.
    let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"  // ZWJ family: one Character
    let thumbs = "\u{1F44D}\u{1F3FD}"  // thumbs up + skin tone: one Character
    let cn = "\u{1F1E8}\u{1F1F3}", us = "\u{1F1FA}\u{1F1F8}"
    #expect(replay("a" + family + "bc", "a" + family + "xc", suffix: 1, delete: 1, insert: "x"))
    #expect(replay("ok " + thumbs + " done", "ok " + family + " done", suffix: 5, delete: 1, insert: family))
    #expect(replay("hi" + thumbs, "hi", suffix: 0, delete: 1, insert: ""))
    #expect(replay("\u{1F44D}", thumbs, suffix: 0, delete: 1, insert: thumbs))
    #expect(replay(cn + us, us + us, suffix: 1, delete: 1, insert: us))
    // "e" + combining acute is one Character and differs from plain "e".
    #expect(replay("cafe", "cafe\u{301}", suffix: 0, delete: 1, insert: "e\u{301}"))
    #expect(replay("cafe\u{301} au lait", "cafe au lait", suffix: 8, delete: 1, insert: "e"))
    #expect(replay("e\u{301}a", "e\u{301}b", suffix: 0, delete: 1, insert: "b"))
}

@Test func phoneTypingEditPlanKeyCountsAndNewlines() {
    #expect(PT.editPlan(old: "same", new: "same").isNoop && PT.editPlan(old: "same", new: "same").keyCount == 0)
    #expect(PT.editPlan(old: "the quick brown fox", new: "the slow brown fox").keyCount == 10 * 2 + 5 + 1)
    #expect(PT.editPlan(old: "abc", new: "").keyCount == 3)
    // "\r\n" is one Character but two caret steps, so texts are normalised first.
    #expect(PT.normalizeNewlines("a\r\nb\rc\nd") == "a\nb\nc\nd")
    #expect(PT.steps(for: PT.EditPlan(suffix: 2, delete: 1, insert: "气")) == [.keys(.left, 2), .keys(.backspace, 1), .paste("气"), .keys(.right, 2)])
    #expect(PT.steps(for: PT.EditPlan(suffix: 0, delete: 3, insert: "")) == [.keys(.backspace, 3)])
    #expect(PT.steps(for: PT.EditPlan(suffix: 4, delete: 0, insert: "")).isEmpty)
    // The log gets lengths, never the text.
    #expect(PT.Step.paste("秘密文字").summary == "paste 4 chars" && PT.Step.keys(.left, 3).summary == "left x3")
}

@Test func phoneTypingRandomEditsReplayToTheNewText() {
    let alphabet = Array("ab 你好\n\u{1F44D}\u{1F3FD}e\u{301}")
    var seed: UInt64 = 42
    func next(_ n: Int) -> Int {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Int((seed >> 33) % UInt64(n))
    }
    for _ in 0..<400 {
        let old = String((0..<next(12)).map { _ in alphabet[next(alphabet.count)] })
        let new = String((0..<next(12)).map { _ in alphabet[next(alphabet.count)] })
        let plan = PT.editPlan(old: old, new: new)
        #expect(Array(PT.apply(PT.steps(for: plan), to: old).unicodeScalars) == Array(new.unicodeScalars))
    }
}

@Test func phoneTypingTypesThenCorrectsThenPressesReturn() {
    var b = book(), field = ""
    let first = run(&b, .init(kind: .paste, id: "p1", text: "今天天汽不错"), field: &field)
    #expect(first == PT.Reply(ok: true, code: "pasted", arg: "备忘录", sid: "b00t-1"))
    #expect(field == "今天天汽不错" && b.current?.v == 1)
    // More dictation goes to the same text.
    #expect(run(&b, .init(kind: .paste, id: "p2", text: "，出去走走"), field: &field).sid == "b00t-1")
    #expect(field == "今天天汽不错，出去走走" && b.current?.text == field && b.current?.v == 2)
    // A fix from the phone is replayed as keys, not retyped.
    guard case .inject(let work) = b.begin(.init(kind: .edit, id: "e1", text: "今天天气不错，出去走走", sid: "b00t-1", base: 2), env: env(), now: t0) else {
        Issue.record("edit should type")
        return
    }
    #expect(work.steps == [.keys(.left, 7), .keys(.backspace, 1), .paste("气"), .keys(.right, 7)])
    field = PT.apply(work.steps, to: field)
    #expect(b.finish(work, ok: true, now: t0) == PT.Reply(ok: true, code: "edited", arg: "备忘录", sid: "b00t-1"))
    #expect(field == "今天天气不错，出去走走" && b.current?.text == field && b.current?.v == 3)
    // Return ends the text: it moves to the history and cannot be corrected.
    #expect(run(&b, .init(kind: .enter, id: "n1", sid: "b00t-1"), field: &field).code == "enter_pressed")
    #expect(b.current == nil && b.ended.map(\.reason) == ["entered"] && b.ended.first?.text == field)
    #expect(run(&b, .init(kind: .edit, id: "e2", text: "x", sid: "b00t-1", base: 3), field: &field).code == "closed")
    #expect(run(&b, .init(kind: .enter, id: "n2", sid: "b00t-1"), field: &field).code == "expired")
    // The next dictation starts a new text.
    #expect(run(&b, .init(kind: .paste, id: "p3", text: "第二段"), field: &field).sid == "b00t-2")
}

@Test func phoneTypingARetryTypesNothingTwice() {
    var b = book(), field = ""
    let r = PT.Request(kind: .paste, id: "p1", text: "只打一次")
    let first = run(&b, r, field: &field)
    #expect(b.saved("p1") == first && b.saved("other") == nil)
    #expect(run(&b, r, field: &field) == first)
    #expect(field == "只打一次" && b.current?.v == 1)
    let edit = PT.Request(kind: .edit, id: "e1", text: "只打一次。", sid: "b00t-1", base: 1)
    let edited = run(&b, edit, field: &field)
    #expect(run(&b, edit, field: &field) == edited && field == "只打一次。" && b.current?.v == 2)
    let enter = PT.Request(kind: .enter, id: "n1", sid: "b00t-1")
    #expect(run(&b, enter, field: &field).code == "enter_pressed")
    #expect(run(&b, enter, field: &field).code == "enter_pressed")  // the saved answer, no second Return
    #expect(b.ended.count == 1)
}

@Test func phoneTypingAnEditFromAnOldVersionIsAConflictAndCanBeSentAgain() {
    var b = book(), field = ""
    _ = run(&b, .init(kind: .paste, id: "p1", text: "一"), field: &field)
    _ = run(&b, .init(kind: .paste, id: "p2", text: "二"), field: &field)
    #expect(run(&b, .init(kind: .edit, id: "e1", text: "壹", sid: "b00t-1", base: 1), field: &field).code == "conflict")
    #expect(field == "一二" && b.saved("e1") == nil)
    #expect(run(&b, .init(kind: .edit, id: "e2", text: "壹二", sid: "b00t-1", base: 2), field: &field).code == "edited")
    #expect(field == "壹二")
    // The same text again changes nothing and presses no key.
    #expect(b.begin(.init(kind: .edit, id: "e3", text: "壹二", sid: "b00t-1", base: 3), env: env(), now: t0)
        == .reply(PT.Reply(ok: true, code: "edited", arg: "备忘录", sid: "b00t-1")))
}

@Test func phoneTypingTheTextEndsWhenTheMacMovesOn() {
    var b = book(), field = ""
    _ = run(&b, .init(kind: .paste, id: "p1", text: "给备忘录的"), field: &field)
    // Another app in front.
    let safari = PT.Front(pid: 200, name: "Safari", bundleID: "com.apple.Safari", window: 9)
    let moved1 = b.refresh(env(safari), now: t0)
    #expect(moved1)
    #expect(b.current == nil && b.ended.last?.reason == "switched")
    let moved2 = b.refresh(env(safari), now: t0)
    #expect(!moved2)
    var other = ""
    #expect(run(&b, .init(kind: .edit, id: "e1", text: "x", sid: "b00t-1", base: 1), env(safari), field: &other).code == "closed")
    #expect(other.isEmpty)
    // Another window of the same app.
    _ = run(&b, .init(kind: .paste, id: "p2", text: "窗口一"), env(safari), field: &other)
    var second = safari
    second.window = 10
    #expect(b.refresh(env(second), now: t0) && b.ended.last?.reason == "window")
    // An app that does not say which window has focus keeps the text open.
    _ = run(&b, .init(kind: .paste, id: "p3", text: "窗口二"), env(second), field: &other)
    var unknown = second
    unknown.window = nil
    let moved3 = b.refresh(env(unknown), now: t0)
    #expect(!moved3)
    // Ten quiet minutes.
    let moved4 = b.refresh(env(second), now: t0.addingTimeInterval(PT.idleSeconds - 1))
    #expect(!moved4)
    #expect(b.refresh(env(second), now: t0.addingTimeInterval(PT.idleSeconds + 1)) && b.ended.last?.reason == "idle")
    // The phone says so.
    _ = run(&b, .init(kind: .paste, id: "p4", text: "手动结束"), env(second), field: &other)
    #expect(run(&b, .init(kind: .new, id: "w1"), env(second), field: &other) == PT.Reply(ok: true, code: "session_closed"))
    #expect(b.current == nil && b.ended.last?.reason == "manual")
    #expect(b.ended.map(\.text) == ["给备忘录的", "窗口一", "窗口二", "手动结束"])
}

@Test func phoneTypingStopsWhenTheAppChangesWhileKeysArePosted() {
    var b = book(), field = ""
    _ = run(&b, .init(kind: .paste, id: "p1", text: "打到一半"), field: &field)
    let r = run(&b, .init(kind: .edit, id: "e1", text: "打到一半。", sid: "b00t-1", base: 1), field: &field, ok: false)
    #expect(r == PT.Reply(code: "interrupted", arg: "备忘录"))
    // What the field holds is unknown now, so the text is closed.
    #expect(b.current == nil && b.ended.last?.reason == "switched")
}

@Test func phoneTypingNeverTypesWhileFreeflyIsActing() {
    var b = book(), field = ""
    _ = run(&b, .init(kind: .paste, id: "p1", text: "先打的"), field: &field)
    let busy = env(busy: true)
    #expect(b.state(busy, on: true, restoresClipboard: true).hint == "busy")
    #expect(!b.state(busy, on: true, restoresClipboard: true).ready)
    #expect(run(&b, .init(kind: .paste, id: "p2", text: "任务里打的"), busy, field: &field) == PT.Reply(code: "busy"))
    #expect(field == "先打的")
    // The open text is closed too: the agent may have moved the caret.
    #expect(b.current == nil && b.ended.last?.reason == "busy")
    #expect(run(&b, .init(kind: .enter, id: "n1", sid: "b00t-1"), busy, field: &field).code == "busy")
    #expect(run(&b, .init(kind: .edit, id: "e1", text: "x", sid: "b00t-1", base: 1), busy, field: &field).code == "busy")
    #expect(run(&b, .init(kind: .new, id: "w1"), busy, field: &field).code == "session_closed")
}

@Test func phoneTypingOnlyCopiesWhereAPasteMakesNoSense() {
    #expect(PT.isReady(env(), ownBundleID: own))
    #expect(!PT.isReady(env(nil), ownBundleID: own) && !PT.isReady(env(trusted: false), ownBundleID: own))
    for id in ["com.apple.finder", "com.apple.systempreferences", "com.apple.loginwindow", "com.apple.SecurityAgent", "com.apple.ScreenSaver.Engine", own] {
        #expect(!PT.isReady(env(PT.Front(pid: 1, name: "x", bundleID: id)), ownBundleID: own))
    }
    var b = book(), field = ""
    let finder = env(PT.Front(pid: 300, name: "访达", bundleID: "com.apple.finder"))
    #expect(b.state(finder, on: true, restoresClipboard: true).hint == "no_autopaste")
    #expect(run(&b, .init(kind: .paste, id: "p1", text: "只复制"), finder, field: &field) == PT.Reply(ok: true, code: "copied", arg: "访达"))
    #expect(field.isEmpty && b.current == nil && b.ended.last?.reason == "copied" && b.ended.last?.text == "只复制")
    // Without Accessibility nothing can be typed anywhere.
    let untrusted = env(trusted: false)
    #expect(b.state(untrusted, on: true, restoresClipboard: true).hint == "no_ax")
    #expect(run(&b, .init(kind: .paste, id: "p2", text: "没权限"), untrusted, field: &field).code == "no_ax")
    #expect(field.isEmpty)
    // Return never goes to an app the phone typed nothing into.
    #expect(run(&b, .init(kind: .enter, id: "n1"), field: &field).code == "expired")
    #expect(run(&b, .init(kind: .enter, id: "n2", sid: "b00t-9"), field: &field).code == "expired")
    // A clipboard that could not be written is not remembered: the retry may work.
    guard case .copy(let text, let app, let request) = b.begin(.init(kind: .paste, id: "p3", text: "再试"), env: finder, now: t0) else {
        Issue.record("should copy")
        return
    }
    #expect(b.finishCopy(text: text, app: app, request: request, trusted: true, ok: false, now: t0).code == "clipboard_busy")
    #expect(b.saved("p3") == nil)
}

@Test func phoneTypingRefusesEmptyAndOversizedText() {
    var b = book(), field = ""
    #expect(run(&b, .init(kind: .paste, id: "p1", text: ""), field: &field).code == "split_text")
    #expect(run(&b, .init(kind: .paste, id: "p2"), field: &field).code == "split_text")
    let big = String(repeating: "字", count: PT.maxTextBytes / 3 + 1)
    #expect(run(&b, .init(kind: .paste, id: "p3", text: big), field: &field).code == "split_text")
    #expect(field.isEmpty && b.current == nil)
    _ = run(&b, .init(kind: .paste, id: "p4", text: "a\r\nb"), field: &field)
    #expect(field == "a\nb" && b.current?.text == "a\nb")
    #expect(run(&b, .init(kind: .edit, id: "e1", text: big, sid: "b00t-1", base: 1), field: &field).code == "split_text")
    #expect(field == "a\nb")
}

@Test func phoneTypingStateIsTheJSONThePageReads() throws {
    var b = book(), field = ""
    #expect(b.state(env(), on: true, restoresClipboard: true)
        == PT.State(boot: "b00t", on: true, front: "备忘录", ready: true, hint: "will_paste", clip: true, sess: nil, hist: []))
    #expect(b.state(env(), on: false, restoresClipboard: false).hint == "off")
    #expect(!b.state(env(), on: false, restoresClipboard: false).ready)
    for i in 1...5 {
        _ = run(&b, .init(kind: .paste, id: "p\(i)", text: "第\(i)段"), field: &field)
        _ = run(&b, .init(kind: .new, id: "w\(i)"), field: &field)
    }
    _ = run(&b, .init(kind: .paste, id: "p6", text: "正在写"), field: &field)
    let s = b.state(env(), on: true, restoresClipboard: false)
    #expect(s.hist.map(\.text) == ["第3段", "第4段", "第5段"])  // the page keeps its own longer list
    let o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any]
    #expect(o?["boot"] as? String == "b00t" && o?["front"] as? String == "备忘录" && o?["clip"] as? Bool == false)
    let sess = o?["sess"] as? [String: Any]
    #expect(sess?["sid"] as? String == "b00t-6" && sess?["text"] as? String == "正在写" && sess?["v"] as? Int == 1)
    #expect(sess?["t"] as? Double == 1_766_000_000_000)
    #expect(((o?["hist"] as? [[String: Any]])?.last?["reason"] as? String) == "manual")
    // Only the last 30 ended texts are kept.
    for i in 10...50 {
        _ = run(&b, .init(kind: .paste, id: "q\(i)", text: "x"), field: &field)
        _ = run(&b, .init(kind: .new, id: "v\(i)"), field: &field)
    }
    #expect(b.ended.count == 30)
}
