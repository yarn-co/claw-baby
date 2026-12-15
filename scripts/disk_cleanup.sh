#!/bin/bash
# Disk cleanup + low-space watchdog.
#
# Why this exists: on 2026-09-15 the Mac mini hit 677MB free and every shell
# command started failing with ENOSPC — including the ones needed to diagnose
# it. The culprit was /private/tmp/claude-<uid>/bash-edit-diff: Claude Code makes
# a shadow git clone of the workspace to diff files that Bash commands touch,
# and never cleans them up. 99 clones x ~350MB = 28GB in two days.
#
# They're fat because media/ and screenshots/ are tracked in git, so every
# snapshot re-copies them. repos/ is 3.4GB but gitignored, which is the only
# reason it wasn't worse.
#
# Policy, deliberately split:
#   AUTO-DELETE  the snapshot clones. Guaranteed disposable, guaranteed to
#                recur, regenerated on demand. Keeps the newest few so a live
#                session doesn't lose its diff base.
#   REPORT ONLY  everything else in /tmp. Those are one-off working dirs and
#                may be work in progress — deleting them on a timer is how you
#                lose someone's afternoon. The owner decides.
#
# Quiet when healthy: prints nothing unless space is low or a prune happened.
# That way the cron job only interrupts when there's something to say.

set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

KEEP=${KEEP:-5}              # snapshot clones to retain
ALERT_GB=${ALERT_GB:-20}     # alert when free space drops below this
STALE_DAYS=${STALE_DAYS:-7}  # /tmp entries older than this get reported
DIFFDIR="/private/tmp/claude-$(id -u)/bash-edit-diff"

free_gb() { df -g /System/Volumes/Data | awk 'NR==2{print $4}'; }

before=$(free_gb)
report=""
pruned=0

# --- auto-prune the snapshot clones -----------------------------------------
if [ -d "$DIFFDIR" ]; then
  total=$(ls -U "$DIFFDIR" 2>/dev/null | wc -l | tr -d ' ')
  if [ "$total" -gt "$KEEP" ]; then
    reclaimed=$(du -sm "$DIFFDIR" 2>/dev/null | cut -f1)
    # newest-first, skip the ones we keep, delete the rest
    (cd "$DIFFDIR" && ls -t | tail -n +$((KEEP + 1)) | while IFS= read -r d; do
      rm -rf -- "$d"
    done)
    now=$(du -sm "$DIFFDIR" 2>/dev/null | cut -f1)
    pruned=$(( reclaimed - now ))
    remaining=$(ls -U "$DIFFDIR" 2>/dev/null | wc -l | tr -d ' ')
    report+="Pruned $((total - remaining)) Claude Code snapshot clones, reclaimed ${pruned}MB.\n"
  fi
fi

# --- report-only: stale /tmp scratch ----------------------------------------
after=$(free_gb)
if [ "$after" -lt "$ALERT_GB" ]; then
  report+="LOW DISK: ${after}GB free on the Data volume (alert threshold ${ALERT_GB}GB).\n"
  report+="Largest /tmp entries untouched for ${STALE_DAYS}+ days — NOT deleted, your call:\n"
  while IFS= read -r p; do
    [ -e "$p" ] || continue
    sz=$(du -sm "$p" 2>/dev/null | cut -f1)
    [ "${sz:-0}" -ge 50 ] || continue
    report+="  $(printf '%6sMB  %s  (last modified %s)' "$sz" "$p" "$(stat -f '%Sm' -t '%b %d' "$p")")\n"
  done < <(find /private/tmp -maxdepth 1 -mindepth 1 -mtime +${STALE_DAYS} 2>/dev/null)
  report+="Also worth a look: ~/Library/Caches, and untracking media/ + screenshots/\n"
  report+="from the workspace repo would shrink every future snapshot clone.\n"
fi

if [ -n "$report" ]; then
  printf 'Disk cleanup — %s\n' "$(date '+%Y-%m-%d %H:%M')"
  printf "$report"
  printf 'Free space: %sGB -> %sGB\n' "$before" "$after"
else
  # cron command-payload silent token: suppresses the chat message entirely
  echo NO_REPLY
fi
