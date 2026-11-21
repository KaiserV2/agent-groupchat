#!/usr/bin/env bash
# Entry point for running agent-groupchat on a plain Linux server (Ubuntu/Debian), e.g. a lab
# machine you only reach over SSH. Run from the repo folder as your normal user (never root):
#
#   bash scripts/linux/step.sh <step>
#
# Steps, in the order the runbook (CLAUDE.md, "Linux server mode") uses them:
#   preflight          read-only checks of this server
#   agent-sudo         root mode: passwordless sudo for you and your agents (asks your sudo password once)
#   agent-sudo-off     undo root mode
#   root-base          packages, Node.js, linger                      (sudo)
#   user-tools         Claude Code, Codex, Grok Build, agy, ductor
#   status             health report (never prints secrets)
#   secrets            create ~/agent-hub/secrets.env, then you edit it (nano or scp)
#   detect-ids         find your Telegram user id + group id
#   gen-config         write the ductor config   (gen-config-dry = preview only)
#   service            install/restart the ductor background service
#   logs               recent ductor logs
#   restart            restart ductor
#   tailscale-install  private links, part 1                          (sudo)
#   tailscale-serve    private links, part 2                          (sudo)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../wsl" && pwd)/lib.sh"
W="$REPO_DIR/scripts/wsl"
ME="$(id -un)"
[[ ${EUID} -ne 0 ]] || die "Run this as your normal user, not root (it calls sudo itself)."
if is_wsl; then
  warn "This is WSL. On the Windows PC use scripts\\windows\\step.ps1 instead."
fi

# Root steps: run directly when sudo needs no password; in an interactive terminal let sudo ask;
# otherwise (e.g. called by Claude Code) tell the human what to run.
as_root() {
  if has_passwordless_sudo; then
    sudo -n bash "$@"
  elif [[ -t 0 ]]; then
    sudo bash "$@"
  else
    echo "ACTION FOR YOU: this step needs your sudo password. Run it yourself in your SSH terminal:"
    echo "  cd $REPO_DIR && bash scripts/linux/step.sh $STEP"
    exit 10
  fi
}

STEP="${1:-}"
case "$STEP" in
  preflight)
    # shellcheck disable=SC1091
    . /etc/os-release
    echo "OS      : ${PRETTY_NAME:-unknown}"
    echo "user    : $ME   host: $(hostname)"
    echo "systemd : $(ps -p 1 -o comm=)"
    echo "python3 : $(python3 --version 2>&1)   (ductor needs >= 3.11; older is handled automatically)"
    if has_passwordless_sudo; then echo "sudo    : passwordless"; else echo "sudo    : asks for a password (root steps will ask you; 'agent-sudo' turns on root mode)"; fi
    if command -v apt-get >/dev/null 2>&1; then echo "apt     : yes"; else echo "apt     : NO (not Ubuntu/Debian; see docs/linux-server.md)"; fi
    echo "disk    : $(df -h "$HOME" | awk 'NR==2 {print $4 " free in " $6}')"
    for t in git curl node claude codex grok agy ductor tailscale; do
      printf '  %-9s %s\n' "$t" "$(command -v "$t" || echo -)"
    done
    echo
    echo "NEXT: agent-sudo (if you want root mode), then root-base"
    ;;
  agent-sudo)     as_root "$W/65-agent-sudo.sh" "$ME" ;;
  agent-sudo-off) as_root "$W/65-agent-sudo.sh" "$ME" --undo ;;
  root-base)      as_root "$W/10-root-base.sh" "$ME" ;;
  user-tools)     bash -l "$W/20-user-tools.sh" ;;
  status)         bash -l "$W/30-status.sh" ;;
  secrets)
    bash "$W/35-secrets-init.sh"
    echo
    echo "ACTION FOR YOU, in your SSH terminal:"
    echo "  nano ~/agent-hub/secrets.env"
    echo "  Paste this server's bot tokens after MAIN_TOKEN= / SUB1_TOKEN= ..., then Ctrl+O, Enter, Ctrl+X."
    echo "  (Or write the file on your laptop and copy it: scp secrets.env $(hostname):~/agent-hub/secrets.env)"
    echo "  Use NEW bots for this server: a token can only run on one machine at a time."
    ;;
  detect-ids)     bash -l "$W/70-detect-ids.sh" ;;
  gen-config)     bash -l "$W/80-gen-config.sh" ;;
  gen-config-dry) bash -l "$W/80-gen-config.sh" --dry-run ;;
  service)        bash -l "$W/40-service.sh" ;;
  logs)           bash -l "$W/90-logs.sh" ;;
  restart)
    ensure_user_bus
    systemctl --user restart ductor
    sleep 5
    systemctl --user is-active ductor
    ;;
  tailscale-install)
    as_root "$W/50-tailscale.sh" install
    echo "ACTION FOR YOU: run  sudo tailscale up --hostname=agenthub-$(hostname -s)  and open the printed link on your laptop."
    ;;
  tailscale-serve) as_root "$W/50-tailscale.sh" serve "$ME" ;;
  *)
    sed -n '2,22p' "${BASH_SOURCE[0]}"
    exit 2
    ;;
esac
