#!/usr/bin/env bash
# Finds your Telegram user id + group id from the bots' recent messages (see tg_detect.py).
# Run as: your normal Linux user, while ductor is NOT running   (step.ps1 detect-ids)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_user
ensure_user_bus

if systemctl --user is-active --quiet ductor 2>/dev/null; then
  log "Stopping ductor while we read Telegram updates (it will be started again by step.ps1 service)"
  systemctl --user stop ductor
fi
exec python3 "$SCRIPT_DIR/tg_detect.py" "$@"
