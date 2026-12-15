#!/bin/bash
# System health check — runs as a cron COMMAND payload (no model turn, no tokens).
#
# Why this exists: on 2026-09-15 the disk filled to 677MB and nothing noticed.
# MEMORY.md and HEARTBEAT.md both claimed a "system health every 30m" cron job
# covering gateway/WhatsApp/disk/Discord. That job did not exist — heartbeat was
# skipping those checks because it believed cron had them, and cron didn't.
#
# Design notes:
#   COMMAND PAYLOAD, not agentTurn. The previous pattern spent ~100k tokens per
#   run to have a model run a script and report back. Cron command payloads run
#   the script directly on the Gateway host. Printing only NO_REPLY triggers
#   cron's silent-token suppression, so a healthy run costs nothing and says
#   nothing.
#
#   BASELINE TRACKING. Some faults are real but permanently stale (e.g. 14
#   outbound deliveries that failed back in March). Alerting on those every
#   30 minutes trains you to ignore the alert. Those are recorded to a state
#   file and only re-reported when the number GROWS.
#
#   ONE probe call. `openclaw status --deep --json` covers gateway, channels,
#   plugins, event loop and delivery queues in ~3s. Everything else is shell.
#
# Exit 0 always (a non-zero exit makes cron record an error and alert
# separately); problems are communicated through stdout instead.

set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

DISK_ALERT_GB=${DISK_ALERT_GB:-15}
STATE=${STATE:-$HOME/.openclaw/workspace/memory/health-state.json}
PROBE=$(mktemp -t hc)
trap 'rm -f "$PROBE"' EXIT

# --- gateway probe (the one expensive call) ---------------------------------
if ! openclaw status --deep --json --timeout 8000 >"$PROBE" 2>/dev/null || [ ! -s "$PROBE" ]; then
  echo "HEALTH ALERT $(date '+%H:%M')"
  echo "openclaw status failed or returned nothing — the Gateway may be down."
  echo "launchd: $(launchctl list ai.openclaw.gateway 2>/dev/null | grep -c PID | sed 's/1/loaded/;s/0/NOT LOADED/')"
  exit 0
fi

DISK_GB=$(df -g /System/Volumes/Data | awk 'NR==2{print $4}')

# --- WhatsApp phone (optional: an Android phone on USB) ---------------------
# WhatsApp unlinks every companion device once the phone has been offline for
# ~14 days. That logged our gateway out once (device_removed): the phone had
# dropped off Wi-Fi and nothing was watching it. If the phone that owns the
# WhatsApp account is plugged into this box, set PHONE_SERIAL (from
# `adb devices`) and this asks the phone itself whether Android currently has
# a validated internet link. Leave PHONE_SERIAL unset to skip the check.
PHONE_SERIAL=${PHONE_SERIAL:-}
ADB=${ADB:-adb}
phone_check() {
  [ -n "$PHONE_SERIAL" ] || { echo "skip"; return; }
  command -v "$ADB" >/dev/null 2>&1 || { echo "skip"; return; }
  local state conn net
  state=$(perl -e 'alarm 15; exec @ARGV' "$ADB" devices 2>/dev/null | awk -v s="$PHONE_SERIAL" '$1==s{print $2}')
  if [ "$state" != "device" ]; then
    echo "not reachable over adb (state: ${state:-missing}); unplugged, powered off, or USB debugging revoked"; return
  fi
  conn=$(perl -e 'alarm 20; exec @ARGV' "$ADB" -s "$PHONE_SERIAL" shell dumpsys connectivity 2>/dev/null | tr -d '\r')
  if [ -z "$conn" ]; then echo "adb shell returned nothing"; return; fi
  net=$(printf '%s\n' "$conn" | sed -n 's/^Active default network: //p' | head -1)
  if [ -z "$net" ] || [ "$net" = "none" ]; then
    echo "no active network (Wi-Fi off or out of range)"; return
  fi
  if ! printf '%s\n' "$conn" | grep -F "NetworkAgentInfo{network{$net}" | grep -q 'IS_VALIDATED'; then
    echo "on a network but Android reports no working internet"; return
  fi
  echo "ok"
}
PHONE=$(phone_check)
# One retry so a Wi-Fi blip in the same second as the check does not page anyone.
if [ "$PHONE" != "ok" ] && [ "$PHONE" != "skip" ]; then sleep "${PHONE_RETRY_S:-20}"; PHONE=$(phone_check); fi

python3 - "$PROBE" "$STATE" "$DISK_GB" "$DISK_ALERT_GB" "$PHONE" <<'PY'
import json, os, sys, time, sqlite3

probe, statef, disk_gb, disk_alert = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
phone = sys.argv[5] if len(sys.argv) > 5 else "skip"
d = json.load(open(probe))
h = d.get("health") or {}
alerts, notes = [], []

# baseline state for conditions that are real but stale
try:
    st = json.load(open(statef))
except Exception:
    st = {}
new_st = {}
now_s = time.time()
REMIND_S = 24 * 3600          # re-surface an unchanged fault once a day

def sticky(key, value, alerted):
    """True if a persistent condition is worth printing again.

    Alert when it first appears or gets worse; then go quiet. An unchanged
    fault is re-surfaced once a day so it cannot be forgotten entirely, but
    never every 30 minutes -- a repeating identical alert is how you teach
    someone to ignore the channel. `alerted` is the caller's record of what
    was last reported, as {"v": value, "t": epoch_seconds}.
    """
    if alerted is None:
        return True
    if value > alerted.get("v", 0):
        return True
    return (now_s - alerted.get("t", 0)) > REMIND_S

# --- disk ---
if disk_gb < disk_alert:
    alerts.append(f"DISK: {disk_gb}GB free (threshold {disk_alert}GB)")

# --- WhatsApp phone offline ---
# Sticky: alert when it first goes offline or the reason changes, then once a
# day. Cleared as soon as the phone is back, so the next drop alerts again.
if phone in ("ok", "skip"):
    st.pop("phone", None)
else:
    prev = st.get("phone") if isinstance(st.get("phone"), dict) else None
    if (prev or {}).get("msg") != phone or sticky("phone", 1, prev):
        since = (prev or {}).get("since", now_s)
        days = (now_s - since) / 86400
        alerts.append(f"WHATSAPP PHONE offline {days:.1f}d: {phone}. "
                      "WhatsApp unlinks the gateway after ~14 days of this.")
        new_st["phone"] = {"v": 1, "t": now_s, "msg": phone, "since": since}

# --- gateway reachability ---
gw = d.get("gateway") or {}
if not gw.get("reachable"):
    alerts.append(f"GATEWAY unreachable: {gw.get('error') or 'no detail'}")
elif (gw.get("connectLatencyMs") or 0) > 2000:
    notes.append(f"gateway slow: {gw['connectLatencyMs']}ms")

# --- event loop / plugins ---
el = h.get("eventLoop") or {}
# Only a SUSTAINED degradation is worth a ping. 2026-10-02 07:30 alerted
# "EVENT LOOP degraded: cpu" because this check ran in the same minute as the
# Morning Brief turn, which briefly pegs the gateway's main thread; by 07:31 it
# was back to 0.8%. Require degradedSince to be at least 10 minutes old.
if el.get("degraded"):
    since = el.get("degradedSinceMs")
    # 2026-10-13: right after a restart degradedSinceMs came back as a small
    # non-epoch number and this read "degraded 29865405m". Only trust real
    # epoch-ms timestamps; anything else means "just started", i.e. 0.
    mins = (time.time() * 1000 - since) / 60000 if since and since > 1e12 else 0
    if mins >= 10:
        alerts.append(f"EVENT LOOP degraded {int(mins)}m: "
                      f"{', '.join(el.get('reasons') or []) or 'no reason given'}")
perr = (h.get("plugins") or {}).get("errors") or []
if perr:
    alerts.append(f"PLUGIN errors: {perr}")

# --- channels: enabled+configured but not connected ---
for name, c in sorted((h.get("channels") or {}).items()):
    if not isinstance(c, dict) or not c.get("enabled") or not c.get("configured"):
        continue
    if not c.get("connected"):
        why = c.get("lastError") or "not connected"
        alerts.append(f"CHANNEL {name}: {why}")
    elif c.get("lastError"):
        notes.append(f"{name} last error: {str(c['lastError'])[:80]}")
    ra = c.get("reconnectAttempts") or 0
    if ra > 3:
        notes.append(f"{name} reconnect attempts: {ra}")

# --- delivery queues: only alert on GROWTH past the recorded baseline ---
for q in (h.get("deliveryQueues") or {}).get("failed") or []:
    qn, cnt = q.get("queueName", "?"), q.get("count", 0)
    key = f"queue:{qn}"
    new_st[key] = cnt
    base = st.get(key)
    if base is None:
        notes.append(f"queue {qn}: {cnt} failed (baseline recorded, will report growth only)")
    elif cnt > base:
        # Name the failures, don't just count them. A bare "14 -> 15" sends you
        # digging through the queue table by hand to find out what broke; the
        # channel, target and error are sitting right there.
        detail = []
        try:
            con = sqlite3.connect("file:" + os.path.expanduser(
                "~/.openclaw/state/openclaw.sqlite") + "?mode=ro", uri=True)
            for ch, tgt, err, ts in con.execute(
                    "select channel, target, last_error, failed_at from "
                    "delivery_queue_entries where queue_name=? "
                    "order by failed_at desc limit ?", (qn, cnt - base)):
                when = time.strftime('%m-%d %H:%M', time.localtime((ts or 0) / 1000))
                detail.append(f"      {when} {ch} -> {str(tgt)[:28]}: "
                              f"{str(err or '').strip().splitlines()[0][:70]}")
            con.close()
        except Exception as e:
            detail.append(f"      (could not read queue detail: {e})")
        alerts.append(f"QUEUE {qn}: failed deliveries grew {base} -> {cnt}\n"
                      + "\n".join(detail))

# --- cron jobs: wedged or erroring ---
try:
    con = sqlite3.connect("file:" + os.path.expanduser("~/.openclaw/state/openclaw.sqlite") + "?mode=ro", uri=True)
    now = time.time() * 1000
    # 2026-09-29: these were real columns until a schema change moved them into
    # a state_json blob with camelCase keys. The old query raised
    # "no such column: last_run_status", which the outer except swallowed into a
    # one-line note — so the whole cron section silently stopped checking
    # anything while the script kept reporting itself healthy. Read the JSON.
    for name, enabled, status, errs, nxt in con.execute(
        "select name, enabled,"
        " json_extract(state_json, '$.lastRunStatus'),"
        " json_extract(state_json, '$.consecutiveErrors'),"
        " json_extract(state_json, '$.nextRunAtMs')"
        " from cron_jobs"):
        if not enabled:
            continue
        # These two were the only checks in the file without baseline
        # tracking, and that once sent the same '<job>: 2 consecutive
        # failures' line every 30 minutes for five hours.
        # The count cannot change until the job's next scheduled run, so
        # re-reading it more often says nothing new.
        errs = errs or 0
        ekey = f"cron_errs:{name}"
        if errs >= 2:
            prev = st.get(ekey)
            if sticky(ekey, errs, prev):
                since = ""
                if prev and errs == prev.get("v"):
                    since = " — unchanged, still failing"
                alerts.append(
                    f"CRON '{name}': {errs} consecutive failures ({status}){since}")
                new_st[ekey] = {"v": errs, "t": now_s}
            else:
                new_st[ekey] = prev
        else:
            st.pop(ekey, None)          # recovered: forget the baseline
        # a job whose next run is more than 2h in the past is not being scheduled
        if nxt and (now - nxt) > 2 * 3600 * 1000:
            hrs = int((now - nxt) / 3600000)
            okey = f"cron_overdue:{name}"
            prev = st.get(okey)
            # back off: 2h, 4h, 8h... a wedged scheduler does not need telling
            # every half hour, but it must not go silent either
            if prev is None or hrs >= prev.get("v", 0) * 2:
                alerts.append(
                    f"CRON '{name}': overdue {hrs}h — scheduler may be wedged")
                new_st[okey] = {"v": max(hrs, 2), "t": now_s}
            else:
                new_st[okey] = prev
        else:
            st.pop(f"cron_overdue:{name}", None)
    con.close()
except Exception as e:
    notes.append(f"cron table unreadable: {e}")

# persist baselines (merge, don't clobber unrelated keys)
st.update(new_st)
try:
    os.makedirs(os.path.dirname(statef), exist_ok=True)
    json.dump(st, open(statef, "w"), indent=2)
except Exception:
    pass

if alerts:
    print(f"HEALTH ALERT {time.strftime('%H:%M')} — {len(alerts)} issue(s)")
    for a in alerts:
        print(f"  - {a}")
    if notes:
        print("context:")
        for n in notes:
            print(f"  . {n}")
    print(f"disk {disk_gb}GB free")
else:
    print("NO_REPLY")
PY
