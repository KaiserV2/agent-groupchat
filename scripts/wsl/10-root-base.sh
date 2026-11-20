#!/usr/bin/env bash
# Base system for the agenthub distro: systemd, packages, Node.js LTS, linger.
# Run as: root   (step.ps1 root-base  ->  wsl -d agenthub -u root ... 10-root-base.sh <linux-user>)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_root

USER_NAME="${1:-}"
[[ -n $USER_NAME ]] || die "usage: 10-root-base.sh <linux-user>"
id "$USER_NAME" >/dev/null 2>&1 || die "Linux user '$USER_NAME' does not exist. Finish the first-launch user setup first."
USER_HOME="$(user_home "$USER_NAME")"
export DEBIAN_FRONTEND=noninteractive

# --- 1. /etc/wsl.conf: systemd on, default user set --------------------------------------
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
ok "systemd is running"

# --- 2. Packages ------------------------------------------------------------------------
log "apt update / upgrade (this can take a few minutes)"
apt-get update -y
apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade

log "Installing base packages"
apt-get install -y --no-install-recommends \
  ca-certificates curl wget git jq unzip zip xz-utils build-essential \
  python3 python3-venv python3-pip pipx \
  wslu gh ripgrep tmux htop less nano dnsutils iputils-ping lsof file

# --- 3. Node.js LTS (needed for Codex / Gemini CLI via npm) ------------------------------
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

# --- 4. Keep the user's systemd services running without an open terminal ----------------
log "Enabling systemd linger for $USER_NAME (ductor runs as a user service)"
loginctl enable-linger "$USER_NAME"
ok "linger: $(loginctl show-user "$USER_NAME" -p Linger --value 2>/dev/null || echo unknown)"

# --- 5. Hub folders -----------------------------------------------------------------------
install -d -m 700 -o "$USER_NAME" -g "$USER_NAME" "$USER_HOME/agent-hub"
install -d -m 755 -o "$USER_NAME" -g "$USER_NAME" "$USER_HOME/agent-hub/public" "$USER_HOME/projects"

ok "Base system ready."
