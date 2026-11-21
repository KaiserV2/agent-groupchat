#!/usr/bin/env bash
# Installs (first time) or restarts (later) the ductor systemd user service.
# Also wires ~/agent-hub/agent.env (optional API keys) into the service.
# Run as: your normal Linux user   (step.ps1 service)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_user
ensure_user_path
ensure_user_bus

command -v ductor >/dev/null 2>&1 || die "ductor is not installed. Run the user-tools step."
[[ -f $HOME/.ductor/config/config.json ]] || die "No ductor config yet. Run the gen-config step."
[[ $(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null) == yes ]] \
  || die "systemd linger is off (the bots would stop when no terminal is open). Run the root-base step."

# Drop-in: optional env file with API keys (the leading '-' makes it optional).
dropin_dir="$HOME/.config/systemd/user/ductor.service.d"
mkdir -p "$dropin_dir"
cat > "$dropin_dir/10-agent-hub.conf" <<EOF
[Service]
EnvironmentFile=-%h/agent-hub/agent.env
EOF

if ! systemctl --user cat ductor >/dev/null 2>&1; then
  log "Installing the ductor service"
  ductor service install
else
  log "Restarting the ductor service"
  systemctl --user daemon-reload
  systemctl --user enable ductor >/dev/null 2>&1 || true
  systemctl --user restart ductor
fi

sleep 8
state="$(systemctl --user is-active ductor || true)"
journalctl --user -u ductor -n 25 --no-pager -o cat || true
if [[ $state != active ]]; then
  die "ductor is '$state'. Read the log above (or: journalctl --user -u ductor -n 200)."
fi
ok "ductor is running. Send /status to your main bot in Telegram."
