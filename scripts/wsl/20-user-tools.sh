#!/usr/bin/env bash
# Installs the agent CLIs and ductor for the normal Linux user.
# Run as: your normal Linux user   (step.ps1 user-tools)
#
# Env toggles (optional):
#   INSTALL_GROK=0          skip Grok Build CLI
#   INSTALL_AGY=0           skip Antigravity CLI (agy)
#   INSTALL_GEMINI_CLI=1    also install Gemini CLI (only useful with a paid GEMINI_API_KEY)
#   DUCTOR_VERSION=0.20.1   ductor version to install ("latest" = newest on PyPI)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_user
ensure_user_path

INSTALL_GROK="${INSTALL_GROK:-1}"
INSTALL_AGY="${INSTALL_AGY:-1}"
INSTALL_GEMINI_CLI="${INSTALL_GEMINI_CLI:-0}"
DUCTOR_VERSION="${DUCTOR_VERSION:-0.20.1}"

failures=()

# If an installer put a binary somewhere off PATH, link it into ~/.local/bin
# (the ductor systemd service only searches ~/.local/bin, /usr/local/bin, /usr/bin, /bin).
link_into_local_bin() {
  local name="$1" hit
  hash -r
  if command -v "$name" >/dev/null 2>&1; then return 0; fi
  hit="$(find "$HOME" -maxdepth 5 -type f -name "$name" -perm -u+x \
          -not -path '*/node_modules/*' -not -path '*/.cache/*' 2>/dev/null | head -n1 || true)"
  if [[ -n $hit ]]; then
    ln -sf "$hit" "$HOME/.local/bin/$name"
    hash -r
    ok "linked $hit -> ~/.local/bin/$name"
    return 0
  fi
  return 1
}

step() {  # step <label> <function>
  local label="$1"; shift
  log "$label"
  if "$@"; then ok "$label"; else warn "$label FAILED"; failures+=("$label"); fi
}

install_claude() {
  if ! command -v claude >/dev/null 2>&1; then
    curl -fsSL https://claude.ai/install.sh | bash
  fi
  link_into_local_bin claude && claude --version
}

install_codex() {
  npm config set prefix "$HOME/.local"
  npm install -g @openai/codex@latest
  link_into_local_bin codex && codex --version
}

install_grok() {
  if ! command -v grok >/dev/null 2>&1; then
    curl -fsSL https://x.ai/cli/install.sh | bash
  fi
  link_into_local_bin grok && grok --version
}

install_agy() {
  if ! command -v agy >/dev/null 2>&1; then
    curl -fsSL https://antigravity.google/cli/install.sh | bash
  fi
  link_into_local_bin agy && agy --version
}

install_gemini_cli() {
  npm config set prefix "$HOME/.local"
  npm install -g @google/gemini-cli@latest
  link_into_local_bin gemini && gemini --version
}

install_ductor() {
  pipx ensurepath >/dev/null 2>&1 || true
  local current
  current="$(pipx list --short 2>/dev/null | awk '$1=="ductor"{print $2}')"
  if [[ $DUCTOR_VERSION == latest ]]; then
    if [[ -n $current ]]; then pipx upgrade ductor; else pipx install ductor; fi
  elif [[ $current != "$DUCTOR_VERSION" ]]; then
    pipx install --force "ductor==${DUCTOR_VERSION}"
  fi
  link_into_local_bin ductor && pipx list --short | grep '^ductor '
}

step "Claude Code" install_claude
step "OpenAI Codex CLI" install_codex
if [[ $INSTALL_GROK == 1 ]]; then step "xAI Grok Build CLI" install_grok; fi
if [[ $INSTALL_AGY == 1 ]]; then step "Google Antigravity CLI (agy)" install_agy; fi
if [[ $INSTALL_GEMINI_CLI == 1 ]]; then step "Google Gemini CLI" install_gemini_cli; fi
step "ductor (Telegram bridge)" install_ductor

echo
if ((${#failures[@]})); then
  warn "Some installs failed: ${failures[*]}"
  warn "Fix the error shown above for each, then run 'step.ps1 user-tools' again (it skips what is already installed)."
  exit 1
fi
ok "All tools installed. Next: logins (see docs/logins.md)."
