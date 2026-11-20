#!/usr/bin/env bash
# Generates ~/.ductor/config/config.json, agents.json and SHAREDMEMORY.md from ~/agent-hub/secrets.env.
# Run as: your normal Linux user   (step.ps1 gen-config)   Extra args are passed through (e.g. --dry-run).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_user
ensure_user_path

py="$(ductor_python)" || die "ductor is not installed. Run: step.ps1 user-tools"
exec "$py" "$SCRIPT_DIR/gen_config.py" "$@"
