import Foundation
import Testing
@testable import FreefallCore

private func object(_ r: PhoneNotify.Request) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:]
}

private let link = "http://192.168.1.20:48628/"
private let done = PhoneNotify.message(.done(task: "整理下载文件夹", answer: "已把 12 个文件按类型归好。"), details: true, link: link)

@Test func phoneNotifyMessagesSayWhatHappenedInAFewWords() {
    #expect(done.title == "自由飞：已完成" && done.body == "“整理下载文件夹”做完了。\n已把 12 个文件按类型归好。" && done.link == link && !done.urgent)
    let failed = PhoneNotify.message(.failed(task: "发周报", reason: "找不到邮件 App"), details: true, link: nil)
    #expect(failed.title == "自由飞：出错了" && failed.body == "“发周报”没有做完。\n找不到邮件 App")
    #expect(PhoneNotify.message(.failed(task: "", reason: nil), details: true, link: nil).body == "任务没有做完。")
    #expect(PhoneNotify.message(.stuck(task: "发周报", why: .quiet(seconds: 95)), details: true, link: nil).body == "“发周报”已经 95 秒没有进展，去看一眼。")
    #expect(PhoneNotify.message(.stuck(task: "发周报", why: .failures(3)), details: true, link: nil).body == "“发周报”连续 3 步没有成功，去看一眼。")
    let confirm = PhoneNotify.message(.confirm(summary: "发送邮件给张三"), details: true, link: link)
    #expect(confirm.urgent && confirm.title == "自由飞：等你确认" && confirm.body == "要执行：发送邮件给张三\n点开在手机上确认，超时会自动放弃这一步。")
    // Phone remote off: there is no page to open.
    #expect(PhoneNotify.message(.confirm(summary: "发送邮件给张三"), details: true, link: nil).body.hasSuffix("请回到电脑上确认，超时会自动放弃这一步。"))
}

@Test func phoneNotifyWithoutDetailsCarriesNoTaskWords() {
    for e: PhoneNotify.Event in [.done(task: "给妈妈转账", answer: "余额 1234 元"), .failed(task: "给妈妈转账", reason: "余额 1234 元"),
                                 .stuck(task: "给妈妈转账", why: .quiet(seconds: 90)), .confirm(summary: "付款 1234 元给妈妈")] {
        let m = PhoneNotify.message(e, details: false, link: link)
        #expect(!m.body.contains("妈妈") && !m.body.contains("1234") && !m.title.contains("妈妈"))
    }
    #expect(PhoneNotify.message(.confirm(summary: "付款"), details: false, link: link).body.hasPrefix("有一步要你确认。"))
}

@Test func phoneNotifyClipsLongTextToOneLine() {
    #expect(PhoneNotify.clip("短", 10) == "短")
    #expect(PhoneNotify.clip("第一行\n第二行", 10) == "第一行 第二行")
    let long = PhoneNotify.clip(String(repeating: "字", count: 500), 120)
    #expect(long.count == 120 && long.hasSuffix("…"))
    let m = PhoneNotify.message(.done(task: String(repeating: "长", count: 300), answer: String(repeating: "答", count: 900)), details: true, link: nil)
    #expect(m.body.count <= PhoneNotify.maxTaskCharacters + PhoneNotify.maxDetailCharacters + 10)
}

@Test func phoneNotifyBarkPostsTheKeyInTheBodyNotTheAddress() throws {
    let r = try PhoneNotify.bark(target: " abcDEF123456 ", message: done)
    #expect(r.url.absoluteString == "https://api.day.app/push")
    let o = object(r)
    #expect(o["device_key"] as? String == "abcDEF123456" && o["title"] as? String == done.title && o["body"] as? String == done.body)
    #expect(o["url"] as? String == link && o["group"] as? String == "自由飞" && o["level"] == nil)
    #expect(r.headers["Content-Type"] == "application/json; charset=utf-8")
    // The push address the Bark app shows, with or without trailing words.
    #expect(try PhoneNotify.bark(target: "https://api.day.app/abcDEF123456/这里改成你自己的推送内容", message: done).url.absoluteString == "https://api.day.app/push")
    let own = try PhoneNotify.bark(target: "https://bark.example.cn:8443/abcDEF123456", message: done)
    #expect(own.url.absoluteString == "https://bark.example.cn:8443/push" && object(own)["device_key"] as? String == "abcDEF123456")
    // A confirmation breaks through Focus.
    let confirm = PhoneNotify.message(.confirm(summary: "发送"), details: true, link: nil)
    let c = object(try PhoneNotify.bark(target: "abcDEF123456", message: confirm))
    #expect(c["level"] as? String == "timeSensitive" && c["url"] == nil)
}

@Test func phoneNotifyRefusesBadOrPlainHTTPAddresses() {
    #expect(throws: PhoneNotify.SetupError.empty) { try PhoneNotify.bark(target: "  ", message: done) }
    #expect(throws: PhoneNotify.SetupError.badAddress) { try PhoneNotify.bark(target: "abc", message: done) }
    #expect(throws: PhoneNotify.SetupError.badAddress) { try PhoneNotify.bark(target: "key with spaces 123", message: done) }
    #expect(throws: PhoneNotify.SetupError.badAddress) { try PhoneNotify.bark(target: "https://api.day.app/", message: done) }
    #expect(throws: PhoneNotify.SetupError.notHTTPS) { try PhoneNotify.bark(target: "http://bark.example.cn/abcDEF123456", message: done) }
    #expect(throws: PhoneNotify.SetupError.notHTTPS) { try PhoneNotify.feishu(webhook: "http://open.feishu.cn/open-apis/bot/v2/hook/x", secret: nil, message: done) }
    #expect(throws: PhoneNotify.SetupError.badAddress) { try PhoneNotify.feishu(webhook: "ftp://open.feishu.cn/x", secret: nil, message: done) }
    #expect(throws: PhoneNotify.SetupError.badAddress) { try PhoneNotify.feishu(webhook: "not a url", secret: nil, message: done) }
    #expect(throws: PhoneNotify.SetupError.badAddress) { try PhoneNotify.wecom(target: "https://qyapi.weixin.qq.com/cgi-bin/webhook/send", message: done) }
    #expect(throws: PhoneNotify.SetupError.notHTTPS) { try PhoneNotify.wecom(target: "http://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=abc", message: done) }
    #expect(throws: PhoneNotify.SetupError.empty) { try PhoneNotify.request(.off, target: "x", secret: nil, message: done) }
    // This Mac itself may be plain http (a relay the user runs, the tests).
    #expect((try? PhoneNotify.bark(target: "http://127.0.0.1:9999/abcDEF123456", message: done))?.url.absoluteString == "http://127.0.0.1:9999/push")
}

@Test func phoneNotifyFeishuSignsWithTimestampAndSecretAsTheKey() throws {
    // Pinned with Python: base64(hmac.new(b"1766000000\nmy-secret", b"", sha256).digest()).
    #expect(PhoneNotify.feishuSign(timestamp: 1_766_000_000, secret: "my-secret") == "2FMp0npQuJMeIYhUX5tXJquaAG1ckvQBRmAoFTXdqtU=")
    let hook = "https://open.feishu.cn/open-apis/bot/v2/hook/11111111-2222-3333-4444-555555555555"
    let now = Date(timeIntervalSince1970: 1_766_000_000.7)
    let signed = try PhoneNotify.feishu(webhook: hook, secret: " my-secret ", message: done, now: now)
    #expect(signed.url.absoluteString == hook)
    let o = object(signed)
    #expect(o["timestamp"] as? String == "1766000000" && o["sign"] as? String == "2FMp0npQuJMeIYhUX5tXJquaAG1ckvQBRmAoFTXdqtU=" && o["msg_type"] as? String == "text")
    #expect((o["content"] as? [String: Any])?["text"] as? String == "自由飞：已完成\n“整理下载文件夹”做完了。\n已把 12 个文件按类型归好。\n\(link)")
    // No secret: no timestamp and no sign, as a bot without 签名校验 expects.
    let plain = object(try PhoneNotify.feishu(webhook: hook, secret: "", message: done, now: now))
    #expect(plain["sign"] == nil && plain["timestamp"] == nil && plain["msg_type"] as? String == "text")
}

@Test func phoneNotifyWeComTakesTheAddressOrOnlyTheKey() throws {
    let key = "693a91f6-7xxx-4bc4-97a0-0ec2sifa5aaa"
    let r = try PhoneNotify.wecom(target: key, message: done)
    #expect(r.url.absoluteString == "https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=\(key)")
    #expect(try PhoneNotify.wecom(target: "https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=\(key)", message: done) == r)
    let o = object(r)
    #expect(o["msgtype"] as? String == "text" && ((o["text"] as? [String: Any])?["content"] as? String)?.hasPrefix("自由飞：已完成\n") == true)
}

@Test func phoneNotifyReadsEachServicesAnswer() {
    func f(_ c: PhoneNotify.Channel, _ status: Int, _ body: String) -> String? { PhoneNotify.failure(c, status: status, body: Data(body.utf8)) }
    #expect(f(.bark, 200, #"{"code":200,"message":"success","timestamp":1}"#) == nil)
    #expect(f(.bark, 200, #"{"code":400,"message":"failed to get device token"}"#) == "服务器拒绝了（400）：failed to get device token")
    #expect(f(.bark, 400, #"{"code":400}"#) == "服务器返回 400")
    #expect(f(.feishu, 200, #"{"StatusCode":0,"StatusMessage":"success","code":0,"data":{},"msg":"success"}"#) == nil)
    #expect(f(.feishu, 200, #"{"code":19021,"msg":"sign match fail or timestamp is not within one hour from current time"}"#)?.hasPrefix("服务器拒绝了（19021）") == true)
    #expect(f(.wecom, 200, #"{"errcode":0,"errmsg":"ok"}"#) == nil)
    #expect(f(.wecom, 200, #"{"errcode":93000,"errmsg":"invalid webhook url"}"#) == "服务器拒绝了（93000）：invalid webhook url")
    #expect(f(.wecom, 200, "<html>") == "服务器的回答看不懂")
    #expect(f(.wecom, 502, "") == "服务器返回 502")
}

@Test func phoneNotifyKeepsEachChannelsKeyInItsOwnKeychainAccount() {
    #expect(PhoneNotify.Channel.off.account == nil)
    let accounts = [PhoneNotify.Channel.bark, .feishu, .wecom].compactMap(\.account) + [PhoneNotify.feishuSecretAccount]
    #expect(Set(accounts).count == 4 && accounts.allSatisfy { $0.hasPrefix("FREEFLY_NOTIFY_") })
    #expect(PhoneNotify.Channel(rawValue: "bark") == .bark && PhoneNotify.Channel(rawValue: "") == nil)
}

@Test func phoneNotifyStuckIsNinetyQuietSecondsOrThreeFailedSteps() {
    let t0 = Date(timeIntervalSince1970: 1000)
    var w = PhoneNotify.StuckWatch()
    func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
    #expect(w.check(run: nil, mark: "", waiting: false, recentFailures: 0, now: t0) == nil)
    #expect(w.check(run: "s/1", mark: "0|thinking", waiting: false, recentFailures: 0, now: at(0)) == nil)
    #expect(w.check(run: "s/1", mark: "0|thinking", waiting: false, recentFailures: 0, now: at(89)) == nil)
    #expect(w.check(run: "s/1", mark: "0|thinking", waiting: false, recentFailures: 0, now: at(91)) == .quiet(seconds: 91))
    // Said once, not every five seconds.
    #expect(w.check(run: "s/1", mark: "0|thinking", waiting: false, recentFailures: 0, now: at(200)) == nil)
    // A new step is progress: the clock starts again and it can be reported again.
    #expect(w.check(run: "s/1", mark: "1|working", waiting: false, recentFailures: 0, now: at(205)) == nil)
    #expect(w.check(run: "s/1", mark: "1|working", waiting: false, recentFailures: 0, now: at(290)) == nil)
    #expect(w.check(run: "s/1", mark: "1|working", waiting: false, recentFailures: 0, now: at(296)) == .quiet(seconds: 91))
}

@Test func phoneNotifyWaitingForTheUserIsNotStuck() {
    let t0 = Date(timeIntervalSince1970: 1000)
    var w = PhoneNotify.StuckWatch()
    #expect(w.check(run: "s/1", mark: "2", waiting: false, recentFailures: 0, now: t0) == nil)
    // A confirmation is up for two minutes.
    for s in stride(from: 5.0, through: 120, by: 5) {
        #expect(w.check(run: "s/1", mark: "2", waiting: true, recentFailures: 0, now: t0.addingTimeInterval(s)) == nil)
    }
    // Answered: the 90 seconds count from then.
    #expect(w.check(run: "s/1", mark: "2", waiting: false, recentFailures: 0, now: t0.addingTimeInterval(200)) == nil)
    #expect(w.check(run: "s/1", mark: "2", waiting: false, recentFailures: 0, now: t0.addingTimeInterval(211)) == .quiet(seconds: 91))
    // No task: nothing to be stuck, and the next task starts clean.
    #expect(w.check(run: nil, mark: "", waiting: false, recentFailures: 0, now: t0.addingTimeInterval(900)) == nil)
    #expect(w.check(run: "s/2", mark: "0", waiting: false, recentFailures: 0, now: t0.addingTimeInterval(901)) == nil)
}

@Test func phoneNotifyThreeFailedStepsInARowAreStuckAtOnce() {
    let t0 = Date(timeIntervalSince1970: 1000)
    var w = PhoneNotify.StuckWatch()
    #expect(w.check(run: "s/1", mark: "1", waiting: false, recentFailures: 1, now: t0) == nil)
    #expect(w.check(run: "s/1", mark: "2", waiting: false, recentFailures: 2, now: t0.addingTimeInterval(5)) == nil)
    #expect(w.check(run: "s/1", mark: "3", waiting: false, recentFailures: 3, now: t0.addingTimeInterval(10)) == .failures(3))
    // A fourth failure is the same news.
    #expect(w.check(run: "s/1", mark: "4", waiting: false, recentFailures: 4, now: t0.addingTimeInterval(15)) == nil)
    // A step that works, then three more failures: news again.
    #expect(w.check(run: "s/1", mark: "5", waiting: false, recentFailures: 0, now: t0.addingTimeInterval(20)) == nil)
    #expect(w.check(run: "s/1", mark: "8", waiting: false, recentFailures: 3, now: t0.addingTimeInterval(40)) == .failures(3))
    // Another task starts clean.
    #expect(w.check(run: "s/2", mark: "0", waiting: false, recentFailures: 0, now: t0.addingTimeInterval(41)) == nil)
}
