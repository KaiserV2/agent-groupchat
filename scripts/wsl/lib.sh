# shellcheck shell=bash
# Shared helpers for the scripts in scripts/wsl/. Source this file; don't run it.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034  # used by the scripts that source this file
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

if [[ -t 1 ]]; then
  _c_info=$'\033[1;36m' _c_ok=$'\033[1;32m' _c_warn=$'\033[1;33m' _c_err=$'\033[1;31m' _c_off=$'\033[0m'
else  # output is captured (e.g. by Claude Code): no colour codes
  _c_info='' _c_ok='' _c_warn='' _c_err='' _c_off=''
fi
log()  { printf '%s==>%s %s\n' "$_c_info" "$_c_off" "$*"; }
ok()   { printf '%s OK%s %s\n' "$_c_ok" "$_c_off" "$*"; }
warn() { printf '%sWARN%s %s\n' "$_c_warn" "$_c_off" "$*" >&2; }
die()  { printf '%sERROR%s %s\n' "$_c_err" "$_c_off" "$*" >&2; exit 1; }

need_root() { [[ ${EUID} -eq 0 ]] || die "This step must run as root (step.ps1 / step.sh take care of that)."; }
need_user() { [[ ${EUID} -ne 0 ]] || die "Do NOT run this step as root. Run it as your normal Linux user."; }

# Home directory of a named Linux user (for root scripts that act on the user's files).
user_home() { getent passwd "$1" | cut -d: -f6; }

# True inside WSL; false on a normal Linux server (the scripts support both).
is_wsl() {
  [[ -n ${WSL_DISTRO_NAME:-} ]] || grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null
}

# True when `sudo` works without a password prompt.
has_passwordless_sudo() { command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; }

# Make `systemctl --user` work even when we were started by `wsl.exe --exec`
# (that path doesn't always set up the session environment variables).
ensure_user_bus() {
  local uid
  uid="$(id -u)"
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/${uid}}"
  export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR}/bus}"
}

# PATH that matches what the ductor systemd unit uses, plus npm's user prefix.
ensure_user_path() {
  mkdir -p "$HOME/.local/bin"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
  esac
}

# Python interpreter inside ductor's pipx venv (needed to import ductor_bot).
ductor_python() {
  local bin real py
  bin="$(command -v ductor 2>/dev/null || true)"
  [[ -n $bin ]] || return 1
  real="$(readlink -f "$bin")"
  py="$(dirname "$real")/python"
  if [[ ! -x $py ]]; then
    py="$(head -n1 "$real" | sed 's/^#!//')"
  fi
  [[ -x $py ]] || return 1
  printf '%s\n' "$py"
}

HUB="${HUB:-$HOME/agent-hub}"
