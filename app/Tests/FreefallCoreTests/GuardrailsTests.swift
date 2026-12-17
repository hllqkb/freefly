import Foundation
import Testing
@testable import FreefallCore

private let lists = Guardrails.fallback

@Test func blockedAppsMatchByBundleHelperAndName() {
    #expect(lists.blocksApp(bundle: "com.1password.1password", name: nil))
    #expect(lists.blocksApp(bundle: "COM.1Password.1Password.helper", name: nil))
    #expect(lists.blocksApp(bundle: "com.agilebits.onepassword7-launcher", name: nil))
    #expect(!lists.blocksApp(bundle: "com.1password.1password0", name: nil))
    #expect(lists.blocksApp(bundle: nil, name: "支付宝"))
    #expect(lists.blocksApp(bundle: nil, name: "招商银行"))
    #expect(lists.blocksApp(bundle: "x.y", name: "Keychain Access.app"))
    #expect(!lists.blocksApp(bundle: "com.apple.Notes", name: "Notes"))
    #expect(!lists.blocksApp(bundle: nil, name: nil))
}

@Test func blockedSitesCountOnlyInBrowserWindows() {
    #expect(lists.blocksWindow(bundle: "com.apple.Safari", name: "Safari", title: "支付宝 - 收银台"))
    #expect(lists.blocksWindow(bundle: "com.tencent.xinWeChat", name: "微信", title: "微信支付"))
    #expect(!lists.blocksWindow(bundle: "com.apple.Safari", name: "Safari", title: "Apple"))
    #expect(!lists.blocksWindow(bundle: "com.apple.TextEdit", name: "TextEdit", title: "支付宝对账.txt"))
    #expect(!lists.blocksWindow(bundle: "com.apple.Safari", name: "Safari", title: nil))
}

@Test func guardAnswerDecodesRowsAndTheClientLists() throws {
    let json = #"warning\n{"ok": true, "error": null, "blocked": [{"id": "alipay", "name": "支付宝", "default": true, "on": false, "bundles": []}], "draft": [{"id": "wechat", "name": "微信", "default": true, "on": true}], "client": {"blocked_bundles": ["com.bitwarden.desktop"], "blocked_names": [], "blocked_name_parts": [], "blocked_titles": [], "title_hosts": [], "draft_bundles": ["com.tencent.xinwechat"]}}"#
        .replacingOccurrences(of: "\\n", with: "\n")
    let answer = try #require(Guardrails.parse(Data(json.utf8)))
    #expect(answer.ok && answer.blocked == [Guardrails.Row(id: "alipay", name: "支付宝", isDefault: true, on: false)])
    #expect(answer.draft.first?.on == true)
    #expect(answer.client.blocksApp(bundle: "com.bitwarden.desktop", name: nil))
    #expect(!answer.client.blocksApp(bundle: nil, name: "支付宝"))  // turned off: not in the client lists
    #expect(Guardrails.setArguments(kind: "draft", id: "mail", on: false).suffix(4) == ["off", "--", "draft", "mail"])
    #expect(Guardrails.refusal("支付宝") == "blocked_app: 支付宝")
}

@Test func receiptBriefForThePhoneCarriesNoPicturesOrSteps() throws {
    let json = #"{"ok": true, "error": null, "receipts": [{"id": "20261217-090000-abcdef", "started_at": "2026-12-17T09:00:00+08:00", "ended_at": "2026-12-17T09:00:12+08:00", "duration_s": 12.4, "request": "给小王发微信说明天见", "mode": "drive", "model": "deepseek:deepseek-chat", "status": "done", "summary": "已写好，等你按发送。", "steps": [{"n": 1, "line": "type \"明天见\"", "app": "微信", "result": "ok", "detail": ""}, {"n": 2, "line": "press return", "app": "微信", "result": "draft", "detail": "draft only"}], "refused": ["press return（draft only）"], "draft": "已写好，等你按发送。", "apps": ["微信"], "start_shot": "/tmp/a.jpg", "end_shot": ""}]}"#
    let receipt = try #require(Receipts.parse(Data(json.utf8))?.receipts.first)
    #expect(receipt.statusTitle == "已写好，等你发送" && receipt.started != nil)
    #expect(receipt.steps[1].refused && receipt.steps[1].resultTitle == "只起草，未发送")
    let brief = Receipts.Brief(receipt)
    #expect(brief.seconds == 12 && brief.steps == 2 && brief.apps == ["微信"] && brief.refused.count == 1)
    let sent = String(decoding: try JSONEncoder().encode(brief), as: UTF8.self)
    #expect(!sent.contains("明天见\\\"") && !sent.contains("a.jpg"))
}
