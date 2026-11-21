"""Shared helpers for tg_detect.py and gen_config.py (standard library only).

Secrets live in ~/agent-hub/secrets.env. Nothing in this module ever prints a token.
"""

from __future__ import annotations

import json
import os
import re
from dataclasses import dataclass
from pathlib import Path

HUB = Path(os.environ.get("HUB", str(Path.home() / "agent-hub")))
SECRETS = HUB / "secrets.env"
DETECTED = HUB / "detected.json"
PUBLIC_DIR = HUB / "public"
PUBLIC_BASE_URL_FILE = HUB / "public_base_url"

TOKEN_RE = re.compile(r"^\d{5,}:[A-Za-z0-9_-]{30,}$")
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,31}$")
PROVIDERS = ("claude", "codex", "grok", "antigravity", "gemini")
EFFORTS = ("none", "minimal", "low", "medium", "high", "xhigh", "max")
MAX_SUBS = 9


@dataclass(frozen=True)
class BotSpec:
    label: str  # "main" for the main bot, otherwise the sub-agent name
    token: str
    provider: str
    model: str
    effort: str

    @property
    def is_main(self) -> bool:
        return self.label == "main"


def load_env(path: Path = SECRETS) -> dict[str, str]:
    """Parse KEY=value lines. Tolerates a UTF-8 BOM, CRLF, quotes and `export `."""
    if not path.is_file():
        raise SystemExit(f"Missing {path}. Create it first with the secrets step")
    out: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8-sig").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[len("export ") :].lstrip()
        if "=" not in line:
            continue
        key, _, value = line.partition("=")
        key, value = key.strip(), value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
            value = value[1:-1]
        out[key] = value
    try:
        os.chmod(path, 0o600)
    except OSError:
        pass
    return out


def redact(token: str) -> str:
    return f"...{token[-4:]}" if token else "(empty)"


def bot_specs(env: dict[str, str]) -> list[BotSpec]:
    specs: list[BotSpec] = []
    main_token = env.get("MAIN_TOKEN", "").strip()
    if main_token:
        specs.append(
            BotSpec(
                label="main",
                token=main_token,
                provider=(env.get("MAIN_PROVIDER", "") or "claude").strip().lower(),
                model=env.get("MAIN_MODEL", "").strip(),
                effort=env.get("MAIN_EFFORT", "").strip().lower(),
            )
        )
    for i in range(1, MAX_SUBS + 1):
        token = env.get(f"SUB{i}_TOKEN", "").strip()
        if not token:
            continue
        specs.append(
            BotSpec(
                label=env.get(f"SUB{i}_NAME", "").strip().lower() or f"sub{i}",
                token=token,
                provider=env.get(f"SUB{i}_PROVIDER", "").strip().lower(),
                model=env.get(f"SUB{i}_MODEL", "").strip(),
                effort=env.get(f"SUB{i}_EFFORT", "").strip().lower(),
            )
        )
    return specs


def validate_specs(specs: list[BotSpec]) -> list[str]:
    errors: list[str] = []
    if not specs or not specs[0].is_main:
        errors.append("MAIN_TOKEN is empty: the main bot is required.")
    seen_tokens: dict[str, str] = {}
    seen_names: set[str] = set()
    for s in specs:
        if not TOKEN_RE.match(s.token):
            errors.append(f"{s.label}: token does not look like a BotFather token (expected 1234567890:AA...).")
        if s.token in seen_tokens:
            errors.append(f"{s.label} and {seen_tokens[s.token]} share one token; every bot needs its own token.")
        seen_tokens[s.token] = s.label
        if s.provider not in PROVIDERS:
            errors.append(f"{s.label}: PROVIDER must be one of {', '.join(PROVIDERS)} (got '{s.provider}').")
        if s.effort and s.effort not in EFFORTS:
            errors.append(f"{s.label}: EFFORT '{s.effort}' is not one of {', '.join(EFFORTS)}.")
        if s.effort == "max" and s.provider not in ("claude", "grok"):
            errors.append(f"{s.label}: EFFORT 'max' only works with Claude or Grok.")
        if s.effort in ("none", "minimal") and s.provider != "grok":
            errors.append(f"{s.label}: EFFORT '{s.effort}' only works with Grok.")
        if not s.is_main:
            if not NAME_RE.match(s.label) or s.label == "main":
                errors.append(f"{s.label}: NAME must be lowercase letters/digits/-/_ and not 'main'.")
            if s.label in seen_names:
                errors.append(f"{s.label}: NAME is used twice.")
            seen_names.add(s.label)
    return errors


def parse_id_list(raw: str) -> list[int]:
    ids: list[int] = []
    for part in raw.replace(";", ",").split(","):
        part = part.strip()
        if part.lstrip("-").isdigit():
            ids.append(int(part))
    return ids


def load_detected() -> dict:
    if DETECTED.is_file():
        try:
            return json.loads(DETECTED.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return {}
    return {}


def write_private_json(path: Path, data: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.chmod(tmp, 0o600)
    tmp.replace(path)
