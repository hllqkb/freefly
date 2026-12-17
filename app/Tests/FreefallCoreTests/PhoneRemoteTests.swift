import Foundation
import Testing
@testable import FreefallCore

private let key = "0123456789abcdef0123456789abcdef"
private let host = "192.168.1.20:48628"

private func signed(_ body: String, cid: String = "phone0001", n: Int64 = 1, key k: String = key, boot: String = "boot1",
                    host h: String = host, origin: String? = nil) -> PhoneRemote.Request {
    let data = Data(body.utf8)
    var headers = ["host": h, "x-cid": cid, "x-n": String(n),
                   "x-sig": PhoneRemote.signature(key: k, boot: boot, cid: cid, n: n, body: data)]
    if let origin { headers["origin"] = origin }
    return PhoneRemote.Request(method: "POST", path: "/api", headers: headers, body: data)
}

private func gate() -> PhoneRemote.Gate { PhoneRemote.Gate(key: key, host: host, boot: "boot1") }

@Test func phoneRemoteKeysAreRandomHexAndTheURLCarriesThemInTheFragment() {
    let a = PhoneRemote.newKey(), b = PhoneRemote.newKey()
    #expect(a != b)
    #expect(PhoneRemote.isValidKey(a) && PhoneRemote.isValidKey(b))
    #expect(!PhoneRemote.isValidKey("") && !PhoneRemote.isValidKey(String(a.dropLast())) && !PhoneRemote.isValidKey(String(repeating: "g", count: 32)))
    #expect(PhoneRemote.pairURL(ip: "192.168.1.20", port: 48628, key: key) == "http://192.168.1.20:48628/#\(key)")
}

@Test func phoneRemoteBindsOnlyToAPrivateAddressOnWiFiOrEthernet() {
    #expect(PhoneRemote.isPrivateIPv4("10.0.0.5") && PhoneRemote.isPrivateIPv4("172.16.0.1") && PhoneRemote.isPrivateIPv4("172.31.255.1"))
    #expect(PhoneRemote.isPrivateIPv4("192.168.3.7"))
    #expect(!PhoneRemote.isPrivateIPv4("172.32.0.1") && !PhoneRemote.isPrivateIPv4("8.8.8.8") && !PhoneRemote.isPrivateIPv4("127.0.0.1"))
    #expect(!PhoneRemote.isPrivateIPv4("192.168.1") && !PhoneRemote.isPrivateIPv4("192.168.1.999") && !PhoneRemote.isPrivateIPv4("fe80::1"))
    #expect(PhoneRemote.pickAddress([("utun3", "10.8.0.2"), ("en5", "192.168.9.9"), ("en0", "192.168.1.20")]) == "192.168.1.20")
    #expect(PhoneRemote.pickAddress([("utun3", "10.8.0.2"), ("en5", "192.168.9.9")]) == "192.168.9.9")
    // A VPN tunnel, a bridge or a public address is never picked.
    #expect(PhoneRemote.pickAddress([("utun3", "10.8.0.2"), ("bridge100", "192.168.64.1"), ("en0", "203.0.113.9")]) == nil)
}

@Test func phoneRemoteSignatureIsHMACSHA256OverBootClientCounterAndBody() {
    // Pinned with `openssl dgst -sha256 -hmac KEY` over "boot1\nphone0001\n7\n{...}":
    // the page computes the same bytes in JavaScript.
    let s = PhoneRemote.signature(key: key, boot: "boot1", cid: "phone0001", n: 7, body: Data(#"{"action":"status"}"#.utf8))
    #expect(s == "3d85e1eaf79f15ba13c4b6cfbe81722294fe5879055cbc0d576928d0c55f24d1")
    #expect(s != PhoneRemote.signature(key: key, boot: "boot2", cid: "phone0001", n: 7, body: Data(#"{"action":"status"}"#.utf8)))
    #expect(s != PhoneRemote.signature(key: key, boot: "boot1", cid: "phone0002", n: 7, body: Data(#"{"action":"status"}"#.utf8)))
    #expect(s != PhoneRemote.signature(key: key, boot: "boot1", cid: "phone0001", n: 8, body: Data(#"{"action":"status"}"#.utf8)))
    #expect(s != PhoneRemote.signature(key: key, boot: "boot1", cid: "phone0001", n: 7, body: Data(#"{"action":"stop"}"#.utf8)))
}

@Test func phoneRemoteServesThePageWithoutAKeyAndNothingElse() {
    var g = gate()
    #expect(g.check(.init(method: "GET", path: "/", headers: ["host": host])) == .page)
    #expect(g.check(.init(method: "GET", path: "/index.html", headers: ["host": host])) == .page)
    #expect(g.check(.init(method: "GET", path: "/api", headers: ["host": host])) == .refused(404))
    #expect(g.check(.init(method: "GET", path: "/../etc/passwd", headers: ["host": host])) == .refused(404))
    #expect(g.check(.init(method: "DELETE", path: "/api", headers: ["host": host])) == .refused(404))
}

@Test func phoneRemoteRefusesAnotherHostOrOrigin() {
    var g = gate()
    // DNS rebinding: the attacker's name resolves to this Mac.
    #expect(g.check(.init(method: "GET", path: "/", headers: ["host": "evil.example:48628"])) == .refused(403))
    #expect(g.check(.init(method: "GET", path: "/", headers: [:])) == .refused(403))
    #expect(g.check(signed(#"{"action":"status"}"#, host: "evil.example:48628")) == .refused(403))
    // A page on another site posting here, even with a valid signature.
    #expect(g.check(signed(#"{"action":"status"}"#, origin: "http://evil.example")) == .refused(403))
    #expect(g.check(signed(#"{"action":"status"}"#, origin: "http://\(host)")) == .action(.status))
}

@Test func phoneRemoteRefusesRequestsWithoutTheKey() {
    var g = gate()
    let body = Data(#"{"action":"stop"}"#.utf8)
    // No signature, a signature with another key, a made-up signature.
    #expect(g.check(.init(method: "POST", path: "/api", headers: ["host": host], body: body)) == .unauthorized)
    #expect(g.check(signed(#"{"action":"stop"}"#, key: "ffffffffffffffffffffffffffffffff")) == .unauthorized)
    var forged = signed(#"{"action":"stop"}"#)
    forged.headers["x-sig"] = String(repeating: "0", count: 64)
    #expect(g.check(forged) == .unauthorized)
    // The key itself in a header is not a signature.
    forged.headers["x-sig"] = key
    #expect(g.check(forged) == .unauthorized)
    // A signed request with its body swapped.
    var swapped = signed(#"{"action":"status"}"#)
    swapped.body = Data(#"{"action":"send","text":"rm","id":"a"}"#.utf8)
    #expect(g.check(swapped) == .unauthorized)
    // Signed for an earlier boot of the listener.
    #expect(g.check(signed(#"{"action":"stop"}"#, boot: "boot0")) == .unauthorized)
    // None of the refused requests used up a counter.
    #expect(g.check(signed(#"{"action":"stop"}"#)) == .action(.stop))
}

@Test func phoneRemoteRefusesAReplayedRequest() {
    var g = gate()
    let first = signed(#"{"action":"send","text":"打开备忘录","id":"s1"}"#, n: 10)
    #expect(g.check(first) == .action(.send(text: "打开备忘录", id: "s1")))
    #expect(g.check(first) == .unauthorized)  // captured on the Wi-Fi and sent again
    #expect(g.check(signed(#"{"action":"stop"}"#, n: 9)) == .unauthorized)  // an older counter
    #expect(g.check(signed(#"{"action":"stop"}"#, n: 11)) == .action(.stop))
    // Another page (another phone) has its own counter.
    #expect(g.check(signed(#"{"action":"status"}"#, cid: "phone0002", n: 1)) == .action(.status))
    // A bad client id or counter never passes.
    #expect(g.check(signed(#"{"action":"status"}"#, cid: "short", n: 50)) == .unauthorized)
    #expect(g.check(signed(#"{"action":"status"}"#, cid: "phone 0001", n: 50)) == .unauthorized)
    #expect(g.check(signed(#"{"action":"status"}"#, n: 0)) == .unauthorized)
}

@Test func phoneRemoteForgetsEveryCounterTogetherNeverOne() {
    var g = gate()
    for i in 0..<PhoneRemote.Gate.maxClients {
        #expect(g.check(signed(#"{"action":"status"}"#, cid: "client\(1000 + i)", n: 5)) == .action(.status))
    }
    // One page too many: the boot id changes, so nothing signed before replays.
    #expect(g.check(signed(#"{"action":"status"}"#, cid: "client9999", n: 5)) == .unauthorized)
    #expect(g.boot != "boot1")
    #expect(g.check(signed(#"{"action":"status"}"#, cid: "client1000", n: 5)) == .unauthorized)
    #expect(g.check(signed(#"{"action":"status"}"#, cid: "client1000", n: 6)) == .unauthorized)
    #expect(g.check(signed(#"{"action":"status"}"#, cid: "client1000", n: 6, boot: g.boot)) == .action(.status))
}

@Test func phoneRemoteReadsOnlyTheActionsItKnows() {
    #expect(PhoneRemote.Action(["action": "status"]) == .status)
    #expect(PhoneRemote.Action(["action": "stop"]) == .stop)
    #expect(PhoneRemote.Action(["action": "send", "text": "  打开日历 \n", "id": "a1"]) == .send(text: "打开日历", id: "a1"))
    #expect(PhoneRemote.Action(["action": "send", "text": "   ", "id": "a1"]) == nil)
    #expect(PhoneRemote.Action(["action": "send", "text": "x"]) == nil)
    #expect(PhoneRemote.Action(["action": "send", "text": String(repeating: "长", count: PhoneRemote.maxTextCharacters + 1), "id": "a"]) == nil)
    #expect(PhoneRemote.Action(["action": "confirm", "confirm_id": "c1", "approve": "yes"]) == .confirm(id: "c1", approve: true))
    #expect(PhoneRemote.Action(["action": "confirm", "confirm_id": "c1", "approve": "no"]) == .confirm(id: "c1", approve: false))
    #expect(PhoneRemote.Action(["action": "confirm", "confirm_id": "c1", "approve": "true"]) == nil)
    #expect(PhoneRemote.Action(["action": "confirm", "approve": "yes"]) == nil)
    #expect(PhoneRemote.Action(["action": "shell", "text": "ls"]) == nil)
    // "打字到电脑": every operation carries the id that makes a retry harmless.
    #expect(PhoneRemote.Action(["action": "paste", "text": " 你好 ", "id": "p1"]) == .type(.init(kind: .paste, id: "p1", text: " 你好 ")))
    #expect(PhoneRemote.Action(["action": "edit", "text": "你好", "id": "e1", "sid": "b-1", "base": "3"])
        == .type(.init(kind: .edit, id: "e1", text: "你好", sid: "b-1", base: 3)))
    #expect(PhoneRemote.Action(["action": "enter", "id": "n1", "sid": "b-1"]) == .type(.init(kind: .enter, id: "n1", sid: "b-1")))
    #expect(PhoneRemote.Action(["action": "new", "id": "w1"]) == .type(.init(kind: .new, id: "w1")))
    #expect(PhoneRemote.Action(["action": "paste", "text": "x"]) == nil)
    #expect(PhoneRemote.Action(["action": "paste", "text": "x", "id": String(repeating: "i", count: 65)]) == nil)
    #expect(PhoneRemote.Action(["action": "set", "restoreClipboard": "no"]) == .setClipboardRestore(false))
    #expect(PhoneRemote.Action(["action": "set", "restoreClipboard": "yes"]) == .setClipboardRestore(true))
    #expect(PhoneRemote.Action(["action": "set", "restoreClipboard": "1"]) == nil)
    #expect(PhoneRemote.Action([:]) == nil)
    var g = gate()
    #expect(g.check(signed(#"{"action":"shell"}"#)) == .refused(400))
    #expect(g.check(signed("not json", n: 2)) == .refused(400))
}

@Test func phoneRemoteStartsARetriedSendOnce() {
    var g = gate()
    // Each call outside #expect: the macro cannot call a mutating member.
    let first = g.firstSend("a")
    let again = g.firstSend("a")
    let other = g.firstSend("b")
    #expect(first)
    #expect(!again)
    #expect(other)
}

@Test func phoneRemoteParsesOneHTTPRequest() {
    let body = #"{"action":"status"}"#
    let raw = "POST /api?x=1 HTTP/1.1\r\nHost: \(host)\r\nX-Cid: phone0001\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
    #expect(PhoneRemote.parse(Data(raw.utf8)) == .request(.init(method: "POST", path: "/api",
        headers: ["host": host, "x-cid": "phone0001", "content-length": String(body.utf8.count)], body: Data(body.utf8))))
    #expect(PhoneRemote.parse(Data(raw.utf8).dropLast(3)) == .incomplete)  // the body is still arriving
    #expect(PhoneRemote.parse(Data("GET / HTTP/1.1\r\nHost: \(host)\r\n".utf8)) == .incomplete)
    #expect(PhoneRemote.parse(Data("GET / HTTP/1.1\r\nHost: \(host)\r\n\r\n".utf8)) == .request(.init(method: "GET", path: "/", headers: ["host": host])))
    #expect(PhoneRemote.parse(Data("nonsense\r\n\r\n".utf8)) == .bad)
    // Two Host headers, a chunked body, a body larger than the limit.
    #expect(PhoneRemote.parse(Data("GET / HTTP/1.1\r\nHost: \(host)\r\nHost: evil\r\n\r\n".utf8)) == .bad)
    #expect(PhoneRemote.parse(Data("POST /api HTTP/1.1\r\nHost: \(host)\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)) == .bad)
    #expect(PhoneRemote.parse(Data("POST /api HTTP/1.1\r\nHost: \(host)\r\nContent-Length: 99999999\r\n\r\n".utf8)) == .bad)
    #expect(PhoneRemote.parse(Data(count: PhoneRemote.maxRequestBytes + 1)) == .bad)
}

@Test func phoneRemoteFindsWhereTheNextRequestStartsOnAConnectionThatStaysOpen() {
    let body = #"{"action":"status"}"#
    let one = "POST /api HTTP/1.1\r\nHost: \(host)\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
    let two = "GET / HTTP/1.1\r\nHost: \(host)\r\n\r\n"
    let data = Data((one + two).utf8)
    #expect(PhoneRemote.requestLength(data) == one.utf8.count)
    let rest = Data(data.dropFirst(one.utf8.count))
    #expect(PhoneRemote.parse(rest) == .request(.init(method: "GET", path: "/", headers: ["host": host])))
    #expect(PhoneRemote.requestLength(rest) == two.utf8.count)
    // A slice that does not start at index 0 counts from its own start.
    #expect(PhoneRemote.requestLength(data[one.utf8.count...]) == two.utf8.count)
    #expect(PhoneRemote.requestLength(Data(one.utf8).dropLast(1)) == nil)
    #expect(PhoneRemote.requestLength(Data("nonsense\r\n\r\n".utf8)) == nil)
    // The longest text the typing mode sends fits in one request.
    let long = String(repeating: "字", count: PhoneTyping.maxTextBytes / 3)
    let big = #"{"action":"edit","id":"x","sid":"s","base":"1","text":""# + long + #""}"#
    let raw = Data("POST /api HTTP/1.1\r\nHost: \(host)\r\nContent-Length: \(big.utf8.count)\r\n\r\n\(big)".utf8)
    #expect(PhoneRemote.requestLength(raw) == raw.count)
}

@Test func phoneRemoteAnswersAreNeverCachedAndSayWhetherTheConnectionStays() {
    let r = String(decoding: PhoneRemote.response(status: 401, contentType: "application/json", body: Data("{}".utf8)), as: UTF8.self)
    #expect(r.hasPrefix("HTTP/1.1 401 Unauthorized\r\n"))
    #expect(r.contains("Content-Length: 2\r\n") && r.contains("Cache-Control: no-store\r\n") && r.contains("Connection: close\r\n"))
    #expect(r.contains("X-Frame-Options: DENY\r\n") && r.hasSuffix("\r\n\r\n{}"))
    let kept = String(decoding: PhoneRemote.response(status: 200, contentType: "application/json", body: Data("{}".utf8), keepAlive: true), as: UTF8.self)
    #expect(kept.contains("Connection: keep-alive\r\n") && !kept.contains("Connection: close") && kept.contains("Content-Length: 2\r\n"))
}

@Test func phoneRemotePhaseSaysWhatThePhoneShouldShow() {
    func p(_ confirming: Bool = false, pending: Bool = false, _ label: String = "idle", _ task: String? = nil, problem: Bool = false) -> PhoneRemote.Phase {
        PhoneRemote.phase(confirming: confirming, pending: pending, label: label, taskState: task, problem: problem)
    }
    #expect(p() == .idle)
    #expect(p(pending: true) == .starting)
    #expect(p(false, "thinking", "active") == .thinking)
    #expect(p(false, "working", "active") == .working)
    #expect(p(false, "listening", "active") == .working)
    #expect(p(false, "paused", "active") == .paused)
    // A confirmation wins over everything: it is what needs the user.
    #expect(p(true, "working", "active") == .waiting)
    #expect(p(false, "waiting", "active") == .waiting)
    #expect(p(false, "idle", "done") == .done)
    #expect(p(false, "listening", "stopped") == .stopped)
    #expect(p(false, "idle", "stopped", problem: true) == .failed)
    #expect(p(false, "idle", nil, problem: true) == .failed)
    // A problem card from an earlier request does not hide a running task.
    #expect(p(false, "thinking", "active", problem: true) == .thinking)
    #expect(PhoneRemote.Phase.waiting.title == "等待你确认")
}

@Test func phoneRemoteStatusIsTheJSONThePageReads() throws {
    var s = PhoneRemote.Status(phase: .waiting, mode: "演练",
                               task: .init(title: "发邮件", state: "active", seconds: 12, steps: ["已点按"], notes: []),
                               answer: "好了", confirm: .init(id: "c1", summary: "发送邮件给张三", remaining: 9))
    s.note = "请再点一次"
    let o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any]
    #expect(o?["ok"] as? Bool == true && o?["phase"] as? String == "waiting" && o?["title"] as? String == "等待你确认")
    #expect(o?["mode"] as? String == "演练" && o?["answer"] as? String == "好了" && o?["problem"] as? Bool == false)
    #expect((o?["task"] as? [String: Any])?["seconds"] as? Int == 12)
    #expect((o?["confirm"] as? [String: Any])?["id"] as? String == "c1" && o?["note"] as? String == "请再点一次")
}
