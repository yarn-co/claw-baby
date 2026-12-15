#!/bin/bash
# Tailscale watchdog: keeps a headless Mac on the tailnet unattended.
#
# Why this exists: with the standalone (macsys) Tailscale build, the network
# extension starts at boot as root and keeps running, but the *connected*
# state does not always survive. After one reboot our backend came up
# "Stopped" with credentials still intact. Quitting the GUI app (which
# happens on logout / user switch) flips WantRunning off, and nothing turns it
# back on. Result: no remote access until someone walks over to the machine.
#
# A boot-only job would not be enough, because the logout case happens mid-run.
# So this polls and re-ups whenever the backend is not Running.
#
# Idempotent and quiet: if Tailscale is already up it does nothing and prints
# nothing, so it is safe on a short interval.

TS="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
# Set TS_HOSTNAME if you run tailscale with a custom --hostname; `tailscale up`
# refuses to run unless every non-default flag in effect is mentioned again.
HOSTNAME_FLAG=${TS_HOSTNAME:+--hostname=$TS_HOSTNAME}
LOG="$HOME/.openclaw/logs/tailscale-watchdog.log"

log() { echo "$(date '+%Y-%m-%dT%H:%M:%S%z') $*" >> "$LOG"; }

[ -x "$TS" ] || { log "ERROR: $TS not found"; exit 1; }

STATE=$("$TS" status --json 2>/dev/null | python3 -c "import json,sys; print(json.load(sys.stdin).get('BackendState','unknown'))" 2>/dev/null)

case "$STATE" in
  Running)
    exit 0
    ;;
  NeedsLogin|NoState)
    # Credentials are gone. `tailscale up` would need an interactive browser
    # login, which cannot happen unattended. Log loudly and stop rather than
    # spin every interval.
    log "NEEDS ATTENTION: backend state=$STATE — reauthentication required, cannot fix unattended"
    exit 1
    ;;
  *)
    log "backend state=$STATE — bringing tailscale up"
    # Re-state --hostname: `tailscale up` refuses to run unless every non-default
    # flag currently in effect is mentioned again. Do NOT use --reset here; that
    # would silently discard settings instead of preserving them.
    if OUT=$("$TS" up --timeout=30s $HOSTNAME_FLAG 2>&1); then
        sleep 2
        NEW=$("$TS" status --json 2>/dev/null | python3 -c "import json,sys; print(json.load(sys.stdin).get('BackendState','unknown'))" 2>/dev/null)
        log "result: state=$NEW"
        [ "$NEW" = "Running" ] || log "WARNING: up succeeded but state is $NEW"
    else
        log "ERROR: tailscale up failed: $OUT"
        exit 1
    fi
    ;;
esac
