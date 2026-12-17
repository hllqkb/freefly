import Foundation
import Testing
@testable import FreefallCore

/// Settings > 模型 > 备用模型 (docs/quota.md): which backups the brain gets,
/// in which order, and the words for a change of model.
@Suite struct QuotaTests {
    static let all: (String) -> Bool = { _ in true }

    @Test func untouchedListIsTheFreeDomesticServicesWithASavedKey() {
        #expect(Quota.backups(stored: nil, selected: "智谱", hasKey: Self.all) == ["火山方舟", "阿里云百炼"])
        #expect(Quota.backups(stored: nil, selected: "OpenAI", hasKey: Self.all) == ["智谱", "火山方舟", "阿里云百炼"])
        // SiliconFlow's vision models are paid: only when the user adds it.
        #expect(!Quota.backups(stored: nil, selected: "智谱", hasKey: Self.all).contains("硅基流动"))
        #expect(Quota.backups(stored: nil, selected: "智谱", hasKey: { $0 == "ZHIPU_API_KEY" }).isEmpty)
    }

    @Test func arrangedListKeepsItsOrderWithoutTheChosenOrKeylessOnes() {
        let stored = ["硅基流动", "智谱", "Nope", "火山方舟", "硅基流动", "Local"]
        #expect(Quota.backups(stored: stored, selected: "智谱", hasKey: Self.all) == ["硅基流动", "火山方舟"])
        #expect(Quota.backups(stored: stored, selected: "智谱", hasKey: { $0 == "ARK_API_KEY" }) == ["火山方舟"])
        #expect(Quota.backups(stored: [], selected: "智谱", hasKey: Self.all).isEmpty)
        #expect(Quota.addable(listed: ["火山方舟"], selected: "智谱", hasKey: { $0.hasSuffix("K_API_KEY") || $0 == "DASHSCOPE_API_KEY" })
            == ["阿里云百炼", "DeepSeek"])
    }

    @Test func theBrainGetsTheListAsSpecs() {
        #expect(Quota.serveArguments(backups: ["火山方舟", "阿里云百炼"])
            == ["--fallback", "ark:doubao-seed-2-1-lite-260915,bailian:qwen3-vl-plus"])
        // Empty: the brain's own automatic backups are off.
        #expect(Quota.serveArguments(backups: []) == ["--fallback", ""])
        #expect(Quota.keyAccounts(backups: ["火山方舟", "阿里云百炼"]) == ["ARK_API_KEY", "DASHSCOPE_API_KEY"])
        #expect(Quota.testArguments(provider: "zhipu:glm-4.6v-flash", backups: ["ark:m"], test: "ark:m")
            == ["-m", "freefall.cli", "quota", "--json", "--provider", "zhipu:glm-4.6v-flash", "--fallback", "ark:m",
                "--test", "ark:m"])
    }

    @Test func movesOneRowAtATime() {
        #expect(Quota.moved(["a", "b", "c"], from: 2, by: -1) == ["a", "c", "b"])
        #expect(Quota.moved(["a", "b", "c"], from: 0, by: -1) == ["a", "b", "c"])
        #expect(Quota.moved(["a", "b", "c"], from: 2, by: 1) == ["a", "b", "c"])
    }

    func switched(_ reason: String) -> ModelSwitched {
        ModelSwitched(from: "zhipu:glm-4.6v-flash", to: "ark:doubao-seed-2-1-lite-260915", from_name: "智谱",
                      to_name: "火山方舟", reason: reason, text: nil, decider: nil, task_id: "1")
    }

    @Test func saysTheChangeInOneLine() {
        #expect(Quota.notice(switched("quota")) == "智谱额度用完，已换到火山方舟")
        #expect(Quota.notice(switched("rate")) == "智谱请求太频繁，已换到火山方舟")
        #expect(Quota.notice(switched("auth")).hasPrefix("智谱密钥不可用，已换到火山方舟"))
        #expect(Quota.notice(switched("cooldown")) == "智谱暂时不可用，本次使用火山方舟")
    }

    @Test func readsTheBrainsAnswerAndNeverShowsABalance() throws {
        let json = #"""
        warning: something
        {"ok": true, "error": null, "chain": ["zhipu:glm-4.6v-flash", "ark:m"], "rows": [{"spec": "zhipu:glm-4.6v-flash", "state": "cooling", "last_ok": null, "last_error": 1000.0, "error_kind": "quota", "error_text": "HTTP 429", "cooldown_until": 2800.0, "vendor": "zhipu", "name": "智谱", "key": true, "in_chain": true, "balance": null}, {"spec": "ark:m", "state": "ok", "last_ok": 1000.0, "last_error": null, "error_kind": null, "error_text": null, "cooldown_until": null, "vendor": "ark", "name": "火山方舟", "key": true, "in_chain": true, "balance": null}], "test": {"spec": "ark:m", "ok": true, "kind": null, "error": null, "ms": 420}}
        """#
        let answer = try #require(Quota.parse(Data(json.utf8)))
        #expect(answer.chain.count == 2 && answer.rows.count == 2 && answer.test?.ok == true)
        let now = Date(timeIntervalSince1970: 1000 + 600)
        let cooling = Quota.status(answer.rows[0], now: now)
        #expect(cooling.text == "额度用完，20 分钟后再试")
        #expect(cooling.level == .waiting)
        let fine = Quota.status(answer.rows[1], now: now)
        #expect(fine.text == "正常，上次成功 10 分钟前")
        #expect(fine.level == .good)
        #expect(Quota.status(nil).level == .idle)
        #expect(Quota.testText(try #require(answer.test)) == "可用，420 毫秒")
    }
}
