#!/usr/bin/env bash
# Runs right after step.ps1 copies the repo into ~/agent-hub/repo.
# Normalizes line endings (in case Git for Windows converted them) and creates the hub folders.
# Run as: your normal Linux user.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

find "$REPO" -type f \( -name '*.sh' -o -name '*.py' -o -name '*.md' -o -name '*.example' -o -name '*.conf' \) \
  -exec sed -i 's/\r$//' {} +
find "$REPO/scripts/wsl" -type f \( -name '*.sh' -o -name '*.py' \) -exec chmod u+x {} +

mkdir -p "$HOME/agent-hub/public" "$HOME/agent-hub/backups" "$HOME/projects"
chmod 700 "$HOME/agent-hub"

echo "Repo synced to $REPO"
