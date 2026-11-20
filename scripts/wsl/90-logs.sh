#!/usr/bin/env bash
# Shows recent ductor logs.   Run as: your normal Linux user   (step.ps1 logs)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_user
ensure_user_bus
journalctl --user -u ductor -n "${1:-200}" --no-pager -o short-iso
