#!/bin/bash
# OpenClaw Gateway Restart — system LaunchDaemon edition
# Usage: ./restart_gateway.sh
#
# Why this exists: `openclaw gateway restart` does not work when the gateway
# runs as a system LaunchDaemon (macOS). If yours is a normal user LaunchAgent
# install, you don't need this script: use `openclaw gateway restart`.
# The CLI only manages user LaunchAgents, but this gateway runs as a system
# LaunchDaemon in /Library/LaunchDaemons. `openclaw gateway status` reports
# "LaunchAgent (not loaded)" for a service that is plainly running, and
# refuses lifecycle actions with "the custom system daemon belongs to its
# deployment owner." That owner is us, so we drive launchctl directly.
set -e

DAEMON_LABEL="ai.openclaw.gateway"
DAEMON_PLIST="/Library/LaunchDaemons/${DAEMON_LABEL}.plist"
GATEWAY_URL="http://127.0.0.1:18789/"
export PATH="/opt/homebrew/bin:$PATH"

if [ "$EUID" -eq 0 ]; then
    echo "❌ Do not run as root. Run as your normal user (sudo is used internally)."
    exit 1
fi

if [ ! -f "$DAEMON_PLIST" ]; then
    echo "❌ Daemon plist not found at $DAEMON_PLIST"
    exit 1
fi

# 1. Validate config BEFORE bouncing the service. A malformed openclaw.json
#    will not stop launchd from restarting, but the gateway will fail to come
#    back and you lose the session that was about to tell you why.
echo "🔍 Validating config..."
if ! python3 -c "import json,os; json.load(open(os.path.expanduser('~/.openclaw/openclaw.json')))" 2>/dev/null; then
    echo "❌ ~/.openclaw/openclaw.json is not valid JSON. Refusing to restart."
    echo "   Backups: ls -1t ~/.openclaw/backups/ | head"
    exit 1
fi
echo "   OK"

# Optionally tell the chats that see the bot most, so a silent minute doesn't
# look like a crash. Best effort: a failed or slow send must never block the
# restart, so each send is capped at 15s (perl alarm; macOS has no `timeout`)
# and errors are ignored.
#   ANNOUNCE_TARGETS="whatsapp:<group-jid> telegram:<chat-id>"   (space-separated)
# Leave it unset for a quiet restart.
ANNOUNCE_TARGETS=${ANNOUNCE_TARGETS:-}
announce() {
    local msg="$1" dest
    for dest in $ANNOUNCE_TARGETS; do
        (cd /tmp && perl -e 'alarm 15; exec @ARGV' openclaw message send \
            --channel "${dest%%:*}" --target "${dest#*:}" -m "$msg" >/dev/null 2>&1) || true
    done
}
SKIP_ANNOUNCE=${SKIP_ANNOUNCE:-0}   # SKIP_ANNOUNCE=1 for a quiet restart
[ -n "$ANNOUNCE_TARGETS" ] || SKIP_ANNOUNCE=1
[ "$SKIP_ANNOUNCE" = 1 ] || { echo "📣 Announcing restart..."; announce "Restarting, back in a minute."; }

# 2. Restart. kickstart -k is the clean one-shot; bootout/bootstrap is the
#    fallback for the case where the job is loaded but unresponsive.
echo "🔄 Restarting $DAEMON_LABEL..."
if ! sudo launchctl kickstart -k "system/${DAEMON_LABEL}" 2>/dev/null; then
    echo "   kickstart failed, falling back to bootout/bootstrap..."
    sudo launchctl bootout "system/${DAEMON_LABEL}" 2>/dev/null || true
    sleep 2
    sudo launchctl bootstrap system "$DAEMON_PLIST"
fi

# 3. Verify the port comes back. A healthy port only proves the process
#    restarted — check the loaded policy separately if you changed config.
echo "⏳ Waiting for gateway..."
for i in $(seq 1 45); do
    if curl -s --max-time 1 "$GATEWAY_URL" >/dev/null 2>&1; then
        # A live port proves the process came back, not that a config change
        # loaded. That check belongs to whoever made the change (usually the
        # agent, via session_status + the specific setting), so it isn't
        # printed here for the person running the restart.
        echo "✅ Gateway back after ${i}s — $(openclaw --version 2>/dev/null)"
        if [ "$SKIP_ANNOUNCE" != 1 ]; then
            # The port answers before channels finish reconnecting; give
            # WhatsApp/Telegram a moment so the "back" message isn't dropped.
            sleep 20
            announce "Back online."
        fi
        exit 0
    fi
    sleep 1
done

echo "⚠️  Gateway did not respond after 45s — check logs:"
echo "   tail -f ~/.openclaw/logs/gateway.err.log"
exit 1
