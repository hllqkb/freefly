"""Free-quota keeper: when the planner's service runs out of quota, limits the
rate or refuses the key, the task goes on with the next configured service.

Three parts:

- `classify`: which failed model calls mean "this service cannot answer now"
  (rate limit, quota or balance used up, key refused). Anything else (a bad
  request, a missing model, a server error, a dropped connection, a reply the
  brain could not use) is not a reason to change the service.
- `FallbackProvider`: a Provider over an ordered list of planner specs. It
  moves to the next one only before any text of a reply arrived, stays there
  for the rest of the task, and leaves the failed one alone for a cooldown.
- `Status`: per spec, the last success, the last such error and the cooldown,
  in one owner-only JSON file in the data folder (~/.freefly/quota.json). No
  key, no prompt and no reply text is stored. No service has a balance API
  that works with the chat key (BALANCE_VENDORS), so no balance is shown.

Error codes and their sources: docs/quota.md.
"""

from __future__ import annotations

import inspect
import json
import os
import re
import tempfile
import time
from pathlib import Path
from typing import Any, AsyncIterator, Callable, Sequence

from .config import CN_PRESETS, Config, ConfigError, split_spec
from .providers.base import Frame, Message, ProviderError, StreamTiming, ToolSpec, _chain, _status

FILE_NAME = "quota.json"

RATE = "rate"  # too many requests for now: comes back by itself
QUOTA = "quota"  # free quota or balance used up
AUTH = "auth"  # the key was refused
COOLING = "cooldown"  # not an error: skipped because an earlier error is still cooling down
KINDS = (RATE, QUOTA, AUTH)

# How long a service is left alone after a quota or key error. A rate limit
# uses Config.fallback_cooldown_s, or the service's own Retry-After.
QUOTA_COOLDOWN_S = 1800.0
AUTH_COOLDOWN_S = 600.0
MAX_RETRY_AFTER_S = 3600.0

# Domestic services a brain adds by itself when their key is set and the user
# named no list, in this order (docs/quota.md): Zhipu's model is free; Ark
# and Bailian give new accounts a free quota per model. SiliconFlow is left
# out: its vision models are billed per token, so it is used only when named.
AUTO_FALLBACK = ("zhipu", "ark", "bailian")

# Codes a service writes in the error body. providers/_http.py puts the code
# after the message ("HTTP 429 from host: message (1302)"), so they are read
# from the error text. Every entry is from the service's official error page,
# read on 2026-12-17: docs/quota.md has the pages and the wording.
_ZHIPU_QUOTA = "1113|1308|1309|1310|1314|1316|1317|1318|1319|1320|1321"
_ZHIPU_AUTH = "1000|1001|1003|1005|1220|1311|1315"
_ZHIPU_RATE = "1302|1305|1313"
_QUOTA_RE = re.compile(
    rf"\((?:{_ZHIPU_QUOTA})\)"  # Zhipu: arrears, usage cap reached, plan expired
    # Bailian: arrears; free quota used up (with "use free tier only" on, or
    # for a model with no paid tier).
    r"|\b[Aa]rrearage\b|\bAllocationQuota\.FreeTierOnly\b"
    r"|free tier of the model has been exhausted|Free allocated quota exceeded"
    # Ark: overdue account or bill; free trial quota used up; usage limit of
    # Safe Experience Mode reached.
    r"|\bAccountOverdueError\b|\bOperationDenied\.ServiceOverdue\b|\bQuotaExceeded\b|\bSetLimitExceeded\b"
)
_AUTH_RE = re.compile(
    rf"\((?:{_ZHIPU_AUTH})\)"
    r"|\bInvalidApiKey\b|\binvalid_api_key\b|\bAuthenticationError\b"
)
_RATE_RE = re.compile(
    rf"\((?:{_ZHIPU_RATE})\)"
    r"|\bThrottling\b|\blimit_requests\b|\blimit_burst_rate\b|\binsufficient_quota\b"
    r"|RateLimitExceeded\b|\bServerOverloaded\b|\bRequestBurstTooFast\b"
)
# HTTP statuses that can carry one of the three meanings. 400 only with a
# quota code (Bailian documents Arrearage under 400 and under 403).
_STATUSES = (400, 401, 403, 429)


def classify(exc: BaseException) -> str | None:
    """RATE, QUOTA or AUTH when the failed call says this service cannot
    answer now; None for every other failure (a bad request, a missing model,
    a server error, a dropped connection, an empty or unusable reply).

    A code in the body wins over the HTTP status: Zhipu answers "account in
    arrears" (1113) with 429, Bailian answers "free quota used up" with 403.
    Without a known code, 401 and 403 mean the key was refused and 429 means
    a rate limit."""
    for e in _chain(exc):
        if not isinstance(e, ProviderError):
            continue
        status = _status(e)
        text = str(e)
        if status is None:
            if text.startswith("no ") and "API key" in text:
                return AUTH  # the adapter had no key to send
            if not text.partition(":")[0].endswith(" error"):
                continue  # not an answer from the service (an empty reply, a protocol error)
        elif status not in _STATUSES:
            continue
        if _QUOTA_RE.search(text):
            return QUOTA
        if status in (401, 403) or _AUTH_RE.search(text):
            return AUTH
        if status == 429 or (status is None and _RATE_RE.search(text)):
            return RATE
    return None


def cooldown_s(kind: str, exc: BaseException | None, cfg: Config) -> float:
    """Seconds a spec is skipped after an error of `kind`."""
    if kind == QUOTA:
        return QUOTA_COOLDOWN_S
    if kind == AUTH:
        return AUTH_COOLDOWN_S
    wait = None
    for e in _chain(exc) if exc is not None else ():
        wait = getattr(e, "retry_after", None)
        if wait is not None:
            break
    base = max(0.0, float(getattr(cfg, "fallback_cooldown_s", 60.0)))
    return min(MAX_RETRY_AFTER_S, max(base, wait)) if wait is not None else base


def vendor_name(spec: str) -> str:
    """The service's name as the app shows it ("智谱"), else its vendor."""
    vendor, _ = split_spec(spec)
    preset = CN_PRESETS.get(vendor)
    return preset.name if preset else vendor


REASON_TEXT = {
    RATE: "is limiting requests",
    QUOTA: "has no quota or balance left",
    AUTH: "refused the key or the access",
    COOLING: "is still cooling down after an earlier error",
}


def notice(old: str, new: str, kind: str) -> str:
    """One line for logs and for clients that do not write their own."""
    return f"{old} {REASON_TEXT.get(kind, 'cannot answer now')}; using {new} for the rest of this task"


# ------------------------------------------------------------------ chain
def _needs_key(spec: str) -> str | None:
    from .cli import _key_vendor  # the one table of which vendor's key a spec needs

    return _key_vendor(spec)


def auto_fallback(cfg: Config) -> list[str]:
    """The backups a brain adds when the user named none: the domestic free
    services whose key is set (AUTO_FALLBACK). None when the planner runs on
    this computer or needs no key (the screen then never goes to a service
    the user did not pick)."""
    from .safety.egress import is_local

    vendor, _ = split_spec(cfg.provider)
    try:
        local = is_local("provider", cfg.provider, cfg)
    except Exception:
        local = False
    if local or _needs_key(cfg.provider) is None:
        return []
    return [f"{v}:{CN_PRESETS[v].planner}" for v in AUTO_FALLBACK if v != vendor and cfg.api_key(v)]


def chain(cfg: Config) -> list[str]:
    """The planner specs in the order they are tried: `provider`, then
    `fallback` as the user wrote it, or `auto_fallback` when they wrote none.
    `fallback = []` turns it off. A backup without its key is left out."""
    out = [cfg.provider]
    try:
        named = "fallback" in getattr(cfg, "named", ())
        backups = list(getattr(cfg, "fallback", ())) if named else auto_fallback(cfg)
        for spec in backups:
            spec = spec.strip()
            if not spec or spec in out:
                continue
            key_vendor = _needs_key(spec)
            if key_vendor is not None and cfg.api_key(key_vendor) is None:
                continue
            out.append(spec)
    except Exception:
        return out[:1]  # a config this cannot read has no backups
    return out


# ----------------------------------------------------------------- status
class Status:
    """data_dir/quota.json: {"version": 1, "specs": {spec: {last_ok,
    last_error, error_kind, error_text, cooldown_until}}}, times in epoch
    seconds. Never raises: a missing or broken file is an empty status, and a
    failed write is dropped (the task matters more than this record)."""

    def __init__(self, path: str | Path | None, clock: Callable[[], float] = time.time):
        self.path = Path(path) if path else None
        self.clock = clock
        self._memory: dict[str, dict[str, Any]] = {}

    @classmethod
    def in_data_dir(cls, data_dir: str | Path | None, clock: Callable[[], float] = time.time) -> Status:
        return cls(Path(data_dir).expanduser() / FILE_NAME if data_dir else None, clock)

    def all(self) -> dict[str, dict[str, Any]]:
        if self.path is None:
            return {k: dict(v) for k, v in self._memory.items()}
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
            specs = data.get("specs") if isinstance(data, dict) else None
            if not isinstance(specs, dict):
                return {}
            return {str(k): dict(v) for k, v in specs.items() if isinstance(v, dict)}
        except (OSError, ValueError):
            return {}

    def get(self, spec: str) -> dict[str, Any]:
        return self.all().get(spec, {})

    def _update(self, spec: str, **changes: Any) -> None:
        specs = self.all()
        entry = specs.setdefault(spec, {})
        for key, value in changes.items():
            if value is None:
                entry.pop(key, None)
            else:
                entry[key] = value
        if self.path is None:
            self._memory = specs
            return
        try:
            self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            fd, tmp = tempfile.mkstemp(dir=self.path.parent, prefix=self.path.name + ".", suffix=".tmp")
            try:
                with os.fdopen(fd, "w", encoding="utf-8") as fh:  # mkstemp makes it 0600
                    json.dump({"version": 1, "specs": specs}, fh, ensure_ascii=False, indent=2)
                os.replace(tmp, self.path)
            except BaseException:
                Path(tmp).unlink(missing_ok=True)
                raise
        except OSError:
            pass

    def ok(self, spec: str) -> None:
        """A reply arrived: the spec works, so any cooldown ends."""
        self._update(spec, last_ok=self.clock(), cooldown_until=None)

    def failed(self, spec: str, kind: str, text: str, cooldown: float) -> None:
        from .redact import redact

        now = self.clock()
        self._update(
            spec,
            last_error=now,
            error_kind=kind,
            error_text=redact(text)[:200],
            cooldown_until=now + max(0.0, cooldown),
        )

    def cooling_until(self, spec: str) -> float | None:
        """When the cooldown of `spec` ends, None when it is not cooling down."""
        until = self.get(spec).get("cooldown_until")
        if isinstance(until, (int, float)) and not isinstance(until, bool) and until > self.clock():
            return float(until)
        return None

    def row(self, spec: str) -> dict[str, Any]:
        """What a client shows for `spec`. state: "ok" (the last call
        worked), "cooling" (skipped until cooldown_until), "error" (the last
        call failed and its cooldown is over), "unused" (never called)."""
        entry = self.get(spec)
        until = self.cooling_until(spec)
        last_ok, last_error = entry.get("last_ok"), entry.get("last_error")
        if until is not None:
            state = "cooling"
        elif last_error is not None and (last_ok is None or last_error > last_ok):
            state = "error"
        elif last_ok is not None:
            state = "ok"
        else:
            state = "unused"
        return {
            "spec": spec,
            "state": state,
            "last_ok": last_ok,
            "last_error": last_error,
            "error_kind": entry.get("error_kind") if state in ("cooling", "error") else None,
            "error_text": entry.get("error_text") if state in ("cooling", "error") else None,
            "cooldown_until": until,
        }


# --------------------------------------------------------------- provider
class FallbackProvider:
    """A Provider over `specs` (chain(cfg)): replies come from the active one.

    A call that fails with a rate, quota or key error (classify) before any
    text arrived is sent to the next spec in the same `stream` call, so the
    brain loop sees one reply. The spec that answers stays active for the
    rest of this task; the failed one is skipped until its cooldown ends
    (also by the next tasks: the cooldown is in `status`). Once text arrived
    the reply may already have run a line, so the error goes to the loop as
    it does without a fallback.

    `on_switch(old_spec, new_spec, kind)` is called (and awaited when it is a
    coroutine) each time the active spec changes; `kind` is RATE, QUOTA, AUTH
    or COOLING (the first spec was skipped at the start of the task).
    """

    supports_audio_in = False

    def __init__(
        self,
        specs: Sequence[str],
        cfg: Config,
        *,
        status: Status | None = None,
        on_switch: Callable[[str, str, str], Any] | None = None,
        build: Callable[[str, Config], Any] | None = None,
    ):
        if not specs:
            raise ConfigError("no planner model configured")
        if build is None:
            from .providers import get_provider as build
        self.specs = list(specs)
        self.cfg = cfg
        self.status = status or Status(None)
        self.on_switch = on_switch
        self._build = build
        self._providers: dict[int, Any] = {}
        # The first spec is built now: a spec that cannot be built at all is
        # an error of the configuration, reported as it is without a fallback.
        self._providers[0] = build(self.specs[0], cfg)
        self.active = self._start()
        self._announced = self.active == 0
        self.switches: list[tuple[str, str, str]] = []

    # The loop and the session read these from the provider that answers.
    @property
    def provider(self) -> Any:
        return self._provider(self.active) or self._providers[0]

    @property
    def name(self) -> str:
        return getattr(self.provider, "name", self.specs[self.active])

    @property
    def timing(self) -> StreamTiming | None:
        return getattr(self.provider, "timing", None)

    @property
    def supports_images(self) -> bool:
        return bool(getattr(self.provider, "supports_images", True))

    def __getattr__(self, item: str) -> Any:
        # Only for names not set here (coordinate_space, model, vendor, warm...).
        if item.startswith("_") or item in ("specs", "cfg", "status", "on_switch", "active", "switches"):
            raise AttributeError(item)
        return getattr(self.provider, item)

    def _provider(self, i: int) -> Any | None:
        if i not in self._providers:
            try:
                self._providers[i] = self._build(self.specs[i], self.cfg)
            except Exception:
                self._providers[i] = None  # a backup that cannot be built is passed over
        return self._providers[i]

    def _start(self) -> int:
        """The first spec that is not cooling down; when all are, the one
        whose cooldown ends first."""
        until = [self.status.cooling_until(s) for s in self.specs]
        for i, u in enumerate(until):
            if u is None and self._provider(i) is not None:
                return i
        usable = [i for i in range(len(self.specs)) if self._provider(i) is not None]
        return min(usable, key=lambda i: until[i] or 0.0)

    def _order(self) -> list[int]:
        """The active spec, then the ones after it, then the ones before it;
        without those cooling down. Never empty: the active one is tried when
        every spec is cooling down."""
        n = len(self.specs)
        ring = [(self.active + k) % n for k in range(n)]
        free = [i for i in ring if self.status.cooling_until(self.specs[i]) is None and self._provider(i) is not None]
        return free or [self.active]

    async def _switched(self, old: int, new: int, kind: str) -> None:
        self.active = new
        self.switches.append((self.specs[old], self.specs[new], kind))
        if self.on_switch is not None:
            result = self.on_switch(self.specs[old], self.specs[new], kind)
            if inspect.isawaitable(result):
                await result

    async def stream(
        self,
        messages: list[Message],
        *,
        images: Sequence[Frame] = (),
        tools: Sequence[ToolSpec] = (),
        max_tokens: int = 800,
    ) -> AsyncIterator[str]:
        if not self._announced:
            # The task starts on a backup: the first spec is still cooling down.
            self._announced = True
            self.switches.append((self.specs[0], self.specs[self.active], COOLING))
            if self.on_switch is not None:
                result = self.on_switch(self.specs[0], self.specs[self.active], COOLING)
                if inspect.isawaitable(result):
                    await result
        failed: tuple[int, str] | None = None
        last: BaseException | None = None
        for i in self._order():
            provider = self._provider(i)
            if failed is not None:
                await self._switched(failed[0], i, failed[1])
            spec = self.specs[i]
            started = False
            try:
                async for chunk in provider.stream(messages, images=images, tools=tools, max_tokens=max_tokens):
                    started = True
                    yield chunk
            except Exception as exc:
                kind = classify(exc)
                if kind is None or started:
                    raise
                self.status.failed(spec, kind, str(exc), cooldown_s(kind, exc, self.cfg))
                failed, last = (i, kind), exc
                continue
            if started:
                self.status.ok(spec)
            return
        assert last is not None
        raise last


def planner(cfg: Config, *, build: Callable[[str, Config], Any] | None = None) -> Any:
    """The planner for a task: the configured provider, wrapped in a
    FallbackProvider when chain(cfg) has backups."""
    if build is None:
        from .providers import get_provider as build
    specs = chain(cfg)
    if len(specs) < 2:
        return build(cfg.provider, cfg)
    return FallbackProvider(specs, cfg, status=Status.in_data_dir(getattr(cfg, "data_dir", "")), build=build)


def paired_safety_check(decider_spec: str, old: str, new: str, cfg: Config) -> str | None:
    """The safety check that follows the planner from `old` to `new`, or None
    when it stays as it is. Only the pairing the brain made itself moves
    (cli.domestic_jobs: a domestic planner's own vision model checks its
    lines): a decider the user named, or one on another service, stays."""
    from .config import cn_safety_check

    old_vendor, new_vendor = split_spec(old)[0], split_spec(new)[0]
    # Paired with any domestic planner of this chain, not only `old`: the
    # session's decider is the first planner's, whichever spec is active.
    paired = {cn_safety_check(v) for v in CN_PRESETS}
    if old_vendor not in CN_PRESETS or new_vendor not in CN_PRESETS or decider_spec not in paired:
        return None
    if "decider" in cfg.named or not cfg.api_key(new_vendor):
        return None
    target = cn_safety_check(new_vendor)
    return None if target == decider_spec else target


# ---------------------------------------------------------------- balance
# Services with an official API that answers the remaining balance or free
# quota to the same key as the chat API. On 2026-12-17 there is none
# (docs/quota.md): Zhipu, Bailian and Ark have no such API (Bailian and Ark
# only a cloud-account billing API signed with an AccessKey), and
# SiliconFlow retired GET /user/info on 2026-08-14. So every row says
# balance: null, and a client shows the status only. Never a guessed number.
BALANCE_VENDORS: tuple[str, ...] = ()


def report(cfg: Config, specs: Sequence[str] | None = None) -> list[dict[str, Any]]:
    """One row per spec (the chain when `specs` is None) for `freefall quota`
    and the app: the service's name, whether its key is set, whether the
    brain would use it (`in_chain`), and the status row."""
    status = Status.in_data_dir(cfg.data_dir)
    active = chain(cfg)
    rows = []
    for spec in specs if specs is not None else active:
        vendor, _ = split_spec(spec)
        key_vendor = _needs_key(spec)
        has_key = key_vendor is None or cfg.api_key(key_vendor) is not None
        row = status.row(spec)
        row.update(vendor=vendor, name=vendor_name(spec), key=has_key, in_chain=spec in active)
        row["balance"] = None  # BALANCE_VENDORS: no service has an API for it
        rows.append(row)
    return rows
