#!/usr/bin/env bash
# Base system: systemd check, packages, Node.js LTS, linger, hub folders.
# Works in the WSL distro (step.ps1 root-base) and on a plain Ubuntu/Debian server (scripts/linux/step.sh root-base).
# Run as: root   ->  10-root-base.sh <linux-user>
# Env: FULL_UPGRADE=1 also runs `apt-get upgrade` (default: only in WSL; never by default on a shared server).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_root

USER_NAME="${1:-}"
[[ -n $USER_NAME ]] || die "usage: 10-root-base.sh <linux-user>"
id "$USER_NAME" >/dev/null 2>&1 || die "Linux user '$USER_NAME' does not exist."
USER_HOME="$(user_home "$USER_NAME")"
export DEBIAN_FRONTEND=noninteractive
command -v apt-get >/dev/null 2>&1 || die "This script supports Ubuntu/Debian (apt). On other distros install git, curl, jq, python3 + pipx, Node.js >= 22 and tmux yourself, enable linger (loginctl enable-linger $USER_NAME), then continue with user-tools."

if is_wsl; then
  # --- WSL only: /etc/wsl.conf with systemd on and the default user set -----------------
  log "Configuring /etc/wsl.conf (systemd=true, default user=$USER_NAME)"
  python3 - "$USER_NAME" <<'PY'
import configparser, sys
path = "/etc/wsl.conf"
cp = configparser.ConfigParser()
cp.optionxform = str  # keep key case (appendWindowsPath etc.)
cp.read(path)
for section, key, value in (("boot", "systemd", "true"), ("user", "default", sys.argv[1])):
    if not cp.has_section(section):
        cp.add_section(section)
    cp.set(section, key, value)
with open(path, "w") as fh:
    cp.write(fh)
PY
  if [[ "$(ps -p 1 -o comm= 2>/dev/null)" != "systemd" ]]; then
    warn "systemd is not PID 1 yet. Run 'step.ps1 restart-wsl', then run 'step.ps1 root-base' again."
    exit 3
  fi
else
  [[ "$(ps -p 1 -o comm= 2>/dev/null)" == "systemd" ]] || die "systemd is not running on this machine; ductor needs it for the background service."
fi
ok "systemd is running"

# --- Packages ---------------------------------------------------------------------------
log "apt update"
apt-get update -y
if [[ ${FULL_UPGRADE:-} == 1 ]] || { is_wsl && [[ ${FULL_UPGRADE:-1} != 0 ]]; }; then
  log "apt upgrade (this can take a few minutes)"
  apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade
else
  log "Skipping full apt upgrade (shared server). Set FULL_UPGRADE=1 to force it."
fi

log "Installing base packages"
apt-get install -y --no-install-recommends \
  ca-certificates curl wget git jq unzip zip xz-utils build-essential \
  python3 python3-venv python3-pip tmux less nano lsof file

optional=(pipx gh ripgrep htop dnsutils iputils-ping)
if is_wsl; then optional+=(wslu); fi
for pkg in "${optional[@]}"; do
  apt-get install -y --no-install-recommends "$pkg" >/dev/null 2>&1 || warn "optional package '$pkg' not available here (skipped)"
done
if ! command -v pipx >/dev/null 2>&1; then
  log "pipx not in apt; installing it with pip for $USER_NAME"
  runuser -u "$USER_NAME" -- python3 -m pip install --user --break-system-packages pipx \
    || runuser -u "$USER_NAME" -- python3 -m pip install --user pipx \
    || die "could not install pipx"
fi

# --- Node.js LTS (needed for Codex / Gemini CLI via npm) ----------------------------------
need_node=1
if command -v node >/dev/null 2>&1; then
  major="$(node -p 'process.versions.node.split(".")[0]')"
  if (( major >= 22 )); then need_node=0; fi
fi
if (( need_node )); then
  log "Installing Node.js LTS from NodeSource"
  curl -fsSL https://deb.nodesource.com/setup_lts.x -o /tmp/nodesource_setup.sh
  bash /tmp/nodesource_setup.sh
  apt-get install -y nodejs
fi
ok "node $(node --version), npm $(npm --version)"

# --- Keep the user's systemd services running with no terminal / SSH session open --------
log "Enabling systemd linger for $USER_NAME (ductor runs as a user service)"
loginctl enable-linger "$USER_NAME"
ok "linger: $(loginctl show-user "$USER_NAME" -p Linger --value 2>/dev/null || echo unknown)"

# --- Hub folders ----------------------------------------------------------------------------
install -d -m 700 -o "$USER_NAME" -g "$USER_NAME" "$USER_HOME/agent-hub"
install -d -m 755 -o "$USER_NAME" -g "$USER_NAME" "$USER_HOME/agent-hub/public" "$USER_HOME/projects"

ok "Base system ready."
