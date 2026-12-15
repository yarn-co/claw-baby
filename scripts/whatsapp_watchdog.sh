#!/bin/bash
# WhatsApp connection health watchdog (health-gated).
#
# Replaces the previous version that counted "status 499/428" flap lines in the
# log and restarted the WHOLE gateway whenever 2 appeared in 15 minutes.
#
# Why that was wrong: WhatsApp Web does a normal server-driven reconnect roughly
# every 2 hours (status 428 "Connection Terminated" / 499). Those self-heal in
# ~2s via the built-in reconnect (Baileys retries 12x with backoff). Counting
# them as failures meant a full `gateway restart` several times a day, which
# dropped Telegram/Discord/Slack too and forced cold WhatsApp relinks — the cold
# relinks are what actually destabilized the account (and likely wiped creds).
#
# New policy: trust the gateway's own channel status, not log scraping. Do
# nothing for transient flaps. Escalate ONLY on sustained, real downtime, and
# even then prefer to let the built-in reconnect work. A gateway restart is the
# last resort (no channel-scoped restart is exposed by the CLI) and is done
# gracefully so in-flight work drains first.

set -uo pipefail

STATE="$HOME/.openclaw/workspace/memory/whatsapp-watchdog-state.json"
DAILY_LOG="$HOME/.openclaw/workspace/memory/$(date '+%Y-%m-%d').md"
OPENCLAW=/opt/homebrew/bin/openclaw
NOW=$(date +%s)

# Tunables
SELF_HEAL_GRACE=600   # if last connected within this many seconds, assume it's
                      # mid-self-heal and do nothing
MIN_RESTART_GAP=1800  # never restart more than once per this many seconds

log() { echo "$(date -Iseconds) $*"; }

STATUS_JSON=$("$OPENCLAW" channels status --json 2>/dev/null)
if [ -z "$STATUS_JSON" ]; then
  # Gateway not answering. The LaunchDaemon's KeepAlive owns the gateway
  # process lifecycle — not this watchdog. Don't pile on.
  log "Could not read channel status (gateway down or starting?). Deferring to launchd KeepAlive."
  exit 0
fi

# Pull authoritative WhatsApp state. One space-separated line: connected loggedOut linked lastConnectedMs health
read -r CONNECTED LOGGED_OUT LINKED LAST_CONN_MS HEALTH <<EOF
$(printf '%s' "$STATUS_JSON" | python3 -c "
import sys, json
d = json.load(sys.stdin)
w = d.get('channels', {}).get('whatsapp', {})
ld = w.get('lastDisconnect') or {}
# 'linked' is false when creds are missing/wiped (statusState 'not-linked').
# Treat statusState as the tiebreaker in case 'linked' is absent in older builds.
linked = w.get('linked')
if linked is None:
    linked = w.get('statusState') not in ('not-linked', 'unconfigured', None)
print(
    str(w.get('connected', False)).lower(),
    str(ld.get('loggedOut', False)).lower(),
    str(bool(linked)).lower(),
    int(w.get('lastConnectedAt') or 0),
    w.get('healthState', 'unknown'),
)
" 2>/dev/null)
EOF

# Defensive: if parsing failed, bail rather than act blind.
if [ -z "${CONNECTED:-}" ]; then
  log "Could not parse WhatsApp status from JSON. No action."
  exit 0
fi

# Case 1: connected -> healthy, nothing to do (the common case).
if [ "$CONNECTED" = "true" ]; then
  log "WhatsApp OK (connected, health=$HEALTH)."
  exit 0
fi

# Case 2: logged out OR not linked -> creds invalid/absent. A restart CANNOT fix
# this; it needs a human QR re-link. This also covers the "creds wiped" state
# (statusState 'not-linked', lastDisconnect null) that previously fell through to
# Case 3 and triggered a pointless full gateway restart every MIN_RESTART_GAP.
# Record it (at most once per 6h) and stop.
if [ "$LOGGED_OUT" = "true" ] || [ "$LINKED" = "false" ]; then
  log "WhatsApp needs RE-LINK (loggedOut=$LOGGED_OUT linked=$LINKED) — needs: openclaw channels login --channel whatsapp --account default. Restart can't relink; not restarting."
  LAST_NOTE=$(python3 -c "import json,os;p='$STATE';print(json.load(open(p)).get('lastLoggedOutNote',0) if os.path.exists(p) else 0)" 2>/dev/null || echo 0)
  if [ $((NOW - LAST_NOTE)) -ge 21600 ]; then
    {
      echo ""
      echo "## WhatsApp NEEDS RE-LINK ($(date '+%H:%M %Z'))"
      echo "- WhatsApp creds are invalid/absent (loggedOut=$LOGGED_OUT linked=$LINKED); needs a QR re-link: \`openclaw channels login --channel whatsapp --account default\`"
      echo "- Watchdog did NOT restart (a restart cannot re-link)."
    } >> "$DAILY_LOG"
    python3 -c "
import json, os
p='$STATE'; s={}
if os.path.exists(p):
    try: s=json.load(open(p))
    except: pass
s['lastLoggedOutNote']=$NOW
json.dump(s, open(p,'w'), indent=2)
" 2>/dev/null
  fi
  exit 0
fi

# Case 3: not connected, not logged out -> reconnecting. Decide transient vs sustained.
LAST_CONN_S=$(( LAST_CONN_MS / 1000 ))
if [ "$LAST_CONN_S" -gt 0 ]; then
  DOWN_FOR=$(( NOW - LAST_CONN_S ))
else
  DOWN_FOR=999999   # never connected this session -> treat as sustained
fi

if [ "$DOWN_FOR" -lt "$SELF_HEAL_GRACE" ]; then
  log "WhatsApp not connected but last connected ${DOWN_FOR}s ago (< ${SELF_HEAL_GRACE}s). Likely self-healing — waiting."
  exit 0
fi

# Sustained downtime. Rate-limit our own restarts.
LAST_RESTART=$(python3 -c "import json,os;p='$STATE';print(json.load(open(p)).get('lastRestart',0) if os.path.exists(p) else 0)" 2>/dev/null || echo 0)
if [ $((NOW - LAST_RESTART)) -lt "$MIN_RESTART_GAP" ]; then
  log "Sustained WhatsApp downtime (${DOWN_FOR}s) but last restart was $((NOW - LAST_RESTART))s ago (< ${MIN_RESTART_GAP}s). Skipping."
  exit 0
fi

log "Sustained WhatsApp downtime (${DOWN_FOR}s, health=$HEALTH). Graceful gateway restart (last resort)."
{
  echo ""
  echo "## WhatsApp Watchdog Restart ($(date '+%H:%M %Z'))"
  echo "- WhatsApp disconnected ${DOWN_FOR}s (health=$HEALTH), not logged out. Built-in reconnect did not recover."
  echo "- Action: graceful \`openclaw gateway restart --wait 30s\` (no channel-scoped restart exists)."
} >> "$DAILY_LOG"

"$OPENCLAW" gateway restart --wait 30s 2>&1

python3 -c "
import json, os
p='$STATE'; s={}
if os.path.exists(p):
    try: s=json.load(open(p))
    except: pass
s['lastRestart']=$NOW
s['totalRestarts']=s.get('totalRestarts',0)+1
s['lastReason']='sustained downtime ${DOWN_FOR}s'
json.dump(s, open(p,'w'), indent=2)
" 2>/dev/null

log "Restart requested; state updated."
