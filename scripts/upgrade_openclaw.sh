#!/bin/bash
# OpenClaw Upgrade Script — LaunchDaemon + npm edition
# Usage: ./upgrade_openclaw.sh
set -e

DAEMON_PLIST="/Library/LaunchDaemons/ai.openclaw.gateway.plist"
AGENT_PLIST="$HOME/Library/LaunchAgents/ai.openclaw.gateway.plist"
OPENCLAW_NPM_ROOT="/opt/homebrew/lib/node_modules/openclaw"
CONTROL_UI_ROOT="$OPENCLAW_NPM_ROOT/dist/control-ui"
BACKUP_DIR="$HOME/.openclaw/backups/$(date +%Y%m%d_%H%M%S)"
export PATH="/opt/homebrew/bin:$PATH"

if [ "$EUID" -eq 0 ]; then
    echo "❌ Do not run as root. Run as your normal user (sudo is used internally)."
    exit 1
fi

echo "🚀 Starting OpenClaw upgrade..."

# 1. Backup
echo "📦 Backing up configuration..."
mkdir -p "$BACKUP_DIR"
cp "$HOME/.openclaw/openclaw.json" "$BACKUP_DIR/" 2>/dev/null || true
cp -r "$HOME/.openclaw/workspace/.openclaw/extensions" "$BACKUP_DIR/" 2>/dev/null || true
# Cron jobs (and their run history) live in the shared SQLite state DB, not in
# openclaw.json. Without this the backup restores config but loses every
# scheduled job. Use the sqlite backup API rather than cp so an in-flight WAL
# write can't produce a torn copy.
sqlite3 "$HOME/.openclaw/state/openclaw.sqlite" ".backup '$BACKUP_DIR/openclaw.sqlite'" 2>/dev/null \
  || cp "$HOME/.openclaw/state/openclaw.sqlite" "$BACKUP_DIR/" 2>/dev/null || true
echo "   Saved to $BACKUP_DIR"

# 2. Stop daemon
if sudo launchctl print system/ai.openclaw.gateway &>/dev/null; then
    echo "🛑 Stopping LaunchDaemon..."
    sudo launchctl bootout system/ai.openclaw.gateway
    sleep 2
fi

# 3. Upgrade via openclaw update (npm-managed; brew uninstalled to avoid symlink conflict)
echo "⬆️  Running openclaw update..."
openclaw update --no-restart --yes || true

# 4. Post-install bundled plugins
POSTINSTALL=$(find "$OPENCLAW_NPM_ROOT" -name postinstall-bundled-plugins.mjs | sort | tail -n 1)
if [ -f "$POSTINSTALL" ]; then
    echo "⚙️  Running postinstall..."
    node "$POSTINSTALL"
else
    echo "⚠️  No postinstall script found, skipping."
fi

# 5. Ensure gateway.controlUi.root is set — auto-detection fails through su -m wrapper
if [ -d "$CONTROL_UI_ROOT" ]; then
    openclaw config set gateway.controlUi.root "$CONTROL_UI_ROOT" 2>/dev/null || true
else
    echo "⚠️  Control UI directory not found at $CONTROL_UI_ROOT"
fi

# 6. Refresh wrapper
WRAPPER_SRC="$HOME/openclaw-gateway-wrapper.sh"
if [ -f "$WRAPPER_SRC" ]; then
    sudo cp "$WRAPPER_SRC" /usr/local/bin/openclaw-gateway
    sudo chmod 755 /usr/local/bin/openclaw-gateway
fi

# 7. Disable LaunchAgent if openclaw update regenerated it; daemon takes precedence
if [ -f "$AGENT_PLIST" ]; then
    echo "🚫 Disabling LaunchAgent (daemon takes precedence)..."
    launchctl bootout "gui/$(id -u)/ai.openclaw.gateway" 2>/dev/null || true
    mv "$AGENT_PLIST" "${AGENT_PLIST}.disabled"
fi

# 8. Start daemon
if [ ! -f "$DAEMON_PLIST" ]; then
    echo "❌ Daemon plist not found at $DAEMON_PLIST"
    echo "   The LaunchDaemon was not installed. See setup notes."
    exit 1
fi

echo "🟢 Starting LaunchDaemon..."
sudo launchctl bootstrap system "$DAEMON_PLIST"

# 9. Verify — wait for gateway to respond on port 18789
echo "⏳ Waiting for gateway..."
for i in $(seq 1 45); do
    if curl -s --max-time 1 http://127.0.0.1:18789/ >/dev/null 2>&1; then
        echo "✅ Upgrade complete! $(openclaw --version)"
        exit 0
    fi
    sleep 1
done

echo "⚠️  Gateway did not respond after 45s — check logs:"
echo "   tail -f ~/.openclaw/logs/gateway.err.log"
