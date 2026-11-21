#!/usr/bin/env bash
# Isolates the agenthub distro from Windows: no C:\ mount, no launching Windows programs.
# The agents run with permission prompts turned off, so this keeps them inside Linux.
# Run as: root
#   60-harden.sh <linux-user>          apply
#   60-harden.sh <linux-user> --undo   revert (for maintenance)
# Takes effect after the distro restarts (step.ps1 harden does that for you).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_root
is_wsl || die "Hardening only applies to the WSL setup (there is no Windows side on a Linux server)."

USER_NAME="${1:-}"
MODE="${2:-apply}"
[[ -n $USER_NAME ]] || die "usage: 60-harden.sh <linux-user> [--undo]"
id "$USER_NAME" >/dev/null 2>&1 || die "Linux user '$USER_NAME' does not exist."

if [[ $MODE == --undo ]]; then VALUE=true; else VALUE=false; fi

python3 - "$USER_NAME" "$VALUE" <<'PY'
import configparser, sys
user, value = sys.argv[1], sys.argv[2]
path = "/etc/wsl.conf"
cp = configparser.ConfigParser()
cp.optionxform = str
cp.read(path)
settings = {
    ("boot", "systemd"): "true",
    ("user", "default"): user,
    ("automount", "enabled"): value,        # false = C:\ is not mounted under /mnt/c
    ("interop", "enabled"): value,          # false = Linux can't start Windows .exe files
    ("interop", "appendWindowsPath"): value,
}
for (section, key), val in settings.items():
    if not cp.has_section(section):
        cp.add_section(section)
    cp.set(section, key, val)
with open(path, "w") as fh:
    cp.write(fh)
print(open(path).read())
PY

if [[ $VALUE == false ]]; then
  ok "Hardening written. Restart the distro to apply (step.ps1 harden does this)."
else
  ok "Hardening removed. Restart the distro to apply (step.ps1 restart-wsl)."
fi
