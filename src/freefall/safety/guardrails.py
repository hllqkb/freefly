"""Guardrails on top of the safety gate: blocked apps and draft-only apps.

Blocked apps (禁碰应用): payment and banking apps, password managers. The
agent never acts in them, never opens them, and the clients keep their
windows out of the frames the model sees. The gate answers `deny` for any
acting line while one of them takes input.

Draft-only apps (只起草不发送): chat and posting apps. The agent may type the
text but never sends it: Return where it sends, a send shortcut, or a press
on a control named Send / 发送 / 发布 is denied, and the run ends with
"已写好，等你按发送". An action the gate would only ask about stays a
question there even with confirmations turned off.

Both lists have defaults the user can turn off entry by entry, plus entries
of their own, in one owner-only JSON file in the data folder
(guardrails.json; `freefly guard`). The brain reads it when a session or a
run starts. The Mac app reads the same lists through `guard --json`, masks
blocked windows before a frame leaves the client and refuses input to them.

The design of the blocked list (bundle ids matched case-insensitively, a
helper of a listed app counts, a default list of password managers) follows
public issue #150 and pull request #266 by giampaolocasolla on
walidboulanouar/freefall.
"""

from __future__ import annotations

import json
import os
import re
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import TYPE_CHECKING, Iterable, Sequence

from ..commands import Command, command_element, element_names

if TYPE_CHECKING:  # pragma: no cover
    from .gate import SafetyGate, Verdict

FILE_NAME = "guardrails.json"
MAX_USER_RULES = 50
MAX_FIELD = 256

# Verdict.guard values.
BLOCKED = "blocked"
DRAFT = "draft"
DRAFT_ASK = "draft_ask"

# Reasons start with these, so a stop reason can be told apart in logs.
BLOCKED_REASON = "blocked app"
DRAFT_REASON = "draft only"

# Browsers (bundle ids, lowercase): a rule's `titles` are looked for in the
# title of their front window, since the site is the app there.
BROWSERS = frozenset(
    {
        "com.apple.safari",
        "com.apple.safaritechnologypreview",
        "com.google.chrome",
        "com.google.chrome.beta",
        "com.google.chrome.canary",
        "org.chromium.chromium",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "company.thebrowser.browser",  # Arc
        "company.thebrowser.dia",
        "com.brave.browser",
        "com.operasoftware.opera",
        "com.vivaldi.vivaldi",
        "com.qihoo.360chrome",
        "com.tencent.qqbrowser",
        "com.kagi.kagimacos",  # Orion
    }
)
# WeChat hosts its own payment windows; Feishu opens documents next to chats.
TITLE_HOSTS = BROWSERS | {
    "com.tencent.xinwechat",
    "com.electron.lark",
    "com.bytedance.macos.feishu",
    "com.bytedance.lark",
}

# How a page title joins its parts: "general - Acme - Slack", "Discord | #general".
_TITLE_SEP = re.compile(r"\s+[-|–—·]\s+|\s*\|\s*")
# An unread count or mark a web chat puts first: "(3) Slack", "* Slack", "• Discord".
_TITLE_MARK = re.compile(r"^(?:\(\d+\+?\)|[*•!●])\s*")


def title_parts(title: str) -> list[str]:
    """A window title cut at its separators, each part without an unread
    mark, compared case-insensitively."""
    return [_TITLE_MARK.sub("", part.strip()).casefold() for part in _TITLE_SEP.split(title) if part.strip()]


# A control that sends, posts or submits, by its accessible name.
SEND_NAME = re.compile(
    r"(发送|发布|发表|发帖|发出|提交|回复|评论|群发|转发|send|post|publish|submit|reply|tweet|comment)",
    re.I,
)
# ... unless the name says it does not send yet.
NOT_SEND_NAME = re.compile(r"(草稿|定时|取消|设置|draft|cancel|settings|later|schedule)", re.I)


def _key(text: str | None) -> str:
    """How app names and bundle ids are compared: case and outer spaces do
    not matter, nor a trailing .app."""
    return (text or "").strip().casefold().removesuffix(".app").strip()


@dataclass(frozen=True)
class AppRef:
    """What is known about an app that takes input: any of its bundle id,
    the name macOS shows, and its front window's title."""

    bundle: str | None = None
    name: str | None = None
    title: str | None = None

    def known(self) -> bool:
        return bool(_key(self.bundle) or _key(self.name) or (self.title or "").strip())


@dataclass(frozen=True)
class Rule:
    id: str
    name: str  # shown to the user
    bundles: tuple[str, ...] = ()  # exact bundle ids; a helper (`id.x`, `id-x`) counts
    names: tuple[str, ...] = ()  # exact app names
    name_parts: tuple[str, ...] = ()  # the app name contains one of these
    titles: tuple[str, ...] = ()  # a browser's (or WeChat's) window title contains one
    # A browser window whose title has one of these as a whole part: "Slack"
    # matches "general - Acme - Slack", never "How to use Slack - Blog" or
    # "周报 - 飞书云文档". For chat and posting pages, where a word in a
    # title is not enough (documents on the same site need Return).
    pages: tuple[str, ...] = ()
    # The app's own window is not a chat when its title contains one of
    # these (a document opened inside the chat app).
    not_titles: tuple[str, ...] = ()
    return_sends: bool = True  # draft only: Return in a text input sends
    default: bool = False

    def matches(self, ref: AppRef) -> bool:
        bundle, name, title = _key(ref.bundle), _key(ref.name), (ref.title or "").casefold()
        own = False
        if bundle:
            for listed in self.bundles:
                b = _key(listed)
                if bundle == b or bundle.startswith(b + ".") or bundle.startswith(b + "-"):
                    own = True
        if name and not own:
            own = any(name == _key(n) for n in self.names) or any(_key(p) in name for p in self.name_parts)
        if own:
            return not (title and any(t.casefold() in title for t in self.not_titles))
        if not title or (bundle and bundle not in TITLE_HOSTS):
            return False
        if any(t.casefold() in title for t in self.titles):
            return True
        if self.pages and (not bundle or bundle in BROWSERS):
            parts = title_parts(ref.title or "")
            return any(p.casefold() in parts for p in self.pages)
        return False

    def as_dict(self, on: bool = True) -> dict:
        return {
            "id": self.id,
            "name": self.name,
            "bundles": list(self.bundles),
            "names": list(self.names),
            "name_parts": list(self.name_parts),
            "titles": list(self.titles),
            "pages": list(self.pages),
            "not_titles": list(self.not_titles),
            "return_sends": self.return_sends,
            "default": self.default,
            "on": on,
        }


def _d(id: str, name: str, **kw) -> Rule:
    return Rule(id=id, name=name, default=True, **kw)


# Payment, banking and password apps. Bundle ids where the app has a Mac
# build; banks ship iPhone apps under many ids, so they go by name.
DEFAULT_BLOCKED: tuple[Rule, ...] = (
    _d("alipay", "支付宝", names=("支付宝", "Alipay"), name_parts=("支付宝", "alipay"), titles=("支付宝", "收银台")),
    _d("wechat-pay", "微信支付", titles=("微信支付", "WeChat Pay")),
    _d(
        "banks",
        "银行和网银",
        name_parts=("银行", "网银", "bank", "云闪付", "paypal", "证券"),
        titles=("网上银行", "个人网银", "企业网银", "云闪付", "PayPal"),
    ),
    _d(
        "1password",
        "1Password",
        bundles=("com.1password.1password", "com.agilebits.onepassword7"),
        names=("1Password",),
    ),
    _d("bitwarden", "Bitwarden", bundles=("com.bitwarden.desktop",), names=("Bitwarden",)),
    _d("keepassxc", "KeePassXC", bundles=("org.keepassxc.keepassxc",), names=("KeePassXC",)),
    _d("passwords", "密码（系统）", bundles=("com.apple.Passwords",), names=("Passwords", "密码")),
    _d("keychain", "钥匙串访问", bundles=("com.apple.keychainaccess",), names=("Keychain Access", "钥匙串访问")),
    _d("wallet", "钱包", bundles=("com.apple.Passbook",), names=("Wallet", "钱包")),
)

# Chat and posting apps. Return sends in a chat composer; in Mail and the
# posting sites it starts a new line and a button sends.
DEFAULT_DRAFT: tuple[Rule, ...] = (
    _d(
        "wechat",
        "微信",
        bundles=("com.tencent.xinWeChat",),
        names=("微信", "WeChat"),
        pages=("微信网页版", "网页版微信"),
    ),
    _d("qq", "QQ", bundles=("com.tencent.qq",), names=("QQ",)),
    _d("wecom", "企业微信", bundles=("com.tencent.WeWorkMac",), names=("企业微信", "WeCom"), pages=("企业微信",)),
    _d("dingtalk", "钉钉", bundles=("com.alibaba.DingTalkMac",), names=("钉钉", "DingTalk"), pages=("钉钉",)),
    _d(
        "feishu",
        "飞书",
        bundles=("com.electron.lark", "com.bytedance.macos.feishu", "com.bytedance.lark"),
        names=("飞书", "Feishu", "Lark"),
        # The web messenger, by its own title; a document page is titled
        # "<name> - 飞书云文档" and is no part of this.
        pages=("飞书", "Feishu", "Lark", "飞书网页版"),
        # A document window of the desktop app, when its title says so.
        not_titles=("云文档", "飞书文档", "多维表格", "知识库", "Feishu Docs", "Lark Docs"),
    ),
    _d(
        "xiaohongshu",
        "小红书",
        bundles=("com.xingin.discover",),
        names=("小红书",),
        # The site and its publishing page (创作服务平台).
        pages=("小红书", "小红书创作服务平台", "发布笔记"),
        return_sends=False,
    ),
    _d(
        "telegram",
        "Telegram",
        bundles=("ru.keepcoder.Telegram", "org.telegram.desktop", "com.tdesktop.Telegram"),
        names=("Telegram",),
        pages=("Telegram", "Telegram Web"),
    ),
    _d("slack", "Slack", bundles=("com.tinyspeck.slackmacgap",), names=("Slack",), pages=("Slack",)),
    _d("discord", "Discord", bundles=("com.hnc.Discord",), names=("Discord",), pages=("Discord",)),
    _d("mail", "邮件", bundles=("com.apple.mail",), names=("Mail", "邮件"), return_sends=False),
)


class GuardrailsError(ValueError):
    """An entry the store refuses, or a file it will not overwrite."""


def _clean(value: object, what: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise GuardrailsError(f"{what} is empty")
    value = value.strip()
    if len(value) > MAX_FIELD or not value.isprintable():
        raise GuardrailsError(f"{what} must be printable and at most {MAX_FIELD} characters")
    return value


def user_rule(app: str, name: str | None = None, return_sends: bool = True) -> Rule:
    """A rule the user adds for one app: `app` is a bundle id (it has a dot
    and no space) or the app's name."""
    app = _clean(app, "app")
    shown = _clean(name, "name") if name else app
    if "." in app and " " not in app and not app.casefold().endswith(".app"):
        return Rule(id=_key(app), name=shown, bundles=(app,), names=(shown,) if name else (), return_sends=return_sends)
    return Rule(id="name:" + _key(app), name=shown, names=(app,), return_sends=return_sends)


def _rule_from(d: object) -> Rule | None:
    if not isinstance(d, dict):
        return None
    try:
        rid, name = _clean(d.get("id"), "id"), _clean(d.get("name"), "name")

        def strings(k: str) -> tuple[str, ...]:
            v = d.get(k) or []
            if not isinstance(v, list):
                raise GuardrailsError(k)
            return tuple(_clean(s, k) for s in v[:20])

        return Rule(
            id=rid,
            name=name,
            bundles=strings("bundles"),
            names=strings("names"),
            name_parts=strings("name_parts"),
            titles=strings("titles"),
            pages=strings("pages"),
            not_titles=strings("not_titles"),
            return_sends=d.get("return_sends") is not False,
        )
    except GuardrailsError:
        return None


@dataclass
class Guardrails:
    """The lists in force: defaults the user left on, plus their own."""

    blocked: tuple[Rule, ...] = DEFAULT_BLOCKED
    draft: tuple[Rule, ...] = DEFAULT_DRAFT
    blocked_off: frozenset[str] = frozenset()
    draft_off: frozenset[str] = frozenset()
    problem: str = ""  # the file could not be read: defaults apply
    _extra: dict = field(default_factory=dict, repr=False)

    @classmethod
    def none(cls) -> "Guardrails":
        return cls(blocked=(), draft=())

    def blocked_rule(self, refs: Iterable[AppRef]) -> Rule | None:
        refs = list(refs)
        for rule in self.blocked:
            if rule.id not in self.blocked_off and any(rule.matches(r) for r in refs):
                return rule
        return None

    def draft_rule(self, refs: Iterable[AppRef]) -> Rule | None:
        refs = list(refs)
        for rule in self.draft:
            if rule.id not in self.draft_off and any(rule.matches(r) for r in refs):
                return rule
        return None

    def blocked_name(self, name: str) -> Rule | None:
        """`open "支付宝"`: the app or bundle id asked for is blocked."""
        return self.blocked_rule([AppRef(name=name), AppRef(bundle=name)])

    def prompt_hint(self) -> str:
        """One line for the planner, so it stops by itself before a refusal."""
        names = [r.name for r in self.draft if r.id not in self.draft_off]
        if not names:
            return ""
        return (
            "Draft-only apps (" + ", ".join(names[:20]) + "): there you may type the text, but never press Return or "
            "Enter to send, never use a send shortcut and never click Send, Post, Publish or Submit. Type the text "
            'as one line, then finish with done "已写好，等你按发送". The user sends it.'
        )

    def as_dict(self) -> dict:
        """For `guard --json` and the Mac app: every entry with whether it
        is on, and the flat lists the client enforces (`client`)."""
        on_blocked = [r for r in self.blocked if r.id not in self.blocked_off]
        on_draft = [r for r in self.draft if r.id not in self.draft_off]

        def flat(rules: Sequence[Rule], attr: str) -> list[str]:
            return sorted({v.casefold() for r in rules for v in getattr(r, attr)})

        return {
            "blocked": [r.as_dict(r.id not in self.blocked_off) for r in self.blocked],
            "draft": [r.as_dict(r.id not in self.draft_off) for r in self.draft],
            "client": {
                "blocked_bundles": flat(on_blocked, "bundles"),
                "blocked_names": flat(on_blocked, "names"),
                "blocked_name_parts": flat(on_blocked, "name_parts"),
                "blocked_titles": flat(on_blocked, "titles"),
                "title_hosts": sorted(TITLE_HOSTS),
                "draft_bundles": flat(on_draft, "bundles"),
                "draft_names": flat(on_draft, "names"),
                "draft_titles": flat(on_draft, "titles"),
                "draft_pages": flat(on_draft, "pages"),
                "send_name": SEND_NAME.pattern,
                "not_send_name": NOT_SEND_NAME.pattern,
            },
        }


class GuardrailsStore:
    """guardrails.json in the data folder: which defaults are off, and the
    user's own entries. A missing file means the defaults; an unreadable one
    too (never fewer protections than the defaults because a file broke)."""

    def __init__(self, path: str | Path):
        self.path = Path(path).expanduser()

    @classmethod
    def in_data_dir(cls, data_dir: str | Path) -> "GuardrailsStore":
        return cls(Path(data_dir).expanduser() / FILE_NAME)

    def _read(self) -> tuple[dict, str]:
        try:
            raw = self.path.read_text(encoding="utf-8")
        except FileNotFoundError:
            return {}, ""
        except OSError as exc:
            return {}, f"cannot read {self.path.name}: {exc.strerror or type(exc).__name__}"
        try:
            data = json.loads(raw)
        except ValueError:
            return {}, f"{self.path.name} is not valid JSON; the default lists apply"
        if not isinstance(data, dict):
            return {}, f"{self.path.name} is not a JSON object; the default lists apply"
        return data, ""

    def load(self) -> Guardrails:
        data, problem = self._read()

        def ids(k: str) -> frozenset[str]:
            v = data.get(k)
            return frozenset(s for s in v if isinstance(s, str)) if isinstance(v, list) else frozenset()

        def added(k: str) -> tuple[Rule, ...]:
            v = data.get(k)
            rules = [r for r in map(_rule_from, v if isinstance(v, list) else []) if r is not None]
            return tuple(rules[:MAX_USER_RULES])

        return Guardrails(
            blocked=DEFAULT_BLOCKED + added("blocked_add"),
            draft=DEFAULT_DRAFT + added("draft_add"),
            blocked_off=ids("blocked_off"),
            draft_off=ids("draft_off"),
            problem=problem,
        )

    def _write(self, data: dict) -> None:
        folder = self.path.parent
        folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(prefix=".guardrails-", dir=folder)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(data, f, ensure_ascii=False, indent=2)
            os.chmod(tmp, 0o600)
            os.replace(tmp, self.path)
        except BaseException:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise

    def _edit(self) -> dict:
        data, problem = self._read()
        if problem:
            raise GuardrailsError(problem + " (fix or delete the file first)")
        return data

    def set(self, kind: str, rule_id: str, on: bool) -> None:
        """Turn one entry of `kind` ("blocked" or "draft") on or off. A
        default is switched; an entry of the user's own is removed when off."""
        if kind not in ("blocked", "draft"):
            raise GuardrailsError("kind is blocked or draft")
        data = self._edit()
        current = self.load()
        rules = current.blocked if kind == "blocked" else current.draft
        rule = next((r for r in rules if r.id == rule_id), None)
        if rule is None:
            raise GuardrailsError(f"no {kind} entry {rule_id!r}")
        if rule.default:
            off = {s for s in data.get(f"{kind}_off") or [] if isinstance(s, str)}
            off.discard(rule_id) if on else off.add(rule_id)
            data[f"{kind}_off"] = sorted(off)
        elif not on:
            data[f"{kind}_add"] = [
                d for d in data.get(f"{kind}_add") or [] if not (isinstance(d, dict) and d.get("id") == rule_id)
            ]
        self._write(data)

    def add(self, kind: str, app: str, name: str | None = None, return_sends: bool = True) -> Rule:
        if kind not in ("blocked", "draft"):
            raise GuardrailsError("kind is blocked or draft")
        rule = user_rule(app, name, return_sends)
        data = self._edit()
        key = f"{kind}_add"
        rows = [d for d in data.get(key) or [] if isinstance(d, dict) and d.get("id") != rule.id]
        if len(rows) >= MAX_USER_RULES:
            raise GuardrailsError(f"at most {MAX_USER_RULES} entries of your own")
        row = rule.as_dict()
        row.pop("on"), row.pop("default")
        data[key] = rows + [row]
        self._write(data)
        return rule


def load(data_dir: str | Path | None) -> Guardrails:
    """The lists for a brain with this data folder; the defaults without one."""
    if not data_dir:
        return Guardrails()
    return GuardrailsStore.in_data_dir(data_dir).load()


# ------------------------------------------------------------------ the gate


# What a client answers when it refuses a line at the app itself.
CLIENT_BLOCKED = "blocked_app"
CLIENT_DRAFT = "draft_only"


def client_refusal(error: str | None) -> str:
    """BLOCKED or DRAFT for a client error `blocked_app: 支付宝` or
    `draft_only: 微信`, else ""."""
    code = (error or "").partition(":")[0].strip()
    return {CLIENT_BLOCKED: BLOCKED, CLIENT_DRAFT: DRAFT}.get(code, "")


def blocked_message(name: str) -> str:
    app = f"「{name}」" if name else "这个应用"
    return f"{app}是禁碰应用：Freefly 不会操作它，也不会把它的画面发给模型。可在 设置 > 安全与隐私 里修改禁碰名单。"


def draft_message(name: str, typed: bool) -> str:
    app = f"「{name}」" if name else "这个应用"
    if typed:
        return f"已写好，等你按发送（{app}设为只起草不发送）。"
    return f"没有发送：{app}设为只起草不发送，请你自己按发送。"


def front_refs(front_app) -> list[AppRef]:
    """The app in front as the CLI reads it (act/focus.py)."""
    pid = front_app.front_pid()
    if pid is None:
        return []
    return [AppRef(bundle=front_app.bundle_id(pid), name=front_app.app_name(pid))]


def _send_named(names: Iterable[str]) -> str | None:
    for n in names:
        if isinstance(n, str) and SEND_NAME.search(n) and not NOT_SEND_NAME.search(n):
            return n
    return None


def _keys(gate: "SafetyGate", cmd: Command, held: Iterable[str]) -> set[str]:
    """Every key the line puts down, with the keys held: a typed character
    under a held modifier is a chord, a line break is Return."""
    from .gate import CHORD_MODIFIERS, TEXT_VERBS, has_line_break, typed_key

    keys = gate.keys_down(cmd, held)
    if cmd.verb in TEXT_VERBS:
        text = cmd.args["text"]
        down = gate.held_keys(held)
        if down & CHORD_MODIFIERS:
            keys = down | {typed_key(ch) for ch in text}
        elif has_line_break(text):
            keys = down | {"return"}
    return keys


def pre_check(
    gate: "SafetyGate",
    cmd: Command,
    refs: Sequence[AppRef],
    held: Iterable[str] = (),
    targets: Sequence[dict] = (),
    under: str = "",
) -> "Verdict | None":
    """Before the gate's own rules: `deny` in a blocked app and for a known
    send in a draft-only app, else None."""
    from .gate import RETURN_CHORDS, Verdict, search_or_address_field

    g = gate.guard
    if g is None:
        return None
    if cmd.verb == "open":
        rule = g.blocked_name(str(cmd.args.get("text") or ""))
        if rule is not None:
            return Verdict("deny", f"{BLOCKED_REASON}: {rule.name}", guard=BLOCKED, guard_rule=rule)
        return None
    if cmd.verb not in ACTING_VERBS:
        return None
    rule = g.blocked_rule(refs)
    if rule is not None:
        return Verdict("deny", f"{BLOCKED_REASON}: {rule.name}", guard=BLOCKED, guard_rule=rule)
    rule = g.draft_rule(refs)
    if rule is None:
        return None

    def draft(why: str) -> "Verdict":
        return Verdict("deny", f"{DRAFT_REASON} in {rule.name}: {why}", guard=DRAFT, guard_rule=rule)

    keys = _keys(gate, cmd, held)
    if keys and any(c <= keys for c in gate.send_combos):
        return draft("a send shortcut")
    els = [e for e in ([command_element(cmd)] if command_element(cmd) else list(targets)) if isinstance(e, dict)]
    if rule.return_sends and ("return" in keys or any(c <= keys for c in RETURN_CHORDS)):
        # Return only searches in a real search or address field; anywhere
        # else in a chat app (the composer, unknown focus) it sends.
        if not (els and all(search_or_address_field(e) for e in els)):
            return draft("Return sends here")
    if cmd.verb in PRESSING_VERBS or "return" in keys or "space" in keys:
        names = [n for e in els for n in element_names(e)] + ([under] if under else [])
        hit = _send_named(names)
        if hit is not None:
            return draft(f"a control named {hit[:40]!r}")
    return None


def post_check(gate: "SafetyGate", cmd: Command, v: "Verdict", refs: Sequence[AppRef]) -> "Verdict":
    """After the gate's own rules: in a draft-only app a question about a
    press or a click stays a question even with confirmations off, since the
    gate cannot rule out that it sends."""
    g = gate.guard
    if g is None or v.action != "confirm" or cmd.verb not in PRESSING_VERBS | {"press", "hold"}:
        return v
    rule = g.draft_rule(refs)
    if rule is None:
        return v
    v.guard, v.guard_rule = DRAFT_ASK, rule
    v.reason = f"{v.reason} ({DRAFT_REASON} app {rule.name}: this may send)"
    return v


# Lines that act on an app (a blocked app refuses them all). Speech, notes,
# waits, drawings and releases are not: a held key can always be let go.
ACTING_VERBS = frozenset(
    {
        "click",
        "double",
        "drag",
        "type",
        "press",
        "hold",
        "scroll",
        "copy",
        "move",
        "el_press",
        "el_type",
        "el_focus",
        "el_answer",
        "inspect",
        "point",
    }
)
# Lines that press something with the pointer or an element action.
PRESSING_VERBS = frozenset({"click", "double", "drag", "el_press", "release"})
