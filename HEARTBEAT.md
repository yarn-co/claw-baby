# HEARTBEAT.md

## Keep It Light
Heartbeats run in the main session. Never do heavy processing here: it blocks
the owner's messages. Heavy tasks belong in their own cron jobs. A heartbeat
should finish in a few seconds.

## Quick Checks Only
- Glance at `memory/heartbeat-state.json`: anything overdue that is NOT covered by cron?
- If the owner sent a message in the last hour that went unanswered, flag it
- Otherwise: HEARTBEAT_OK

## What's Handled by Cron (do not duplicate here)
List only jobs you have checked against the live job table, with the date you
checked. Do not add to this list from memory.

- **System Health**: every 30m, command payload, `scripts/health_check.sh`
- **Disk Cleanup**: every 6h, command payload, `scripts/disk_cleanup.sh`

## NOT covered by any cron job
Write these down too. A check that everyone believes is automated, and isn't,
is how a disk fills up unnoticed.
