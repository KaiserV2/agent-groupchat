#!/usr/bin/env python3
"""Generate ductor's config from ~/agent-hub/secrets.env (+ ~/agent-hub/detected.json).

Writes (backing up anything it replaces into ~/agent-hub/backups/<timestamp>/):
  ~/.ductor/config/config.json   main bot (Claude Code by default)
  ~/.ductor/agents.json          one entry per extra bot (Codex, Grok, Antigravity, ...)
  ~/.ductor/SHAREDMEMORY.md      shared memory for all agents (only the managed block is rewritten)
  ~/agent-hub/agent.env          optional API keys for the systemd service (only if any are set)

Must run with ductor's Python (80-gen-config.sh takes care of that). Idempotent: run it again
after editing secrets.env. Never prints tokens.
"""

from __future__ import annotations

import argparse
import getpass
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

from hubenv import (
    HUB,
    PUBLIC_BASE_URL_FILE,
    PUBLIC_DIR,
    BotSpec,
    bot_specs,
    load_detected,
    load_env,
    parse_id_list,
    redact,
    validate_specs,
    write_private_json,
)

try:
    from ductor_bot.config import AgentConfig
    from ductor_bot.multiagent.models import SubAgentConfig
except ImportError:  # pragma: no cover
    sys.exit("This script needs ductor's Python. Run it through scripts/wsl/80-gen-config.sh.")

DUCTOR_HOME = Path(os.environ.get("DUCTOR_HOME", str(Path.home() / ".ductor")))
CONFIG = DUCTOR_HOME / "config" / "config.json"
AGENTS = DUCTOR_HOME / "agents.json"
SHARED = DUCTOR_HOME / "SHAREDMEMORY.md"
AGENT_ENV = HUB / "agent.env"
REPO = Path(__file__).resolve().parents[2]
SHARED_TEMPLATE = REPO / "templates" / "SHAREDMEMORY.md"
START, END = "<!-- agent-hub:managed:start -->", "<!-- agent-hub:managed:end -->"
MANAGED_BY = "agent-groupchat"
API_KEYS = ("ANTHROPIC_API_KEY", "CLAUDE_CODE_OAUTH_TOKEN", "OPENAI_API_KEY", "XAI_API_KEY", "GEMINI_API_KEY")
STATIC_DEFAULT_MODELS = {"claude": "opus", "codex": "gpt-5.5", "antigravity": "antigravity-default", "gemini": "auto"}
_grok_cache: list[str | None] = []


def grok_default_model() -> str:
    """Ask `grok models` for its default model; fall back to ductor's built-in default."""
    if not _grok_cache:
        found: str | None = None
        exe = shutil.which("grok")
        if exe:
            try:
                out = subprocess.run([exe, "models"], capture_output=True, text=True, timeout=25).stdout
            except (OSError, subprocess.TimeoutExpired):
                out = ""
            first = None
            for line in out.splitlines():
                bullet = re.match(r"^\s*[*\-•]\s+(\S+)(.*)$", line)
                if bullet:
                    model_id = bullet.group(1).split("(")[0].strip(",")
                    if "default" in bullet.group(2).lower() or "(default" in bullet.group(1):
                        found = model_id
                        break
                    first = first or model_id
                default_line = re.match(r"(?i)^\s*Default model:\s*(\S+)", line)
                if default_line:
                    found = default_line.group(1)
                    break
            found = found or first
        _grok_cache.append(found)
    return _grok_cache[0] or "grok-4.5"


def default_model(provider: str) -> str:
    return grok_default_model() if provider == "grok" else STATIC_DEFAULT_MODELS[provider]


def deep_merge(base: dict, override: dict) -> dict:
    out = dict(base)
    for key, value in override.items():
        if isinstance(value, dict) and isinstance(out.get(key), dict):
            out[key] = deep_merge(out[key], value)
        else:
            out[key] = value
    return out


def backup(path: Path, stamp: str) -> None:
    if path.exists():
        dest = HUB / "backups" / stamp
        dest.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, dest / path.name)


def pick_model(spec: BotSpec, existing: dict) -> str:
    """secrets.env wins when it names a model; otherwise keep what /model chose, else a default."""
    if spec.model:
        return spec.model
    if existing.get("provider") == spec.provider and existing.get("model"):
        return str(existing["model"])
    return default_model(spec.provider)


def is_wsl() -> bool:
    if os.environ.get("WSL_DISTRO_NAME"):
        return True
    try:
        return "microsoft" in Path("/proc/sys/kernel/osrelease").read_text().lower()
    except OSError:
        return False


def has_passwordless_sudo() -> bool:
    if not shutil.which("sudo"):
        return False
    try:
        return subprocess.run(["sudo", "-n", "true"], capture_output=True, timeout=10).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def environment_note() -> str:
    """Tells the agents where they run and what they may touch (WSL on the home PC vs a Linux server)."""
    if is_wsl():
        note = "You run headless (no GUI) inside the dedicated WSL2 Ubuntu distro `agenthub` on the owner's Windows PC."
        if Path("/mnt/c/Windows").exists():
            note += " Windows drives are mounted under /mnt/c; don't touch them unless the owner asks."
        else:
            note += " Windows drives and Windows programs are not reachable from here, on purpose."
    else:
        note = (
            f"You run headless on the Linux server `{socket.gethostname()}` as user `{getpass.getuser()}`. "
            "Other people may use this machine: leave their files, processes and GPUs alone, and check with the "
            "owner before reboots, driver or kernel changes, or anything else that affects other users."
        )
    if has_passwordless_sudo():
        note += " You have passwordless sudo (root); use it whenever a task needs it."
    else:
        note += " You do not have sudo; if a task needs root, tell the owner the exact command to run."
    return note


def render_managed_block(env: dict[str, str], specs: list[BotSpec], detected: dict) -> str:
    template = SHARED_TEMPLATE.read_text(encoding="utf-8")
    block = template.split(START, 1)[1].split(END, 1)[0]

    usernames = {k: v.get("username") for k, v in (detected.get("bots") or {}).items()}
    agents = []
    for s in specs:
        handle = f" @{usernames[s.label]}" if usernames.get(s.label) else ""
        agents.append(f"`{s.label}` ({s.provider}{handle})")

    base_url = PUBLIC_BASE_URL_FILE.read_text(encoding="utf-8").strip().rstrip("/") if PUBLIC_BASE_URL_FILE.is_file() else ""
    if base_url:
        links = (
            "to share a web page, HTML report or dashboard as a link, write a self-contained page to "
            f"`{PUBLIC_DIR}/<YYYY-MM-DD>-<short-slug>/index.html` (inline CSS/JS, or keep any assets in the same "
            f"folder) and reply with `{base_url}/<YYYY-MM-DD>-<short-slug>/`. The owner opens it on the phone through "
            "Tailscale; only the owner's devices can reach it. Never put secrets in that folder."
        )
    else:
        links = "link hosting is not set up yet, so send HTML pages as files with `<file:...>` instead."

    values = {
        "AGENT_LIST": ", ".join(agents),
        "OWNER_NAME": env.get("OWNER_NAME", "").strip() or "the owner",
        "REPLY_LANGUAGE": env.get("REPLY_LANGUAGE", "").strip() or "the owner's language",
        "LINKS_BLOCK": links,
        "ENVIRONMENT_NOTE": environment_note(),
    }
    for key, value in values.items():
        block = block.replace("{{" + key + "}}", value)
    return f"{START}{block}{END}"


def write_shared_memory(managed: str, stamp: str) -> str:
    if not SHARED.exists():
        template = SHARED_TEMPLATE.read_text(encoding="utf-8")
        head, rest = template.split(START, 1)
        tail = rest.split(END, 1)[1]
        SHARED.parent.mkdir(parents=True, exist_ok=True)
        SHARED.write_text(head + managed + tail, encoding="utf-8")
        return "created"
    current = SHARED.read_text(encoding="utf-8")
    if START in current and END in current:
        before = current.split(START, 1)[0]
        after = current.split(END, 1)[1]
        updated = before + managed + after
    else:  # someone replaced the whole file: put the managed block back on top
        updated = managed + "\n\n" + current
    if updated != current:
        backup(SHARED, stamp)
        SHARED.write_text(updated, encoding="utf-8")
        return "updated"
    return "unchanged"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dry-run", action="store_true", help="validate and print the summary, write nothing")
    args = ap.parse_args()

    env = load_env()
    specs = bot_specs(env)
    errors = validate_specs(specs)
    if errors:
        print("Fix these lines in ~/agent-hub/secrets.env:")
        for e in errors:
            print(f"  - {e}")
        return 2

    detected = load_detected()
    user_ids = parse_id_list(env.get("TG_USER_ID", "")) or ([detected["user_id"]] if detected.get("user_id") else [])
    if not user_ids:
        print("No Telegram user id yet. Run the detect-ids step (or set TG_USER_ID in secrets.env).")
        return 2
    group_ids = parse_id_list(env.get("TG_GROUP_ID", "")) or ([detected["group_id"]] if detected.get("group_id") else [])
    if not group_ids:
        print("WARN: no group id; the bots will only answer in private chats until you run detect-ids.")

    tz = env.get("TIMEZONE", "").strip() or "America/New_York"
    fg = max(10, int(env.get("FOREGROUND_TIMEOUT_MIN", "") or 120)) * 60.0
    bg = max(30, int(env.get("BACKGROUND_TIMEOUT_MIN", "") or 360)) * 60.0
    stamp = time.strftime("%Y%m%d-%H%M%S")

    # ---------------- main bot: config.json ----------------
    main_spec = specs[0]
    existing_cfg: dict = {}
    if CONFIG.exists():
        existing_cfg = json.loads(CONFIG.read_text(encoding="utf-8"))
    cfg = deep_merge(AgentConfig().model_dump(mode="json"), existing_cfg)
    cfg.update({
        "transport": "telegram",
        "transports": ["telegram"],
        "telegram_token": main_spec.token,
        "allowed_user_ids": user_ids,
        "allowed_group_ids": group_ids,
        "group_mention_only": True,
        "provider": main_spec.provider,
        "model": pick_model(main_spec, existing_cfg),
        "user_timezone": tz,
        "permission_mode": "bypassPermissions",
        "file_access": "all",
        "cli_timeout": fg,
    })
    if main_spec.effort:
        cfg["reasoning_effort"] = main_spec.effort
    cfg["timeouts"].update({
        "normal": fg, "background": bg, "subagent": bg,
        "extend_on_activity": True, "activity_extension": 600.0, "max_extensions": 6,
    })
    cfg["tasks"]["timeout_seconds"] = bg
    cfg["streaming"]["show_tool_progress"] = True
    if env.get("GEMINI_API_KEY", "").strip():
        cfg["gemini_api_key"] = env["GEMINI_API_KEY"].strip()
    AgentConfig(**cfg)  # raises if anything is invalid

    # ---------------- extra bots: agents.json ----------------
    existing_agents: list[dict] = []
    if AGENTS.exists():
        loaded = json.loads(AGENTS.read_text(encoding="utf-8"))
        existing_agents = loaded if isinstance(loaded, list) else []
    by_name = {str(a.get("name", "")).lower(): a for a in existing_agents}
    wanted = {s.label for s in specs[1:]}
    agents: list[dict] = []
    for s in specs[1:]:
        entry = dict(by_name.get(s.label, {}))
        old = dict(entry)
        entry.update({
            "name": s.label,
            "_managed_by": MANAGED_BY,
            "transport": "telegram",
            "telegram_token": s.token,
            "allowed_user_ids": user_ids,
            "allowed_group_ids": group_ids,
            "group_mention_only": True,
            "provider": s.provider,
            "model": pick_model(s, old),
        })
        if s.effort:
            entry["reasoning_effort"] = s.effort
        elif old.get("provider") != s.provider:
            entry.pop("reasoning_effort", None)
        SubAgentConfig(**{k: v for k, v in entry.items() if not k.startswith("_")})
        agents.append(entry)
    removed = []
    for a in existing_agents:  # keep agents you created by hand; drop ours whose token was cleared
        name = str(a.get("name", "")).lower()
        if name in wanted:
            continue
        if a.get("_managed_by") == MANAGED_BY:
            removed.append(name)
        else:
            agents.append(a)

    managed_block = render_managed_block(env, specs, detected)
    api_lines = [f"{k}={env[k].strip()}" for k in API_KEYS if env.get(k, "").strip()]

    # ---------------- summary ----------------
    print("Main bot")
    print(f"  main       {cfg['provider']:<12} {cfg['model']:<22} token {redact(main_spec.token)}")
    print("Extra bots")
    for a in agents:
        print(f"  {a['name']:<10} {a.get('provider', 'inherit'):<12} {a.get('model', 'inherit'):<22} "
              f"token {redact(str(a.get('telegram_token', '')))}")
    if removed:
        print(f"  removed (token cleared in secrets.env): {', '.join(removed)}")
    print(f"Allowed user ids : {user_ids}")
    print(f"Allowed groups   : {group_ids or '(none: private chats only)'}")
    print(f"Timeouts         : foreground {fg / 60:.0f} min (+ up to 60 min while active), background {bg / 60:.0f} min")
    print(f"API keys in env  : {', '.join(line.split('=')[0] for line in api_lines) or 'none (subscription logins)'}")

    if args.dry_run:
        print("\n(dry run: nothing written)")
        return 0

    for path in (CONFIG, AGENTS, AGENT_ENV):
        backup(path, stamp)
    write_private_json(CONFIG, cfg)
    write_private_json(AGENTS, agents)
    shared_state = write_shared_memory(managed_block, stamp)
    if api_lines:
        AGENT_ENV.write_text("\n".join(api_lines) + "\n", encoding="utf-8")
        os.chmod(AGENT_ENV, 0o600)
    elif AGENT_ENV.exists():
        AGENT_ENV.unlink()

    print(f"\nWrote {CONFIG}")
    print(f"Wrote {AGENTS}")
    print(f"SHAREDMEMORY.md  : {shared_state}")
    if api_lines:
        print(f"Wrote {AGENT_ENV} (loaded by the ductor service)")
    print("Next: the service step (installs or restarts the ductor service)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
