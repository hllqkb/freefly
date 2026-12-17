"""Blocked apps, draft-only apps and run receipts (safety/guardrails.py, receipts.py)."""

import asyncio
import json
from datetime import datetime, timedelta

import pytest

from freefall.clock import ActionTiming
from freefall.commands import parse_line
from freefall.decide.fake import FakeDecider
from freefall.receipts import ReceiptStore, hide_typed, steps_from
from freefall.safety import guardrails
from freefall.safety.gate import SafetyGate
from freefall.safety.guardrails import AppRef, Guardrails, GuardrailsError, GuardrailsStore

from brain_host import as_brain_host
from test_brain import make

WECHAT = AppRef(bundle="com.tencent.xinWeChat", name="微信")
NOTES = AppRef(bundle="com.apple.Notes", name="Notes")
COMPOSER = {"n": 1, "role": "AXTextArea", "title": "输入"}
SEARCH = {"n": 2, "role": "AXSearchField", "title": "搜索"}
SEND = {"n": 3, "role": "AXButton", "title": "发送(S)"}
EMOJI = {"n": 4, "role": "AXButton", "title": "表情"}


@pytest.fixture(autouse=True)
def mac_brain(monkeypatch):
    as_brain_host(monkeypatch, "macos")


def gate(*apps, confirmations=True, guard=None, risk=0):
    g = SafetyGate(
        FakeDecider({"risk": risk}), confirmations=confirmations, guard=guard or Guardrails(), platform="macos"
    )
    g.app_source = lambda: list(apps)
    return g


def verdict(g, line, **kw):
    cmd = parse_line(line, width=1280, height=800)
    return asyncio.run(g.assess(cmd, None, "", **kw))


# ------------------------------------------------------------------ matching


@pytest.mark.parametrize(
    "ref",
    [
        AppRef(bundle="com.1password.1password"),
        AppRef(bundle="COM.1Password.1Password.helper"),  # a helper of a listed app
        AppRef(bundle="com.agilebits.onepassword7-launcher"),
        AppRef(bundle="com.apple.keychainaccess"),
        AppRef(bundle="com.bitwarden.desktop"),
        AppRef(name="支付宝"),
        AppRef(name="招商银行"),
        AppRef(name="Bank of China"),
        AppRef(bundle="com.apple.Safari", name="Safari", title="支付宝 - 收银台"),
        AppRef(bundle="com.tencent.xinWeChat", name="微信", title="微信支付"),
        AppRef(bundle="com.google.Chrome", title="中国工商银行个人网银"),
    ],
)
def test_default_blocked_apps(ref):
    assert Guardrails().blocked_rule([ref]) is not None


@pytest.mark.parametrize(
    "ref",
    [
        NOTES,
        WECHAT,  # a chat app is draft-only, not blocked
        AppRef(bundle="com.1password.1password0"),  # not a helper: no delimiter
        AppRef(bundle="com.apple.TextEdit", name="TextEdit", title="支付宝对账.txt"),  # titles count in browsers only
        AppRef(),
    ],
)
def test_other_apps_are_not_blocked(ref):
    assert Guardrails().blocked_rule([ref]) is None


@pytest.mark.parametrize(
    "ref,rule",
    [
        (WECHAT, "wechat"),
        (AppRef(name="QQ"), "qq"),
        (AppRef(bundle="com.tencent.WeWorkMac"), "wecom"),
        (AppRef(bundle="com.alibaba.DingTalkMac"), "dingtalk"),
        (AppRef(bundle="com.electron.lark"), "feishu"),
        (AppRef(bundle="com.google.Chrome", title="小红书 - 你的生活指南"), "xiaohongshu"),
        (AppRef(bundle="ru.keepcoder.Telegram"), "telegram"),
        (AppRef(bundle="com.tinyspeck.slackmacgap"), "slack"),
        (AppRef(bundle="com.hnc.Discord"), "discord"),
        (AppRef(bundle="com.apple.mail"), "mail"),
    ],
)
def test_default_draft_apps(ref, rule):
    assert Guardrails().draft_rule([ref]).id == rule


# ------------------------------------------------------------------ blocked


@pytest.mark.parametrize("line", ["click 10 10", 'type "hello"', "press return", "scroll 10 10 0 -3", "move 5 5"])
def test_every_acting_line_is_denied_in_a_blocked_app(line):
    v = verdict(gate(AppRef(name="支付宝")), line)
    assert v.action == "deny" and v.guard == guardrails.BLOCKED and v.reason == "blocked app: 支付宝"


def test_blocked_app_is_denied_with_confirmations_off():
    v = verdict(gate(AppRef(bundle="com.bitwarden.desktop"), confirmations=False), "click 10 10")
    assert v.action == "deny"


def test_open_of_a_blocked_app_is_denied_wherever_the_agent_is():
    g = gate(NOTES)
    assert verdict(g, 'open "1Password"').guard == guardrails.BLOCKED
    assert verdict(g, 'open "com.bitwarden.desktop"').guard == guardrails.BLOCKED
    assert verdict(g, 'open "Notes"').guard == ""


def test_speech_and_release_are_never_blocked():
    g = gate(AppRef(name="支付宝"))
    assert verdict(g, 'say "hi"').action == "allow"
    assert verdict(g, "release all").guard == ""


def test_the_bundle_the_brain_passes_counts():
    assert verdict(gate(), "click 10 10", app="com.1password.1password").guard == guardrails.BLOCKED


def test_an_entry_turned_off_no_longer_blocks(tmp_path):
    store = GuardrailsStore.in_data_dir(tmp_path)
    store.set("blocked", "alipay", False)
    assert verdict(gate(AppRef(name="支付宝"), guard=store.load()), "move 5 5").action == "allow"
    store.set("blocked", "alipay", True)
    assert verdict(gate(AppRef(name="支付宝"), guard=store.load()), "move 5 5").action == "deny"


def test_no_lists_means_the_gate_is_unchanged():
    g = SafetyGate(FakeDecider({"risk": 0}), platform="macos")
    g.app_source = lambda: [AppRef(name="支付宝")]
    assert verdict(g, "move 5 5").action == "allow"


# --------------------------------------------------------------- draft only


def test_typing_one_line_is_allowed_in_a_draft_app():
    v = verdict(gate(WECHAT), 'type "明天见"')
    assert v.action == "allow" and v.guard == ""


@pytest.mark.parametrize(
    "line",
    ["press return", "press enter", "press cmd+return", "press shift+return", "hold return", 'type "hi\\n"'],
)
def test_return_never_sends_in_a_chat_app(line):
    v = verdict(gate(WECHAT), line, targets=[COMPOSER])
    assert v.action == "deny" and v.guard == guardrails.DRAFT, v


def test_return_with_unknown_focus_is_a_send_in_a_chat_app():
    assert verdict(gate(WECHAT), "press return").guard == guardrails.DRAFT


def test_held_cmd_then_return_is_a_send():
    assert verdict(gate(WECHAT), "press return", held={"cmd"}, targets=[SEARCH]).guard == guardrails.DRAFT


def test_control_m_is_return():
    assert verdict(gate(WECHAT), "press control+m", targets=[COMPOSER]).guard == guardrails.DRAFT


def test_return_in_a_search_field_only_searches():
    assert verdict(gate(WECHAT), "press return", targets=[SEARCH]).guard != guardrails.DRAFT


def test_clicking_a_send_button_is_denied():
    g = gate(WECHAT)
    assert verdict(g, "click 10 10", targets=[SEND]).guard == guardrails.DRAFT
    assert verdict(g, "click 10 10", under='button "Send"').guard == guardrails.DRAFT
    assert verdict(g, "press space", targets=[SEND]).guard == guardrails.DRAFT
    assert verdict(g, "click 10 10", targets=[EMOJI]).guard == ""


def test_element_press_on_send_is_denied():
    from freefall.elements import parse_table

    table = parse_table(
        dict(
            table="t",
            frame_seq=1,
            frame=[1280, 800],
            elements=[dict(n=1, role="AXButton", title="发布", x=1, y=1, w=5, h=5)],
        )
    )
    cmd = parse_line("press #1", width=1280, height=800, elements=table)
    v = asyncio.run(gate(AppRef(bundle="com.google.Chrome", title="小红书创作服务平台")).assess(cmd))
    assert v.guard == guardrails.DRAFT


def test_save_as_draft_is_not_a_send():
    assert verdict(gate(WECHAT), "click 10 10", targets=[{"n": 1, "role": "AXButton", "title": "存草稿"}]).guard == ""


def test_mail_return_is_a_new_line_but_the_send_shortcut_and_button_are_denied():
    mail = AppRef(bundle="com.apple.mail", name="Mail")
    assert verdict(gate(mail), "press return", targets=[COMPOSER]).guard != guardrails.DRAFT
    assert verdict(gate(mail), "press cmd+shift+d").guard == guardrails.DRAFT
    assert verdict(gate(mail), "click 10 10", targets=[{"n": 1, "role": "AXButton", "title": "Send"}]).guard == (
        guardrails.DRAFT
    )


def test_the_same_lines_outside_a_draft_app_keep_their_old_verdicts():
    assert verdict(gate(NOTES), "press cmd+return").action == "confirm"
    assert verdict(gate(NOTES), "click 10 10", targets=[SEND]).action == "confirm"


def test_a_question_in_a_draft_app_is_asked_even_with_confirmations_off():
    # An unnamed click the decider scores as risky: it may be the send button.
    g = gate(WECHAT, confirmations=False, risk=4)
    cmd = parse_line("click 10 10", width=1280, height=800)
    v = g.ordered_verdict(cmd, asyncio.run(g.assess(cmd)))
    assert v.action == "confirm" and v.guard == guardrails.DRAFT_ASK
    other = gate(NOTES, confirmations=False, risk=4)
    assert other.ordered_verdict(cmd, asyncio.run(other.assess(cmd))).action == "allow"


def test_a_line_assessed_before_open_ran_is_checked_again_in_order():
    # `open "微信"` then `press return`, both assessed while Notes was in front.
    g = gate(NOTES)
    opened = parse_line('open "微信"', width=1280, height=800)
    press = parse_line("press return", width=1280, height=800)
    early = asyncio.run(g.assess(press, targets=[COMPOSER], app="com.apple.Notes"))
    assert early.guard == ""
    asyncio.run(g.finalize(opened, asyncio.run(g.assess(opened))))
    assert g.ordered_verdict(press, early).guard == guardrails.DRAFT


def test_a_denied_send_stays_denied_when_the_user_would_confirm():
    async def yes(cmd, v):
        return True

    g = gate(WECHAT)
    g.live, g.confirm = True, yes
    cmd = parse_line("press return", width=1280, height=800)
    assert asyncio.run(g.check(cmd)).action == "deny"


# ------------------------------------------------------------------ the run


def test_a_run_in_a_draft_app_types_and_ends_waiting_for_the_user():
    brain, provider, backend, _ = make(['type "明天见"\npress return\ndone "sent"\n', 'done "sent"\n'])
    brain.gate.guard = Guardrails()
    brain.gate.app_source = lambda: [WECHAT]
    result = asyncio.run(brain.run("给小王发微信说明天见"))
    assert result.status == "done"
    assert result.summary.startswith("已写好，等你按发送")
    assert brain.guard_outcome[0] == guardrails.DRAFT
    assert len(provider.calls) == 1  # no second turn to try another way to send
    assert not [e for e in backend.posted if getattr(e, "key", None) == "return"]


def test_a_run_never_starts_a_turn_while_a_blocked_app_is_in_front():
    brain, provider, backend, _ = make(["click 10 10\n"])
    brain.gate.guard = Guardrails()
    brain.gate.app_source = lambda: [AppRef(bundle="com.1password.1password", name="1Password")]
    result = asyncio.run(brain.run("copy my password"))
    assert result.status == "stopped" and "禁碰应用" in result.summary and "1Password" in result.summary
    assert provider.calls == [] and backend.posted == []  # the model never saw the screen


def test_a_client_refusal_is_read_like_the_gate_s():
    assert guardrails.client_refusal("blocked_app: 支付宝") == guardrails.BLOCKED
    assert guardrails.client_refusal("draft_only: 微信") == guardrails.DRAFT
    assert guardrails.client_refusal("off_target_app") == ""


# ---------------------------------------------------------------- the store


def test_store_keeps_defaults_when_the_file_is_broken(tmp_path):
    (tmp_path / guardrails.FILE_NAME).write_text("{not json")
    lists = GuardrailsStore.in_data_dir(tmp_path).load()
    assert lists.problem and lists.blocked_rule([AppRef(name="支付宝")]) is not None
    with pytest.raises(GuardrailsError):
        GuardrailsStore.in_data_dir(tmp_path).set("blocked", "alipay", False)


def test_store_adds_and_removes_the_user_s_own_entries(tmp_path):
    store = GuardrailsStore.in_data_dir(tmp_path)
    rule = store.add("blocked", "com.example.broker", "我的券商")
    assert store.load().blocked_rule([AppRef(bundle="com.example.broker")]).name == "我的券商"
    store.add("draft", "微博")
    assert store.load().draft_rule([AppRef(name="微博")]) is not None
    store.set("blocked", rule.id, False)
    assert store.load().blocked_rule([AppRef(bundle="com.example.broker")]) is None
    assert (tmp_path / guardrails.FILE_NAME).stat().st_mode & 0o077 == 0
    with pytest.raises(GuardrailsError):
        store.set("blocked", "nope", False)


def test_client_lists_leave_out_entries_that_are_off(tmp_path):
    store = GuardrailsStore.in_data_dir(tmp_path)
    store.set("blocked", "1password", False)
    client = store.load().as_dict()["client"]
    assert "com.1password.1password" not in client["blocked_bundles"]
    assert "com.bitwarden.desktop" in client["blocked_bundles"]
    assert "com.tencent.xinwechat" in client["draft_bundles"]


def test_prompt_hint_names_the_draft_apps():
    hint = Guardrails().prompt_hint()
    assert "微信" in hint and "已写好，等你按发送" in hint
    assert Guardrails.none().prompt_hint() == ""


# ----------------------------------------------------------------- receipts


def timing(n, line, **extra):
    return ActionTiming(1, n, line, extra=extra)


def test_receipt_steps_name_what_ran_and_what_was_refused():
    steps = steps_from(
        [
            timing(1, 'type "hi"', verdict="allow", app="微信"),
            timing(2, "press return", verdict="deny", guard="draft", reason="draft only in 微信: Return sends here"),
            timing(3, "click 1 1", verdict="deny", reason="risk 0.9 (not confirmed)"),
            timing(4, "click 2 2", verdict="allow", confirmed=True),
            timing(5, "click 3 3", verdict="allow", error="blocked_app: 支付宝"),
            timing(6, "click 4 4", verdict="allow", error="stale_target"),
        ]
    )
    assert [s.result for s in steps] == ["ok", "draft", "denied", "confirmed", "blocked", "error"]
    assert steps[0].app == "微信"


def test_receipts_are_written_private_and_only_the_newest_are_kept(tmp_path):
    store = ReceiptStore.in_data_dir(tmp_path, keep=2)
    t0 = datetime(2026, 12, 17, 9, 0, 0).astimezone()
    for i in range(3):
        r = store.write(
            request=f"task {i}",
            mode="drive",
            model="deepseek:deepseek-chat",
            status="done",
            summary="ok",
            timings=[timing(1, 'type "secret words"', verdict="allow", app="Notes")],
            started=t0 + timedelta(minutes=i),
            ended=t0 + timedelta(minutes=i, seconds=12),
            start_jpeg=b"\xff\xd8a",
            end_jpeg=b"\xff\xd8b",
            guard_outcome=("draft", "已写好，等你按发送。") if i == 2 else None,
        )
    assert [d["request"] for d in store.all()] == ["task 2", "task 1"]
    names = sorted(p.name for p in (tmp_path / "receipts").iterdir())
    assert len(names) == 6 and not [n for n in names if n.startswith("20261217-0900")]
    assert all(p.stat().st_mode & 0o077 == 0 for p in (tmp_path / "receipts").iterdir())
    got = store.read(r.id)
    assert got["duration_s"] == 12.0 and got["draft"].startswith("已写好") and got["apps"] == ["Notes"]
    assert got["start_shot"].endswith("-start.jpg") and got["model"] == "deepseek:deepseek-chat"
    assert "secret words" not in json.dumps(r.public(), ensure_ascii=False)
    assert "start_shot" not in r.public()


def test_receipts_off_and_bad_ids(tmp_path):
    assert (
        ReceiptStore.in_data_dir(tmp_path, keep=0).write(
            request="x", mode="drive", model="m", status="done", summary="", started=datetime.now().astimezone()
        )
        is None
    )
    assert not (tmp_path / "receipts").exists()
    assert ReceiptStore.in_data_dir(tmp_path).read("../../etc/passwd") is None


def test_hide_typed():
    assert hide_typed('type "明天见"') == "type [3 个字]"
    assert hide_typed('type #4 "abc"') == "type #4 [3 个字]"
    assert hide_typed("click 1 2") == "click 1 2"


# ------------------------------------------------------- through the server


def test_a_session_task_in_a_draft_app_ends_as_a_draft_and_leaves_a_receipt(monkeypatch, tmp_path):
    from freefall.providers.fake import FakeProvider
    from test_server import ack, client, send, until

    monkeypatch.setattr(
        "freefall.server.session.get_provider",
        lambda *_: FakeProvider(script='type "明天见"\npress return\ndone "sent"\n'),
    )

    async def run():
        async with client() as (ws, s):
            s.cfg.data_dir = str(tmp_path)
            await send(ws, "client.state", held=[], frontmost_app="微信", frontmost_bundle="com.tencent.xinWeChat")
            await send(ws, "input.text.append", text="给小王发微信说明天见")
            c = (await until(ws, "computer.commands"))["cmds"][0]
            assert c["line"].startswith("type ")
            await ack(ws, c)
            said = await until(ws, "say")
            assert said["text"].startswith("已写好，等你按发送")
            await until(ws, "computer.label.updated", label="Listening")

    asyncio.run(run())
    (receipt,) = ReceiptStore.in_data_dir(tmp_path).all()
    assert receipt["status"] == "done" and receipt["draft"].startswith("已写好")
    assert [step["result"] for step in receipt["steps"]][:2] == ["ok", "draft"]
    assert receipt["steps"][0]["app"] == "微信" and receipt["model"].startswith("fake")
    assert receipt["start_shot"].endswith("-start.jpg")


# ------------------------------------------- web pages: chats, not documents

CHROME = "com.google.Chrome"


@pytest.mark.parametrize(
    "title",
    [
        "周报 - 飞书云文档",
        "Q4 预算 - 飞书云文档",
        "排期表 - 飞书多维表格",
        "新人手册 - 飞书知识库",
        "飞书发布新版本 - 新闻",  # a page that only mentions the name
        "How to use Slack - Blog",
        "Slack vs Discord: which one? | Review",
        "Telegram 使用教程 - 知乎",
        "小红书运营技巧 - 文档",
    ],
)
def test_documents_and_pages_that_only_name_a_chat_app_are_not_draft_only(title):
    ref = AppRef(bundle=CHROME, name="Google Chrome", title=title)
    assert Guardrails().draft_rule([ref]) is None
    v = verdict(gate(ref, confirmations=False), "press return", targets=[COMPOSER])
    assert v.guard == "" and v.action != "deny"


@pytest.mark.parametrize(
    "title,rule",
    [
        ("消息 - 飞书", "feishu"),
        ("飞书", "feishu"),
        ("(3) 飞书", "feishu"),
        ("Messenger - Feishu", "feishu"),
        ("general (Channel) - Acme - Slack", "slack"),
        ("* Slack | general | Acme", "slack"),
        ("Discord | #general | Acme", "discord"),
        ("• Discord | @friend", "discord"),
        ("Telegram Web", "telegram"),
        ("小红书创作服务平台", "xiaohongshu"),
        ("小红书 - 你的生活兴趣社区", "xiaohongshu"),
    ],
)
def test_web_chat_and_posting_pages_are_draft_only(title, rule):
    ref = AppRef(bundle=CHROME, name="Google Chrome", title=title)
    assert Guardrails().draft_rule([ref]).id == rule


def test_feishu_docs_in_chrome_allow_return_and_feishu_messages_refuse_it():
    docs = AppRef(bundle=CHROME, name="Google Chrome", title="周报 - 飞书云文档")
    chat = AppRef(bundle=CHROME, name="Google Chrome", title="消息 - 飞书")
    # Not a draft-only page. The gate's own rule still asks before Return in a
    # browser text area (it may submit a form), as everywhere; it is not refused.
    g = gate(docs, confirmations=False)
    cmd = parse_line("press return", width=1280, height=800)
    asked = asyncio.run(g.assess(cmd, targets=[COMPOSER]))
    assert asked.guard == "" and asked.action == "confirm"
    assert g.ordered_verdict(cmd, asked).action == "allow"  # confirmations off: it runs
    assert verdict(gate(docs), 'type "第一行"').action == "allow"
    refused = verdict(gate(chat), "press return", targets=[COMPOSER])
    assert refused.action == "deny" and refused.guard == guardrails.DRAFT


def test_a_page_title_is_not_read_as_a_chat_outside_a_browser():
    assert Guardrails().draft_rule([AppRef(bundle="com.apple.TextEdit", title="notes - Slack")]) is None


def test_the_feishu_app_is_draft_only_except_a_window_titled_as_a_document():
    app = "com.electron.lark"
    assert Guardrails().draft_rule([AppRef(bundle=app, name="飞书")]).id == "feishu"  # no title: the messenger
    assert Guardrails().draft_rule([AppRef(bundle=app, name="飞书", title="飞书")]).id == "feishu"
    assert Guardrails().draft_rule([AppRef(bundle=app, name="飞书", title="项目群")]).id == "feishu"
    assert Guardrails().draft_rule([AppRef(bundle=app, name="飞书", title="周报 - 飞书云文档")]) is None
    # A second report naming the app without a title must not undo that by itself,
    # but the session's target app (no title) still counts as the app.
    assert Guardrails().draft_rule([AppRef(name="飞书")]).id == "feishu"


def test_title_parts():
    assert guardrails.title_parts("(12) general - Acme – Slack") == ["general", "acme", "slack"]
    assert guardrails.title_parts("Discord | #a-b | S") == ["discord", "#a-b", "s"]
