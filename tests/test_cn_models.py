"""Domestic (mainland China) model services: config.CN_PRESETS.

Each is the OpenAI-compatible provider with a base URL, a key variable and
default models; the default planner is the free one. No network: every HTTP
call goes to a fake transport. Sources and quotas: docs/cn-models.md."""

from __future__ import annotations

import asyncio
import json
import re
from email import policy
from email.parser import BytesParser
from pathlib import Path

import httpx
import pytest

from freefall import first_model
from freefall.audio import stt as stt_mod
from freefall.audio.stt import AudioTooLong, MissingSTTKey, make_stt
from freefall.cli import APP_PROVIDERS, KEY_ENV_FOR, _key_vendor, domestic_jobs, serve_notes
from freefall.commands import NORM1000, PIXELS
from freefall.config import CN_PRESETS, Config, check_base_url, cn_safety_check
from freefall.decide import get_decider
from freefall.providers import _http, get_provider
from freefall.providers.base import Message, ProviderError
from freefall.safety import egress
from freefall.types import Frame

ROOT = Path(__file__).resolve().parents[1]
FRAME = Frame(b"jpg", 4, 2, 0.0)
MSGS = [Message("system", "sys"), Message("user", "do it")]
VENDORS = sorted(CN_PRESETS)
KEYS = ("OPENAI_API_KEY", "DEEPSEEK_API_KEY", *(p.key_env for p in CN_PRESETS.values()))


def sse(events) -> httpx.Response:
    body = "".join(f"data: {json.dumps(e)}\n\n" for e in events) + "data: [DONE]\n\n"
    return httpx.Response(200, content=body.encode(), headers={"content-type": "text/event-stream"})


@pytest.fixture
def no_keys(monkeypatch):
    for name in KEYS:
        monkeypatch.delenv(name, raising=False)
    for vendor in CN_PRESETS:
        monkeypatch.delenv(f"FREEFALL_{vendor.upper()}_BASE_URL", raising=False)


@pytest.fixture
def mock(monkeypatch):
    seen: list[httpx.Request] = []

    def install(handler):
        def wrapped(request: httpx.Request) -> httpx.Response:
            seen.append(request)
            return handler(request)

        c = httpx.AsyncClient(transport=httpx.MockTransport(wrapped))
        monkeypatch.setattr(_http, "client", lambda base_url="": c)
        monkeypatch.setattr(stt_mod, "client", lambda base_url="": c)
        return seen

    return install


def collect(provider) -> list[str]:
    async def go() -> list[str]:
        return [c async for c in provider.stream(MSGS, images=(FRAME,), max_tokens=50)]

    return asyncio.run(go())


def test_the_default_planner_is_the_free_domestic_model(no_keys):
    cfg = Config()
    assert cfg.provider == "zhipu:glm-4.6v-flash" == first_model.default_spec()
    assert first_model.default_spec({}) == "zhipu:glm-4.6v-flash"
    assert _key_vendor(cfg.provider) == "zhipu" and KEY_ENV_FOR["zhipu"] == "ZHIPU_API_KEY"


@pytest.mark.parametrize("vendor", VENDORS)
def test_every_preset_is_an_https_endpoint_with_a_key_and_models(vendor):
    p = CN_PRESETS[vendor]
    check_base_url(vendor, p.base_url)
    assert p.base_url.startswith("https://") and not p.base_url.endswith("/")
    assert p.key_url.startswith("https://") and p.key_env.endswith("_API_KEY") and p.planner
    cfg = Config()
    assert cfg.key_envs[vendor] == [p.key_env] and cfg.base_url(vendor) == p.base_url
    assert APP_PROVIDERS[p.name.lower()] == vendor
    # Hosted: never treated as a server on this computer (safety/egress.py).
    assert not egress.is_local("provider", f"{vendor}:{p.planner}", cfg)
    assert not egress.is_local("decider", cn_safety_check(vendor), cfg)
    assert not egress.stt_is_local(f"{vendor}:{p.stt or 'x'}", cfg)


@pytest.mark.parametrize("vendor", VENDORS)
def test_preset_streams_chat_completions_with_its_key_and_fields(vendor, mock, monkeypatch, no_keys):
    p = CN_PRESETS[vendor]
    seen = mock(
        lambda r: sse(
            [
                {"choices": [{"delta": {"role": "assistant", "content": None, "reasoning_content": "hidden"}}]},
                {"choices": [{"delta": {"content": "click 1 2\n"}}]},
                {"choices": [], "usage": {"prompt_tokens": 7, "completion_tokens": 2}},
            ]
        )
    )
    monkeypatch.setenv(p.key_env, "k-test")
    provider = get_provider(f"{vendor}:{p.planner}", Config())
    assert provider.name == f"{vendor}:{p.planner}" and provider.supports_images
    assert collect(provider) == ["click 1 2\n"]  # reasoning never reaches the command parser
    assert str(seen[0].url) == f"{p.base_url}/chat/completions"
    assert seen[0].headers["authorization"] == "Bearer k-test"
    body = json.loads(seen[0].content)
    assert body["model"] == p.planner and body["stream"] is True
    assert body["messages"][-1]["content"][0]["image_url"]["url"].startswith("data:image/jpeg;base64,")
    for field, value in p.extra:
        assert body[field] == value
    assert (provider.timing.input_tokens, provider.timing.output_tokens) == (7, 2)


def test_thinking_is_off_where_the_service_thinks_by_default(monkeypatch, no_keys):
    monkeypatch.setenv("ZHIPU_API_KEY", "k")
    monkeypatch.setenv("ARK_API_KEY", "k")
    for spec in ("zhipu:glm-4.6v-flash", "ark:doubao-seed-2-1-lite-260915"):
        assert get_provider(spec, Config()).payload(MSGS, (), 50)["thinking"] == {"type": "disabled"}
    # A plain OpenAI-compatible server gets no vendor field.
    assert "thinking" not in get_provider("openai-compatible:m", Config()).payload(MSGS, (), 50)


def test_coordinates_follow_the_model_family(monkeypatch, no_keys):
    monkeypatch.setenv("DASHSCOPE_API_KEY", "k")
    monkeypatch.setenv("SILICONFLOW_API_KEY", "k")
    monkeypatch.setenv("ZHIPU_API_KEY", "k")
    monkeypatch.setenv("ARK_API_KEY", "k")
    assert get_provider("bailian:qwen3-vl-plus", Config()).coordinate_space == NORM1000
    assert get_provider("siliconflow:Qwen/Qwen3-VL-32B-Instruct", Config()).coordinate_space == NORM1000
    assert get_provider("zhipu:glm-4.6v-flash", Config()).coordinate_space == NORM1000
    assert get_provider("zhipu:glm-4.7-flash", Config()).coordinate_space == PIXELS  # text model, no grid
    assert get_provider("ark:doubao-seed-2-1-lite-260915", Config()).coordinate_space == PIXELS


@pytest.mark.parametrize("vendor", VENDORS)
def test_a_preset_without_its_key_sends_nothing(vendor, mock, no_keys):
    seen = mock(lambda r: sse([]))
    p = CN_PRESETS[vendor]
    with pytest.raises(ProviderError, match=p.key_env):
        collect(get_provider(f"{vendor}:{p.planner}", Config()))
    assert seen == []


def test_a_base_url_override_moves_the_preset(mock, monkeypatch, no_keys):
    seen = mock(lambda r: sse([{"choices": [{"delta": {"content": "done\n"}}]}]))
    monkeypatch.setenv("ZHIPU_API_KEY", "k")
    monkeypatch.setenv("FREEFALL_ZHIPU_BASE_URL", "https://gateway.example/v4/")
    assert collect(get_provider("zhipu:glm-4.6v-flash", Config())) == ["done\n"]
    assert str(seen[0].url) == "https://gateway.example/v4/chat/completions"


def test_the_safety_check_is_the_vision_model_answering_in_json(mock, monkeypatch, no_keys):
    answer = {"answers": [{"name": "risk", "type": "score", "score": 1}]}
    seen = mock(lambda r: sse([{"choices": [{"delta": {"content": json.dumps(answer)}}]}]))
    monkeypatch.setenv("ZHIPU_API_KEY", "k")
    spec = cn_safety_check("zhipu")
    assert spec == "structured:zhipu:glm-4.6v-flash" and _key_vendor(spec) == "zhipu"
    decider = get_decider(spec, Config())
    from freefall.decide import Question

    out = asyncio.run(decider.decide([Question("risk", "score", "how risky", levels=5)], text="t", images=(FRAME,)))
    assert out[0].score == 1.0 and out[0].backend == spec
    body = json.loads(seen[0].content)
    assert body["model"] == "glm-4.6v-flash" and body["thinking"] == {"type": "disabled"}
    assert str(seen[0].url) == "https://open.bigmodel.cn/api/paas/v4/chat/completions"


def _form(req: httpx.Request) -> dict:
    header = f"Content-Type: {req.headers['content-type']}\r\n\r\n".encode("ascii")
    parts = BytesParser(policy=policy.default).parsebytes(header + req.content)
    return {part.get_param("name", header="content-disposition"): part for part in parts.iter_parts()}


@pytest.mark.parametrize("vendor", [v for v in VENDORS if CN_PRESETS[v].stt])
def test_speech_to_text_posts_to_the_presets_transcriptions(vendor, mock, monkeypatch, no_keys):
    p = CN_PRESETS[vendor]
    seen = mock(lambda r: httpx.Response(200, json={"text": " 打开备忘录 "}))
    monkeypatch.setenv(p.key_env, "k-test")
    cfg = Config(stt_language="zh")
    stt = make_stt(f"{vendor}:{p.stt}", cfg)
    assert stt.name == f"{vendor}:{p.stt}" and not stt.key_missing
    assert asyncio.run(stt.transcribe(b"\0\0" * 1600, 16000)) == "打开备忘录"
    assert str(seen[0].url) == f"{p.base_url}/audio/transcriptions"
    assert seen[0].headers["authorization"] == "Bearer k-test"
    fields = _form(seen[0])
    assert fields["model"].get_payload(decode=True) == p.stt.encode()
    assert fields["language"].get_payload(decode=True) == b"zh"
    assert fields["file"].get_filename() == "audio.wav"
    # The bare vendor is its speech model.
    assert make_stt(f"{vendor}:", cfg).name == f"{vendor}:{p.stt}"


def test_speech_to_text_without_a_key_or_past_the_cap_sends_nothing(mock, monkeypatch, no_keys):
    seen = mock(lambda r: httpx.Response(200, json={"text": "x"}))
    stt = make_stt("siliconflow:FunAudioLLM/SenseVoiceSmall", Config())
    assert stt.key_missing
    with pytest.raises(MissingSTTKey) as exc:
        asyncio.run(stt.transcribe(b"\0\0" * 1600, 16000))
    assert exc.value.vendor_label == "硅基流动"
    # Zhipu's speech model takes 30 s at a time.
    monkeypatch.setenv("ZHIPU_API_KEY", "k")
    zhipu = make_stt("zhipu:glm-asr-2512", Config())
    with pytest.raises(AudioTooLong) as too_long:
        asyncio.run(zhipu.transcribe(b"\0\0" * 16000 * 31, 16000))
    assert too_long.value.limit_s == 30.0 and too_long.value.vendor_label == "智谱"
    assert seen == []
    assert asyncio.run(zhipu.transcribe(b"\0\0" * 16000 * 29, 16000)) == "x"
    assert make_stt("siliconflow:FunAudioLLM/SenseVoiceSmall", Config()).max_seconds == 0.0


def test_a_domestic_planner_does_the_jobs_whose_key_is_missing(monkeypatch, no_keys):
    monkeypatch.setenv("ZHIPU_API_KEY", "k")
    cfg = Config()
    notes = serve_notes(cfg)
    assert cfg.decider == "structured:zhipu:glm-4.6v-flash"
    assert any("safety checker" in n and "structured:zhipu" in n for n in notes)
    # Never a paid speech model nobody picked: push to talk is off, with the free ways named.
    assert cfg.stt == "off"
    assert any("SILICONFLOW_API_KEY" in n and "Whisper" in n for n in notes)
    # A saved SiliconFlow key turns on its free speech model, whichever domestic planner runs.
    monkeypatch.setenv("SILICONFLOW_API_KEY", "k")
    monkeypatch.setenv("ARK_API_KEY", "k")
    for provider in (Config().provider, "ark:doubao-seed-2-1-lite-260915"):
        cfg = Config(provider=provider)
        assert any("(free)" in n for n in serve_notes(cfg))
        assert cfg.stt == "siliconflow:FunAudioLLM/SenseVoiceSmall"
        assert cfg.decider == cn_safety_check(provider.split(":")[0])
    # Zhipu's own speech model is used when the user names it.
    cfg = Config(stt="zhipu:glm-asr-2512")
    serve_notes(cfg)
    assert cfg.stt == "zhipu:glm-asr-2512"


def test_jobs_with_their_own_key_and_other_planners_are_left_alone(monkeypatch, no_keys):
    monkeypatch.setenv("ZHIPU_API_KEY", "k")
    monkeypatch.setenv("OPENAI_API_KEY", "k")
    cfg = Config()
    assert domestic_jobs(cfg) == [] and (cfg.decider, cfg.stt) == (Config().decider, Config().stt)
    # What the user named with a key that works stays.
    cfg = Config(decider="local", stt="whisper:small")
    assert domestic_jobs(cfg) == [] and (cfg.decider, cfg.stt) == ("local", "whisper:small")
    # Another company's planner never moves voice or the check to a domestic one.
    monkeypatch.delenv("OPENAI_API_KEY")
    monkeypatch.setenv("SILICONFLOW_API_KEY", "k")
    cfg = Config(provider="fake:demo")
    assert domestic_jobs(cfg) == [] and cfg.stt == Config().stt
    # Without the planner's own key nothing moves either.
    monkeypatch.delenv("ZHIPU_API_KEY")
    monkeypatch.delenv("SILICONFLOW_API_KEY")
    cfg = Config()
    assert domestic_jobs(cfg) == []
    serve_notes(cfg)
    assert cfg.decider == "local" and cfg.stt == "off"


def test_a_domestic_key_comes_first_for_a_new_user():
    def keys(*vendors):
        return lambda vendor: vendor in vendors

    def never():
        raise AssertionError("a slow check ran although a key decided it")

    assert first_model.pick(keys("openai", "zhipu"), never, never) == "zhipu:glm-4.6v-flash"
    assert first_model.pick(keys("ark", "openrouter"), never, never) == "ark:doubao-seed-2-1-lite-260915"
    assert first_model.pick(keys("openai"), never, never) == "openai:gpt-6-luna"
    assert [v for v, _ in first_model.STATIC_DEFAULTS][: len(CN_PRESETS)] == list(CN_PRESETS)


def test_the_app_lists_the_same_presets_first():
    launch = (ROOT / "app/Sources/FreefallCore/BrainLaunch.swift").read_text()
    rows = re.findall(
        r'Provider\(name: "([^"]+)", vendor: "([^"]+)", keyAccount: (?:"([^"]+)"|nil),\s*defaultModel: "([^"]+)", '
        r'keyHint: "([^"]+)"',
        launch,
    )
    assert [r[1] for r in rows][: len(CN_PRESETS)] == list(CN_PRESETS), "domestic providers come first"
    for name, vendor, account, model, hint in rows[: len(CN_PRESETS)]:
        p = CN_PRESETS[vendor]
        assert (name, account, model) == (p.name, p.key_env, p.planner)
        assert p.key_url.removeprefix("https://") in hint, "onboarding says where to get the key"
    choice = (ROOT / "app/Sources/FreefallCore/ModelChoice.swift").read_text()
    assert f'defaultProvider = "{CN_PRESETS["zhipu"].name}"' in choice
    listed = re.search(r"domesticVendors: Set<String> = \[(.*?)\]", choice).group(1)
    assert set(re.findall(r'"([^"]+)"', listed)) == set(CN_PRESETS)
    check = (ROOT / "app/Sources/FreefallCore/KeyCheck.swift").read_text()
    disclosure = (ROOT / "app/Sources/FreefallCore/Disclosure.swift").read_text()
    for vendor, p in CN_PRESETS.items():
        assert f'case "{p.name}":' in check and f'vendor: "{vendor}", base: "{p.base_url}"' in check
        assert f'"{vendor}"' in disclosure, "the company is named before anything is sent"
    assert f'speechKeyAccount = "{CN_PRESETS["siliconflow"].key_env}"' in launch


def test_the_doc_lists_every_preset_and_its_key_link():
    doc = (ROOT / "docs/cn-models.md").read_text(encoding="utf-8")
    for p in CN_PRESETS.values():
        assert p.planner in doc and p.key_url in doc and p.key_env in doc
        if p.stt:
            assert p.stt in doc


def test_the_app_recommends_whisper_for_chinese_voice():
    from freefall.audio.local_speech import MODELS

    swift = (ROOT / "app/Sources/FreefallCore/SpeechInstall.swift").read_text()
    langs = re.search(r"whisperLanguages: Set<String> = \[(.*?)\]", swift).group(1)
    assert "zh" in re.findall(r'"([^"]+)"', langs)
    whisper = re.search(r'whisperID = "([^"]+)"', swift).group(1)
    assert whisper in MODELS and not MODELS[whisper].languages, "detects the language, Chinese included"
    for view in ("OnboardingVoiceStep.swift", "SpeechModel.swift"):
        text = (ROOT / "app/Sources/FreefallApp" / view).read_text()
        assert "recommendedID(language: state.voiceLanguage)" in text
