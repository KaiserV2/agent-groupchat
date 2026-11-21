#!/usr/bin/env bash
# "Root mode": lets <linux-user> (and therefore every agent ductor runs) use sudo without a password.
# The agents already run with permission prompts off, so after this they can change anything on
# the machine. Only do this where that is what you want.
# Run as: root
#   65-agent-sudo.sh <linux-user>          enable
#   65-agent-sudo.sh <linux-user> --undo   disable
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_root

USER_NAME="${1:-}"
MODE="${2:-enable}"
[[ -n $USER_NAME ]] || die "usage: 65-agent-sudo.sh <linux-user> [--undo]"
id "$USER_NAME" >/dev/null 2>&1 || die "Linux user '$USER_NAME' does not exist."
[[ $USER_NAME != root ]] || die "Pick the normal user that runs ductor, not root."
command -v visudo >/dev/null 2>&1 || die "visudo not found (is sudo installed?)"

FILE="/etc/sudoers.d/90-agent-hub-${USER_NAME}"

if [[ $MODE == --undo ]]; then
  rm -f "$FILE"
  ok "Root mode off: $USER_NAME needs a password for sudo again."
  exit 0
fi

tmp="$(mktemp)"
printf '# Added by agent-groupchat (65-agent-sudo.sh). Remove this file to undo.\n%s ALL=(ALL) NOPASSWD:ALL\n' "$USER_NAME" > "$tmp"
chmod 440 "$tmp"
visudo -cf "$tmp" >/dev/null || { rm -f "$tmp"; die "sudoers syntax check failed; nothing changed."; }
install -m 440 -o root -g root "$tmp" "$FILE"
rm -f "$tmp"
ok "Root mode on: $USER_NAME can now run sudo without a password ($FILE)."
echo "Next: re-run gen-config and service so the agents are told they have root."
