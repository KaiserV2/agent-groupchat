#!/usr/bin/env bash
# Private links for agent-made web pages, served over Tailscale (only your own devices can open them).
# Run as: root
#   50-tailscale.sh install            install tailscale + start tailscaled
#   50-tailscale.sh serve <linux-user> publish ~<user>/agent-hub/public at https://<host>.<tailnet>.ts.net/
#   50-tailscale.sh off                stop serving
# Logging in (`sudo tailscale up --hostname=agenthub`) is done by you in the Ubuntu terminal.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_root

case "${1:-}" in
  install)
    if ! command -v tailscale >/dev/null 2>&1; then
      log "Installing Tailscale"
      curl -fsSL https://tailscale.com/install.sh | sh
    fi
    systemctl enable --now tailscaled
    ok "tailscale $(tailscale version | head -n1) installed."
    echo "Next (you, in the Ubuntu terminal): sudo tailscale up --hostname=agenthub"
    ;;
  serve)
    USER_NAME="${2:-}"
    [[ -n $USER_NAME ]] || die "usage: 50-tailscale.sh serve <linux-user>"
    USER_HOME="$(user_home "$USER_NAME")"
    PUB="$USER_HOME/agent-hub/public"
    install -d -m 755 -o "$USER_NAME" -g "$USER_NAME" "$PUB"
    tailscale status >/dev/null 2>&1 || die "Tailscale is not logged in yet. Run in the Ubuntu terminal: sudo tailscale up --hostname=agenthub"
    log "Publishing $PUB on your tailnet (HTTPS)"
    # If HTTPS certificates are not enabled for your tailnet yet, this prints a link to enable them.
    if ! timeout 60 tailscale serve --bg "$PUB"; then
      die "tailscale serve failed. If it printed a link to enable HTTPS, open it, enable, then re-run this step."
    fi
    host="$(tailscale status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')"
    [[ -n $host ]] || die "could not read the Tailscale DNS name"
    printf 'https://%s\n' "$host" > "$USER_HOME/agent-hub/public_base_url"
    chown "$USER_NAME:$USER_NAME" "$USER_HOME/agent-hub/public_base_url"
    tailscale serve status || true
    ok "Links will look like: https://$host/<folder>/   (open them on a device logged in to the same Tailscale account)"
    echo "Next: step.ps1 gen-config, then step.ps1 service (teaches the agents the link format)."
    ;;
  off)
    tailscale serve reset || true
    ok "Stopped serving."
    ;;
  *)
    die "usage: 50-tailscale.sh install | serve <linux-user> | off"
    ;;
esac
