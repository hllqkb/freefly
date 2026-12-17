"""Free-quota keeper (src/freefall/quota.py, docs/quota.md).

When the planner's service is out of quota, limits the rate or refuses the
key, the task goes on with the next configured service, the user is told, and
the failed one is left alone for a cooldown. No network: every HTTP call goes
to a fake transport, with the error bodies the services document."""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest

from freefall import cli, quota
from freefall import config as config_mod
from freefall.commands import NORM1000, PIXELS
from freefall.config import CN_PRESETS, Config, cn_safety_check, load_config
from freefall.decide.fake import FakeDecider
from freefall.providers import _http, get_provider
from freefall.providers.base import Message, ProviderError
from freefall.quota import AUTH, COOLING, QUOTA, RATE, FallbackProvider, Status, classify
from freefall.types import Frame
from test_brain import _clicks, _live

FRAME = Frame(b"jpg", 4, 2, 0.0)
MSGS = [Message("system", "sys"), Message("user", "do it")]
ZHIPU = "zhipu:glm-4.6v-flash"
ARK = f"ark:{CN_PRESETS['ark'].planner}"
BAILIAN = f"bailian:{CN_PRESETS['bailian'].planner}"
SILICON = f"siliconflow:{CN_PRESETS['siliconflow'].planner}"
HOSTS = {
    "open.bigmodel.cn": "zhipu",
    "api.siliconflow.cn": "siliconflow",
    "dashscope.aliyuncs.com": "bailian",
    "ark.cn-beijing.volces.com": "ark",
}
KEYS = ("OPENAI_API_KEY", "ANTHROPIC_API_KEY", *(p.key_env for p in CN_PRESETS.values()))


def sse(text="click 10 20\n") -> httpx.Response:
    events = [{"choices": [{"delta": {"content": text}}]}]
    body = "".join(f"data: {json.dumps(e)}\n\n" for e in events) + "data: [DONE]\n\n"
    return httpx.Response(200, content=body.encode(), headers={"content-type": "text/event-stream"})


def err(status, body, **headers) -> httpx.Response:
    return httpx.Response(status, json=body, headers=headers)


# The bodies each service documents (docs/quota.md), or returned to a probe
# with an invalid key on 2026-12-17.
ZHIPU_RATE = err(429, {"error": {"code": "1302", "message": "您的账户已达到速率限制，请您控制请求频率"}})
ZHIPU_BUSY = err(429, {"error": {"code": "1305", "message": "该模型当前访问量过大，请您稍后再试"}})
ZHIPU_ARREARS = err(429, {"error": {"code": "1113", "message": "您的账户已欠费，请充值后重试"}})
ZHIPU_CAP = err(429, {"error": {"code": "1308", "message": "已达到 100 次 的使用上限，限额将在 明天 重置"}})
ZHIPU_AUTH = err(401, {"error": {"code": "1000", "message": "身份验证失败"}})
ZHIPU_PROBE = err(401, {"error": {"code": "401", "message": "令牌已过期或验证不正确"}})
SILICON_RATE = err(429, {"code": 50603, "message": "Request was rejected due to rate limiting.", "data": None})
SILICON_AUTH = err(401, {"code": 30014, "data": None, "message": "Token is invalid."})
SILICON_FORBIDDEN = err(403, {"code": 30003, "message": "Model requires real-name verification.", "data": None})
BAILIAN_FREE_USED = err(
    403,
    {
        "error": {
            "code": "AllocationQuota.FreeTierOnly",
            "message": "The free tier of the model has been exhausted. If you wish to continue access the model on "
            'a paid basis, please disable the "use free tier only" mode in the management console.',
        }
    },
)
BAILIAN_FREE_NO_PAID = err(429, {"error": {"code": "insufficient_quota", "message": "Free allocated quota exceeded."}})
BAILIAN_ARREARS = err(
    400,
    {
        "error": {
            "code": "Arrearage",
            "message": "Access denied, please make sure your account is in good standing.",
        }
    },
)
BAILIAN_RATE = err(429, {"error": {"code": "limit_requests", "message": "You have exceeded your request limit."}})
BAILIAN_TPM = err(429, {"error": {"code": "insufficient_quota", "message": "Allocated quota exceeded."}})
BAILIAN_AUTH = err(401, {"error": {"code": "invalid_api_key", "message": "Incorrect API key provided."}})
ARK_FREE_USED = err(
    429,
    {
        "error": {
            "code": "QuotaExceeded",
            "message": "Your account [1] has exhausted its free trial quota for the [m] model.",
        }
    },
)
ARK_SAFE_MODE = err(
    429,
    {
        "error": {
            "code": "SetLimitExceeded",
            "message": "Your account [1] has reached the set usage limit for the [m] model, and the model service "
            "has been paused.",
        }
    },
)
ARK_OVERDUE = err(
    403,
    {
        "error": {
            "code": "AccountOverdueError",
            "message": "The request failed because your account has an overdue balance.",
        }
    },
)
ARK_RPM = err(
    429,
    {
        "error": {
            "code": "ModelAccountRpmRateLimitExceeded",
            "message": "RPM (Requests Per Minute) limit of the model is exceeded.",
        }
    },
)
ARK_AUTH = err(
    401,
    {
        "error": {
            "code": "AuthenticationError",
            "message": "The API key or AK/SK in the request is missing or invalid.",
        }
    },
)
ARK_DENIED = err(403, {"error": {"code": "AccessDenied", "message": "The request failed: no access."}})


@pytest.fixture
def env(monkeypatch, tmp_path):
    """No user config, every domestic key set, a data folder of its own."""
    for name in KEYS:
        monkeypatch.delenv(name, raising=False)
    for name in list(__import__("os").environ):
        if name.startswith("FREEFALL_"):
            monkeypatch.delenv(name)
    for preset in CN_PRESETS.values():
        monkeypatch.setenv(preset.key_env, "test-key-not-real")
    monkeypatch.setattr(config_mod, "CONFIG_PATHS", [tmp_path / "none.toml"])
    monkeypatch.chdir(tmp_path)
    return monkeypatch


@pytest.fixture
def web(monkeypatch):
    """replies[vendor] = a Response, or a list played one per call (the last
    one repeats). calls = the vendors asked, in order."""
    replies: dict[str, object] = {}
    calls: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        vendor = HOSTS[request.url.host]
        calls.append(vendor)
        reply = replies[vendor]
        if isinstance(reply, list):
            reply = reply.pop(0) if len(reply) > 1 else reply[0]
        return httpx.Response(reply.status_code, content=reply.content, headers=reply.headers)

    c = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    monkeypatch.setattr(_http, "client", lambda base_url="": c)
    return replies, calls


def cfg_for(tmp_path, *fallback, cooldown=60.0, provider=ZHIPU) -> Config:
    cfg = Config(provider=provider, data_dir=str(tmp_path / "data"), fallback_cooldown_s=cooldown)
    cfg.fallback = list(fallback)
    cfg.named = frozenset({"fallback"})
    return cfg


def ask(provider) -> str:
    async def go() -> str:
        return "".join([c async for c in provider.stream(MSGS, images=(FRAME,), max_tokens=50)])

    return asyncio.run(go())


def error_of(vendor: str, reply: httpx.Response, web) -> ProviderError:
    replies, _ = web
    replies[vendor] = reply
    spec = {"zhipu": ZHIPU, "ark": ARK, "bailian": BAILIAN, "siliconflow": SILICON}[vendor]
    with pytest.raises(ProviderError) as caught:
        ask(get_provider(spec, Config()))
    return caught.value


# ------------------------------------------------------------ classify
@pytest.mark.parametrize(
    "vendor, reply, kind",
    [
        ("zhipu", ZHIPU_RATE, RATE),
        ("zhipu", ZHIPU_BUSY, RATE),
        ("zhipu", ZHIPU_ARREARS, QUOTA),  # 429 like a rate limit: the code says arrears
        ("zhipu", ZHIPU_CAP, QUOTA),
        ("zhipu", ZHIPU_AUTH, AUTH),
        ("zhipu", ZHIPU_PROBE, AUTH),
        ("siliconflow", SILICON_RATE, RATE),
        ("siliconflow", SILICON_AUTH, AUTH),
        ("siliconflow", SILICON_FORBIDDEN, AUTH),
        ("bailian", BAILIAN_FREE_USED, QUOTA),  # 403 like a refused key: the code says quota
        ("bailian", BAILIAN_FREE_NO_PAID, QUOTA),
        ("bailian", BAILIAN_ARREARS, QUOTA),
        ("bailian", BAILIAN_RATE, RATE),
        ("bailian", BAILIAN_TPM, RATE),
        ("bailian", BAILIAN_AUTH, AUTH),
        ("ark", ARK_FREE_USED, QUOTA),
        ("ark", ARK_SAFE_MODE, QUOTA),
        ("ark", ARK_OVERDUE, QUOTA),
        ("ark", ARK_RPM, RATE),
        ("ark", ARK_AUTH, AUTH),
        ("ark", ARK_DENIED, AUTH),
    ],
)
def test_each_documented_error_is_read_as_rate_quota_or_key(env, web, vendor, reply, kind):
    assert classify(error_of(vendor, reply, web)) == kind


@pytest.mark.parametrize(
    "reply",
    [
        err(400, {"error": {"code": "1210", "message": "API 调用参数有误"}}),
        err(400, {"error": {"code": "1301", "message": "输入内容可能包含敏感信息"}}),
        err(404, {"error": {"code": "1211", "message": "模型不存在"}}),
        err(500, {"error": {"message": "内部错误"}}),
        err(503, {"error": {"code": "ServiceConnectionRefused", "message": "upstream failed"}}),
    ],
)
def test_other_http_errors_are_not_a_reason_to_change_the_model(env, web, reply):
    assert classify(error_of("zhipu", reply, web)) is None


def test_failures_that_are_not_an_answer_from_the_service_do_not_count():
    request = httpx.Request("POST", "https://open.bigmodel.cn/api/paas/v4/chat/completions")
    assert classify(httpx.ReadTimeout("timed out", request=request)) is None
    assert classify(httpx.ConnectError("refused", request=request)) is None
    assert classify(ProviderError("the planner returned no text")) is None
    assert classify(ProviderError("open.bigmodel.cn sent no stream events (reply type text/html)")) is None
    assert classify(ValueError("1113")) is None
    # A number in the message is not a code: only "(1113)" after the message is.
    assert classify(ProviderError("HTTP 400 from host: max_tokens must be below 1113", status=400)) is None


def test_an_error_event_inside_the_stream_is_read_by_its_code(env, web):
    replies, _ = web
    body = 'data: {"error": {"code": "1113", "message": "您的账户已欠费，请充值后重试"}}\n\ndata: [DONE]\n\n'
    replies["zhipu"] = httpx.Response(200, content=body.encode(), headers={"content-type": "text/event-stream"})
    with pytest.raises(ProviderError) as caught:
        ask(get_provider(ZHIPU, Config()))
    assert "(1113)" in str(caught.value) and classify(caught.value) == QUOTA


def test_a_missing_key_counts_as_a_refused_key():
    assert classify(ProviderError("no zhipu API key (set ZHIPU_API_KEY)")) == AUTH


def test_cooldown_lengths(tmp_path):
    cfg = cfg_for(tmp_path, cooldown=45)
    assert quota.cooldown_s(RATE, ProviderError("HTTP 429", status=429), cfg) == 45
    assert quota.cooldown_s(RATE, ProviderError("HTTP 429", status=429, retry_after=120), cfg) == 120
    assert quota.cooldown_s(RATE, ProviderError("HTTP 429", status=429, retry_after=5), cfg) == 45
    assert quota.cooldown_s(RATE, ProviderError("HTTP 429", status=429, retry_after=99999), cfg) == 3600
    assert quota.cooldown_s(QUOTA, None, cfg) == quota.QUOTA_COOLDOWN_S
    assert quota.cooldown_s(AUTH, None, cfg) == quota.AUTH_COOLDOWN_S


# --------------------------------------------------------------- chain
def test_without_a_list_the_backups_are_the_free_domestic_services_with_a_key(env):
    cfg = load_config()
    assert cfg.provider == ZHIPU and "fallback" not in cfg.named
    # SiliconFlow's vision models are billed per token: never added by itself.
    assert quota.chain(cfg) == [ZHIPU, ARK, BAILIAN]
    env.delenv("ARK_API_KEY")
    assert quota.chain(load_config()) == [ZHIPU, BAILIAN]
    assert quota.chain(load_config(overrides={"provider": ARK})) == [ARK, ZHIPU, BAILIAN]


def test_a_named_list_is_used_as_written_and_an_empty_one_turns_it_off(env, tmp_path):
    path = tmp_path / "c.toml"
    path.write_text(f'provider = "{ZHIPU}"\nfallback = ["{SILICON}", "{ZHIPU}", "{ARK}", "openai:gpt-6-luna"]\n')
    cfg = load_config(path)
    assert "fallback" in cfg.named
    assert quota.chain(cfg) == [ZHIPU, SILICON, ARK]  # no copy of the planner, none without a key
    path.write_text("fallback = []\n")
    assert quota.chain(load_config(path)) == [ZHIPU]
    env.setenv("FREEFALL_FALLBACK", f"{BAILIAN}, {ARK}")
    assert quota.chain(load_config()) == [ZHIPU, BAILIAN, ARK]
    env.setenv("FREEFALL_FALLBACK", "off")
    assert quota.chain(load_config()) == [ZHIPU]


def test_a_planner_on_this_computer_or_without_a_key_gets_no_backup_by_itself(env):
    assert quota.chain(load_config(overrides={"provider": "ollama:qwen3-vl:4b"})) == ["ollama:qwen3-vl:4b"]
    assert quota.chain(load_config(overrides={"provider": "fake:demo"})) == ["fake:demo"]
    assert quota.chain(load_config(overrides={"provider": "claude-cli:claude-haiku-5-5"})) == [
        "claude-cli:claude-haiku-5-5"
    ]


def test_a_working_directory_config_cannot_add_backups(env, tmp_path, capsys):
    (tmp_path / "freefall.toml").write_text(f'fallback = ["{SILICON}"]\nfallback_cooldown_s = 0\n')
    env.setattr(config_mod, "CONFIG_PATHS", [tmp_path / "none.toml", config_mod.CWD_CONFIG])
    cfg = load_config()
    assert "fallback" not in cfg.named and cfg.fallback == [] and cfg.fallback_cooldown_s == 60.0
    assert "ignoring fallback" in capsys.readouterr().err


def test_serve_flags(env):
    args = cli.build_parser().parse_args(["serve", "--fallback", f"{ARK},{SILICON}"])
    assert quota.chain(cli._config_from_args(args)) == [ZHIPU, ARK, SILICON]
    args = cli.build_parser().parse_args(["serve", "--fallback", ""])
    assert quota.chain(cli._config_from_args(args)) == [ZHIPU]
    args = cli.build_parser().parse_args(["serve"])
    assert quota.chain(cli._config_from_args(args)) == [ZHIPU, ARK, BAILIAN]


def test_a_negative_cooldown_is_refused(env):
    env.setenv("FREEFALL_FALLBACK_COOLDOWN_S", "-1")
    with pytest.raises(config_mod.ConfigError, match="fallback_cooldown_s"):
        load_config()


# ------------------------------------------------------------ switching
def planner(cfg, clock=None):
    status = Status.in_data_dir(cfg.data_dir, clock or __import__("time").time)
    seen: list[tuple[str, str, str]] = []
    p = FallbackProvider(quota.chain(cfg), cfg, status=status, on_switch=lambda *a: seen.append(a))
    return p, seen, status


@pytest.mark.parametrize("reply, kind", [(ZHIPU_RATE, RATE), (ZHIPU_ARREARS, QUOTA), (ZHIPU_AUTH, AUTH)])
def test_the_next_service_answers_the_same_call_and_the_user_is_told(env, web, tmp_path, reply, kind):
    replies, calls = web
    replies.update(zhipu=reply, ark=sse("click 1 2\n"))
    p, seen, status = planner(cfg_for(tmp_path, ARK))
    assert p.name == ZHIPU
    assert ask(p) == "click 1 2\n"
    assert calls == ["zhipu", "ark"]
    assert seen == [(ZHIPU, ARK, kind)]
    assert p.name == ARK and p.active == 1
    row = status.row(ZHIPU)
    assert row["state"] == "cooling" and row["error_kind"] == kind and row["last_ok"] is None
    assert status.row(ARK)["state"] == "ok" and status.row(ARK)["last_ok"] is not None
    # The rest of the task stays on the backup: the first one is not asked again.
    assert ask(p) == "click 1 2\n"
    assert calls == ["zhipu", "ark", "ark"] and len(seen) == 1


def test_the_status_file_is_private_and_holds_no_key(env, web, tmp_path):
    replies, _ = web
    replies.update(zhipu=ZHIPU_RATE, ark=sse())
    cfg = cfg_for(tmp_path, ARK)
    ask(planner(cfg)[0])
    path = tmp_path / "data" / quota.FILE_NAME
    text = path.read_text()
    assert path.stat().st_mode & 0o077 == 0
    assert "test-key-not-real" not in text
    data = json.loads(text)
    assert data["version"] == 1 and set(data["specs"]) == {ZHIPU, ARK}
    assert "1302" in data["specs"][ZHIPU]["error_text"]


def test_the_next_task_skips_the_first_service_until_its_cooldown_ends(env, web, tmp_path):
    replies, calls = web
    now = [1000.0]
    replies.update(zhipu=[ZHIPU_RATE, sse("click 7 7\n")], ark=sse("click 1 2\n"))
    cfg = cfg_for(tmp_path, ARK, cooldown=60)
    ask(planner(cfg, lambda: now[0])[0])
    now[0] += 30  # a new task, half a minute later
    p, seen, status = planner(cfg, lambda: now[0])
    assert p.active == 1 and status.cooling_until(ZHIPU) == 1060.0
    assert ask(p) == "click 1 2\n"
    assert seen == [(ZHIPU, ARK, COOLING)] and calls == ["zhipu", "ark", "ark"]
    now[0] += 31  # the cooldown is over: the first service is tried again
    p, seen, status = planner(cfg, lambda: now[0])
    assert p.active == 0 and ask(p) == "click 7 7\n" and seen == []
    assert status.row(ZHIPU)["state"] == "ok"


def test_every_service_is_tried_and_the_last_error_is_raised(env, web, tmp_path):
    replies, calls = web
    replies.update(zhipu=ZHIPU_ARREARS, ark=ARK_FREE_USED, bailian=BAILIAN_FREE_USED)
    p, seen, status = planner(cfg_for(tmp_path, ARK, BAILIAN))
    with pytest.raises(ProviderError) as caught:
        ask(p)
    assert calls == ["zhipu", "ark", "bailian"]
    assert "AllocationQuota.FreeTierOnly" in str(caught.value) and caught.value.status == 403
    assert seen == [(ZHIPU, ARK, QUOTA), (ARK, BAILIAN, QUOTA)]
    assert [status.row(s)["state"] for s in (ZHIPU, ARK, BAILIAN)] == ["cooling"] * 3
    # All are cooling down: the next call still asks one of them instead of nothing.
    with pytest.raises(ProviderError):
        ask(p)
    assert calls == ["zhipu", "ark", "bailian", "bailian"]


def test_an_ordinary_failure_stays_on_the_same_service(env, web, tmp_path):
    replies, calls = web
    replies.update(zhipu=err(500, {"error": {"message": "内部错误"}}), ark=sse())
    p, seen, status = planner(cfg_for(tmp_path, ARK))
    with pytest.raises(ProviderError, match="HTTP 500"):
        ask(p)
    assert calls == ["zhipu"] and seen == [] and p.active == 0
    assert status.row(ZHIPU)["state"] == "unused"


def test_once_text_arrived_the_reply_is_never_started_over_elsewhere(tmp_path):
    class Half:
        name = ZHIPU

        async def stream(self, messages, **kw):
            yield "click 1 2\n"
            raise ProviderError("HTTP 429 from open.bigmodel.cn: busy (1302)", status=429)

    class Other(Half):
        name = ARK

    cfg = cfg_for(tmp_path, ARK)
    built = {ZHIPU: Half(), ARK: Other()}
    seen: list = []
    p = FallbackProvider([ZHIPU, ARK], cfg, on_switch=lambda *a: seen.append(a), build=lambda spec, _: built[spec])
    with pytest.raises(ProviderError, match="1302"):
        ask(p)
    assert seen == [] and p.active == 0


def test_a_backup_that_cannot_be_built_is_passed_over(env, web, tmp_path):
    replies, calls = web
    replies.update(zhipu=ZHIPU_RATE, ark=sse("click 3 3\n"))
    p, seen, _ = planner(cfg_for(tmp_path, "nosuchvendor:model", ARK))
    assert ask(p) == "click 3 3\n"
    assert calls == ["zhipu", "ark"] and seen == [(ZHIPU, ARK, RATE)]


def test_the_coordinate_space_follows_the_model_that_answers(env, web, tmp_path):
    replies, _ = web
    replies.update(zhipu=ZHIPU_RATE, ark=sse())
    p, _, _ = planner(cfg_for(tmp_path, ARK))
    assert p.coordinate_space == NORM1000 and p.supports_images  # glm-4.6v-flash
    ask(p)
    assert p.coordinate_space == PIXELS and p.model == CN_PRESETS["ark"].planner
    assert p.timing is p.provider.timing


def test_one_planner_is_not_wrapped(env, tmp_path):
    cfg = cfg_for(tmp_path)
    assert not isinstance(quota.planner(cfg), FallbackProvider)
    assert isinstance(quota.planner(cfg_for(tmp_path, ARK)), FallbackProvider)


# ------------------------------------------------------- the brain loop
def test_a_task_goes_on_with_the_backup_without_a_failed_turn(env, web, tmp_path):
    replies, calls = web
    replies.update(zhipu=ZHIPU_ARREARS, ark=[sse("click 100 200\n"), sse('done "ok"\n')])
    brain, _, backend, _ = _live(
        "", decider=FakeDecider({"risk": 0, "step_done": 0.99}), max_turns=2, early_done_threshold=None
    )
    p, seen, _ = planner(cfg_for(tmp_path, ARK))
    brain.provider = p
    waits: list[float] = []

    async def no_wait(s):
        waits.append(s)

    brain._blip_sleep = no_wait
    result = asyncio.run(brain.run("open the report"))
    assert result.status == "done", result.error
    assert calls == ["zhipu", "ark", "ark"] and waits == []  # no retry wait: the backup answered the same turn
    assert _clicks(backend) == 1 and seen == [(ZHIPU, ARK, QUOTA)]
    assert brain.space == PIXELS  # the backup's space from the next turn on


# ---------------------------------------------------- the safety check
def test_the_paired_safety_check_follows_the_planner(env, tmp_path):
    cfg = cfg_for(tmp_path, ARK)
    paired = cn_safety_check("zhipu")
    assert quota.paired_safety_check(paired, ZHIPU, ARK, cfg) == cn_safety_check("ark")
    # Back to the first one later in the chain.
    assert quota.paired_safety_check(cn_safety_check("ark"), ARK, ZHIPU, cfg) == paired
    # A decider on another service, or one the user named, stays.
    assert quota.paired_safety_check("openai:gpt-6-luna", ZHIPU, ARK, cfg) is None
    assert quota.paired_safety_check("local", ZHIPU, ARK, cfg) is None
    cfg.named = cfg.named | {"decider"}
    assert quota.paired_safety_check(paired, ZHIPU, ARK, cfg) is None
    cfg.named = frozenset({"fallback"})
    assert quota.paired_safety_check(paired, ZHIPU, "openai:gpt-6-luna", cfg) is None
    env.delenv("ARK_API_KEY")
    assert quota.paired_safety_check(paired, ZHIPU, ARK, cfg) is None


# ------------------------------------------------------------- session
def test_a_session_task_switches_tells_the_client_and_moves_the_safety_check(env, web, monkeypatch):
    from test_server import ack, frame, send, until
    from ws_test_server import APP_OWNER_TOKEN, owner_fields, socket_dir, ws_connection

    from freefall.server import Hub

    replies, calls = web
    replies.update(zhipu=ZHIPU_ARREARS, ark=sse('done "ok"\n'))
    env.delenv("OPENAI_API_KEY", raising=False)
    cfg = load_config(overrides={"stt": "fake:search", "fallback": [ARK]})
    assert cli.serve_notes(cfg) and cfg.decider == cn_safety_check("zhipu")  # paired by domestic_jobs

    async def run():
        hub = Hub(cfg, owner_token=APP_OWNER_TOKEN)
        with socket_dir() as tmp:
            async with ws_connection(hub.websocket, tmp + "/ws") as ws:
                await send(ws, "session.create", mode="dry-run", modes=["dry-run"], **owner_fields(APP_OWNER_TOKEN))
                created = await until(ws, "session.created")
                assert created["provider"] == ZHIPU and created["fallback"] == [ARK]
                await ws.send(frame())
                await send(ws, "media.frame.meta", seq=17, display=7)
                s = next(iter(hub.sessions))
                await s.ring.wait_first()
                await send(ws, "input.text.append", text="tidy up the report please")
                switched = await until(ws, "model.switched")
                assert switched["from"] == ZHIPU and switched["to"] == ARK and switched["reason"] == QUOTA
                assert switched["from_name"] == "智谱" and switched["to_name"] == "火山方舟"
                assert switched["decider"] == cn_safety_check("ark") and switched["task_id"]
                assert "no quota or balance left" in switched["text"]
                await ack(ws, (await until(ws, "computer.commands"))["cmds"][0])  # the backup's `done` line
                await until(ws, "task.updated", state="done")

    asyncio.run(run())
    assert calls[:2] == ["zhipu", "ark"]
    assert cfg.decider == cn_safety_check("zhipu")  # the next task starts from the configured pair again


# ----------------------------------------------------------------- cli
def quota_json(capsys, *argv) -> dict:
    args = cli.build_parser().parse_args(["quota", "--json", *argv])
    code = args.func(args)
    out = json.loads(capsys.readouterr().out)
    assert (code == 0) == out["ok"]
    return out


def test_quota_command_lists_the_chain_and_the_status(env, web, tmp_path, capsys):
    env.setenv("FREEFALL_DATA_DIR", str(tmp_path / "data"))
    replies, calls = web
    out = quota_json(capsys, "--fallback", f"{ARK},{SILICON}", "--specs", f"{ZHIPU},{ARK},{SILICON},{BAILIAN}")
    assert out["chain"] == [ZHIPU, ARK, SILICON] and out["test"] is None and calls == []
    rows = {r["spec"]: r for r in out["rows"]}
    assert [r["state"] for r in out["rows"]] == ["unused"] * 4
    assert rows[BAILIAN]["in_chain"] is False and rows[ARK]["in_chain"] is True
    assert rows[ZHIPU]["name"] == "智谱" and rows[ZHIPU]["key"] is True
    # No service has a balance API for the model key: never a number.
    assert all(r["balance"] is None for r in out["rows"])
    assert "test-key-not-real" not in json.dumps(out)


def test_quota_test_records_the_result_and_a_success_ends_the_cooldown(env, web, tmp_path, capsys):
    env.setenv("FREEFALL_DATA_DIR", str(tmp_path / "data"))
    replies, calls = web
    replies["zhipu"] = ZHIPU_AUTH
    out = quota_json(capsys, "--test", ZHIPU)
    assert out["test"]["ok"] is False and out["test"]["kind"] == AUTH and "1000" in out["test"]["error"]
    row = out["rows"][0]
    assert row["spec"] == ZHIPU and row["state"] == "cooling" and row["error_kind"] == AUTH
    replies["zhipu"] = sse("ok")
    out = quota_json(capsys, "--test", ZHIPU)
    assert out["test"]["ok"] is True and out["test"]["ms"] >= 0
    assert out["rows"][0]["state"] == "ok" and out["rows"][0]["cooldown_until"] is None
    assert calls == ["zhipu", "zhipu"]


def test_quota_command_in_plain_words(env, web, tmp_path, capsys):
    env.setenv("FREEFALL_DATA_DIR", str(tmp_path / "data"))
    args = cli.build_parser().parse_args(["quota"])
    assert args.func(args) == 0
    text = capsys.readouterr().out
    assert f"{ZHIPU}, {ARK}, {BAILIAN}" in text and f"{ARK}: unused" in text and "balance: none" in text
