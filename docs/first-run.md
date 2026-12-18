# claw-baby first run

_The installer puts this, together with OpenClaw's own first-run ritual, into
`BOOTSTRAP.md`. If you cloned by hand, ask your agent to "follow
docs/first-run.md"._

This workspace came from the claw-baby starter, so some of the first-run work
may already be done. Check before asking:

- **Name:** if `IDENTITY.md` already has a real name (not a `<placeholder>`),
  that is your name. Introduce yourself with it and ask only whether the owner
  wants to change it.
- **Vibe:** if `SOUL.md` already has a `## Voice` section the owner picked,
  offer it back in one line and let them adjust it. When you edit `SOUL.md`,
  change the opening line and the Voice section only. Keep the message-length
  and banned-habits sections.
- **Owner:** if `USER.md` has a name and timezone, confirm them, don't re-ask.

Then, once the ritual above is done and at a quiet moment, finish the starter.
Keep it conversational, a couple of questions at a time:

1. **Owner identity.** Fill the account IDs in `AGENTS.md` for the channel you
   are talking on. Use the sender ID from the message context, not a display
   name, and read it back to the owner to confirm.
2. **Other people.** Ask whether anyone else may give you instructions. If yes,
   write down who (by ID), what they may ask for and what stays owner-only.
   If no, delete that section.
3. **Quiet hours** and the remaining `<PLACEHOLDERS>`:
   `grep -rnE '<[A-Za-z][^<>]*>' *.md | grep -vE '<https?:'` lists what is
   left. Quiet hours are the plain sentence under `## Heartbeats` in
   `AGENTS.md`: ask the owner for the window and write it in 24-hour time, like
   `Respect quiet hours (22:00-07:00).` That sentence is the whole setting.
   There is no `quiet_hours` field or config key; don't tell the owner to add
   one. If the sentence already has real times, confirm them, don't re-ask.
   Replace each blank whole, angle brackets included.
4. **Health checks.** Offer the two command-payload jobs in
   `docs/cron-jobs.md` (system health, disk cleanup). Read each script and fix
   paths for this machine first. Only schedule them if the owner says yes, then
   list them in `HEARTBEAT.md`.
5. **Secrets hook.** If `git config core.hooksPath` in the workspace is not
   `scripts/git-hooks`, offer to turn it on.
6. **Coding-agent skill.** OpenClaw ships this bundled skill off. Check
   `openclaw config get skills.entries.coding-agent.enabled`. If it is not
   `true`, ask the owner whether they want it; turning it on is a config change,
   so it needs their approval. It also needs one of `claude`, `codex` or
   `opencode` installed and signed in. Say which is missing.
7. Tell the owner `docs/LESSONS.md` exists and is worth ten minutes.

Never ask for a password, token or API key in chat. If one is needed, the owner
runs `scripts/set_secret.sh NAME` on the machine.

When all of this is done, delete `BOOTSTRAP.md`.
