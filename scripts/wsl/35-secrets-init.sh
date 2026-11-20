#!/usr/bin/env bash
# Creates ~/agent-hub/secrets.env from the template (only if it doesn't exist yet).
# Run as: your normal Linux user   (step.ps1 secrets, which then opens it in Notepad)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_user

mkdir -p "$HUB"
chmod 700 "$HUB"
if [[ ! -f $HUB/secrets.env ]]; then
  cp "$REPO_DIR/templates/secrets.env.example" "$HUB/secrets.env"
  echo "created $HUB/secrets.env from template"
else
  echo "kept existing $HUB/secrets.env"
fi
chmod 600 "$HUB/secrets.env"
