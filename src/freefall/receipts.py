"""Run receipts (运行回执): what a task was asked to do and what actually ran.

After each task the brain writes one receipt in the data folder
(receipts/<id>.json, owner-only): the request, every action with the app it
went to and how it ended (ran, asked and confirmed, refused, failed), what
was refused or left as a draft, how long it took, the model, and the first
and last screen frames of the run (receipts/<id>-start.jpg, -end.jpg). The
frames stay on this computer: nothing here is sent anywhere, and the phone
remote page gets the text only. The newest `keep` receipts are kept
(config `receipts_keep`, 0 turns receipts off).

The idea and the fields follow public issue #144 and pull request #499 by
Naman123935 on walidboulanouar/freefall; this is a smaller store written by
the brain, so a task run from the phone or the CLI gets a receipt too.
"""

from __future__ import annotations

import json
import os
import re
import tempfile
import uuid
from dataclasses import asdict, dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Iterable

from .redact import redact
from .safety import guardrails

DIR_NAME = "receipts"
DEFAULT_KEEP = 30
MAX_STEPS = 400
MAX_LINE = 300
RECEIPT_ID = re.compile(r"\d{8}-\d{6}-[0-9a-f]{6}")
_TYPED = re.compile(r'^(type(?:\s+#\d+)?)\s+(".*)$', re.S)


@dataclass
class Step:
    n: int
    line: str
    app: str = ""
    result: str = "ok"  # ok | confirmed | denied | blocked | draft | error | skipped
    detail: str = ""


@dataclass
class Receipt:
    id: str
    started_at: str
    ended_at: str
    duration_s: float
    request: str
    mode: str
    model: str
    status: str
    summary: str
    steps: list[Step] = field(default_factory=list)
    refused: list[str] = field(default_factory=list)
    draft: str = ""  # what was left for the user to send, in plain words
    apps: list[str] = field(default_factory=list)
    start_shot: str = ""
    end_shot: str = ""

    def public(self) -> dict:
        """The receipt without typed text or pictures, for the phone page."""
        d = asdict(self)
        d.pop("start_shot"), d.pop("end_shot")
        for step in d["steps"]:
            step["line"] = hide_typed(step["line"])
        return d


def hide_typed(line: str) -> str:
    """`type "hello"` as `type [5 个字]`: what was typed stays on the Mac."""
    m = _TYPED.match(line)
    if not m:
        return line
    text = m.group(2).strip().strip('"')
    return f"{m.group(1)} [{len(text)} 个字]"


def _clean(text: object, limit: int) -> str:
    return " ".join(redact(str(text or "")).split())[:limit]


def steps_from(timings: Iterable) -> list[Step]:
    """One step per command the run handled, from the brain's ActionTiming
    rows (`extra`: verdict, reason, error, app, guard, confirmed)."""
    out: list[Step] = []
    for t in timings:
        extra = getattr(t, "extra", None) or {}
        line = _clean(getattr(t, "command", ""), MAX_LINE)
        if not line:
            continue
        verdict, error, guard = extra.get("verdict"), extra.get("error"), extra.get("guard")
        detail = ""
        if guard == guardrails.BLOCKED or guardrails.client_refusal(error) == guardrails.BLOCKED:
            result = "blocked"
            detail = _clean(extra.get("reason") or error, 200)
        elif (guard == guardrails.DRAFT and verdict == "deny") or guardrails.client_refusal(error) == guardrails.DRAFT:
            result = "draft"
            detail = _clean(extra.get("reason") or error, 200)
        elif verdict == "deny":
            result = "denied"
            detail = _clean(extra.get("reason"), 200)
        elif extra.get("skipped") or extra.get("repeat_skipped"):
            result = "skipped"
        elif error:
            result = "error"
            detail = _clean(error, 200)
        elif extra.get("confirmed"):
            result = "confirmed"
        else:
            result = "ok"
        out.append(Step(len(out) + 1, line, _clean(extra.get("app"), 80), result, detail))
        if len(out) >= MAX_STEPS:
            break
    return out


def new_id(now: datetime | None = None) -> str:
    return (now or datetime.now()).strftime("%Y%m%d-%H%M%S") + "-" + uuid.uuid4().hex[:6]


class ReceiptStore:
    def __init__(self, folder: str | Path, keep: int = DEFAULT_KEEP):
        self.folder = Path(folder).expanduser()
        self.keep = max(0, int(keep))

    @classmethod
    def in_data_dir(cls, data_dir: str | Path, keep: int = DEFAULT_KEEP) -> "ReceiptStore":
        return cls(Path(data_dir).expanduser() / DIR_NAME, keep)

    def _put(self, name: str, data: bytes) -> None:
        fd, tmp = tempfile.mkstemp(prefix=".receipt-", dir=self.folder)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(data)
            os.chmod(tmp, 0o600)
            os.replace(tmp, self.folder / name)
        except BaseException:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise

    def write(
        self,
        *,
        request: str,
        mode: str,
        model: str,
        status: str,
        summary: str,
        timings: Iterable = (),
        started: datetime,
        ended: datetime | None = None,
        start_jpeg: bytes | None = None,
        end_jpeg: bytes | None = None,
        guard_outcome: tuple[str, str] | None = None,
    ) -> Receipt | None:
        """Write one receipt and drop the oldest past `keep`. None when
        receipts are off."""
        if self.keep <= 0:
            return None
        ended = ended or datetime.now().astimezone()
        rid = new_id(started)
        steps = steps_from(timings)
        receipt = Receipt(
            id=rid,
            started_at=started.isoformat(timespec="seconds"),
            ended_at=ended.isoformat(timespec="seconds"),
            duration_s=round(max(0.0, (ended - started).total_seconds()), 1),
            request=_clean(request, 2000),
            mode=_clean(mode, 40),
            model=_clean(model, 120),
            status=_clean(status, 40),
            summary=_clean(summary, 600),
            steps=steps,
            refused=[
                f"{hide_typed(s.line)}（{s.detail or s.result}）"
                for s in steps
                if s.result in ("denied", "blocked", "draft")
            ],
            draft=guard_outcome[1] if guard_outcome and guard_outcome[0] == guardrails.DRAFT else "",
            apps=sorted({s.app for s in steps if s.app}),
        )
        self.folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        if start_jpeg:
            receipt.start_shot = f"{rid}-start.jpg"
            self._put(receipt.start_shot, start_jpeg)
        if end_jpeg:
            receipt.end_shot = f"{rid}-end.jpg"
            self._put(receipt.end_shot, end_jpeg)
        self._put(f"{rid}.json", json.dumps(asdict(receipt), ensure_ascii=False, indent=1).encode("utf-8"))
        self.prune()
        return receipt

    def ids(self) -> list[str]:
        """Newest first."""
        try:
            names = [p.stem for p in self.folder.iterdir() if p.suffix == ".json" and RECEIPT_ID.fullmatch(p.stem)]
        except OSError:
            return []
        return sorted(names, reverse=True)

    def prune(self) -> None:
        for rid in self.ids()[self.keep :]:
            for name in (f"{rid}.json", f"{rid}-start.jpg", f"{rid}-end.jpg"):
                try:
                    (self.folder / name).unlink()
                except OSError:
                    pass

    def read(self, rid: str) -> dict | None:
        if not RECEIPT_ID.fullmatch(rid or ""):
            return None
        try:
            data = json.loads((self.folder / f"{rid}.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return None
        if not isinstance(data, dict):
            return None
        for key in ("start_shot", "end_shot"):
            # Absolute paths for the app, only for files that are really there.
            name = data.get(key)
            path = self.folder / name if isinstance(name, str) and name and "/" not in name else None
            data[key] = str(path) if path is not None and path.is_file() else ""
        return data

    def all(self, limit: int = DEFAULT_KEEP) -> list[dict]:
        return [d for d in (self.read(rid) for rid in self.ids()[: max(0, limit)]) if d is not None]
