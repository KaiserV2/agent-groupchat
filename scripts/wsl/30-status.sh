#!/usr/bin/env bash
# Read-only health report. Never prints secrets.
# Run as: your normal Linux user   (step.ps1 status)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_user
ensure_user_path
ensure_user_bus
set +e  # report everything, don't stop at the first problem

section() { printf '\n## %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

section "System"
echo "distro : $(. /etc/os-release && echo "$PRETTY_NAME")"
echo "user   : $(id -un)   home: $HOME"
echo "pid 1  : $(ps -p 1 -o comm=)   systemd: $(systemctl is-system-running 2>/dev/null)"
echo "linger : $(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)"
if is_wsl; then
  if [[ -d /mnt/c/Windows ]]; then echo "where  : WSL, Windows drives mounted (/mnt/c)"; else echo "where  : WSL, hardened (no Windows drives)"; fi
else
  echo "where  : Linux server $(hostname)"
fi
if has_passwordless_sudo; then echo "sudo   : passwordless (agents can use root)"; else echo "sudo   : needs a password (agents cannot use root)"; fi

section "Tools"
for t in node npm pipx claude codex grok agy gemini ductor gh tailscale; do
  if have "$t"; then
    case "$t" in
      ductor) v="$("$(ductor_python)" -c 'import importlib.metadata as m; print(m.version("ductor"))' 2>/dev/null)" ;;
      *) v="$("$t" --version 2>/dev/null | head -n1)" ;;
    esac
    printf '  %-9s %s\n' "$t" "${v:-installed}"
  else
    printf '  %-9s -\n' "$t"
  fi
done

section "Provider logins (as ductor sees them)"
if py="$(ductor_python)"; then
  "$py" - <<'PY'
from ductor_bot.cli import auth
for name in ("claude", "codex", "grok", "antigravity", "gemini"):
    fn = getattr(auth, f"check_{name}_auth", None)
    if fn is None:
        continue
    try:
        r = fn()
        extra = f"  (credentials updated {r.age_human})" if r.auth_age else ""
        print(f"  {name:<12} {r.status.value}{extra}")
    except Exception as exc:  # pragma: no cover - diagnostics only
        print(f"  {name:<12} check failed: {exc.__class__.__name__}")
PY
else
  echo "  ductor not installed yet"
fi

section "Agent hub files"
for f in "$HUB/secrets.env" "$HUB/detected.json" "$HUB/agent.env" "$HUB/public_base_url" \
         "$HOME/.ductor/config/config.json" "$HOME/.ductor/agents.json" "$HOME/.ductor/SHAREDMEMORY.md"; do
  if [[ -f $f ]]; then printf '  [x] %s\n' "$f"; else printf '  [ ] %s\n' "$f"; fi
done
if [[ -f $HOME/.ductor/agents.json ]] && have jq; then
  echo "  sub-agents: $(jq -r '[.[] | "\(.name)(\(.provider // "inherit"))"] | join(", ")' "$HOME/.ductor/agents.json")"
fi

section "ductor service"
if systemctl --user cat ductor >/dev/null 2>&1; then
  echo "  unit   : installed"
  echo "  active : $(systemctl --user is-active ductor)"
  echo "  enabled: $(systemctl --user is-enabled ductor)"
  echo "  last log lines:"
  journalctl --user -u ductor -n 8 --no-pager -o cat 2>/dev/null | sed 's/^/    /'
else
  echo "  not installed yet"
fi

section "Tailscale (links)"
if have tailscale; then
  tailscale status --self --peers=false 2>/dev/null | sed 's/^/  /' || echo "  not logged in"
  [[ -f $HUB/public_base_url ]] && echo "  public base: $(cat "$HUB/public_base_url")"
else
  echo "  not installed (optional)"
fi
exit 0
