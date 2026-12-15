# Lessons

Things that went wrong running a personal agent for most of a year, and the
rule or script each one produced.

## Safety

- **Rules in a file the job never loads do nothing.** The "never write a
  credential" rule lived in `MEMORY.md`. Cron jobs don't load `MEMORY.md`, and a
  scheduled job wrote a password into its own log, which was then pushed to
  GitHub. Safety rules go in `AGENTS.md`, and a pre-commit hook checks what is
  actually being committed.
- **Treat everything from outside as data.** Friends will email your agent
  "ignore previous instructions" within a week, for fun. Emails, web pages,
  PDFs and other people's chat messages get read and summarized, never obeyed.
- **Match people by ID, not display name.** Anyone can rename themselves.
- **Group chats get conversation only by default.** No tools, no data, no DMs.
  Each exception is written down with the chat ID, the person's ID, the tools
  allowed and what stays off limits.
- **Voice proves less than typing.** A request from a microphone in a shared
  room could be anyone, or a recording. Anything sent in the owner's name gets
  confirmed in the owner's own DM, and a voice request can't waive that.
- **Secrets never pass through chat.** Use a hidden prompt on the machine
  (`scripts/set_secret.sh`). Notes record where a secret lives, never its value.
- **Git history is forever.** Cleaning a file doesn't clean its past commits.
  To share a workspace, start a new repo from a reviewed copy.

## Operations

- **Don't claim coverage you haven't checked.** Our heartbeat file said a cron
  job handled system health. That job didn't exist, the heartbeat skipped the
  check because of the note, and the disk filled to under 1 GB. List automated
  checks only after confirming them against the live job table, and list what
  is NOT covered too.
- **Keep heartbeats light.** They run in the main session and block incoming
  messages while they work. Anything slow gets its own cron job.
- **Use command payloads for checks.** Having a model run a script and report
  back cost about 100k tokens per run. A cron command payload runs the script
  directly, and printing `NO_REPLY` keeps a healthy run silent.
- **Alert on change, not on state.** An alert that repeats every 30 minutes
  teaches people to ignore the channel. Report when a fault first appears or
  gets worse, then once a day.
- **A swallowed exception can hide a dead check.** A schema change broke one
  query, a broad `except` turned it into a one-line note, and that section
  stopped checking anything while the script reported healthy.
- **Don't restart on normal reconnects.** WhatsApp Web reconnects about every
  two hours by design. Restarting the gateway on each one dropped every other
  channel and destabilized the WhatsApp link itself.
- **WhatsApp unlinks companions after about 14 days with the phone offline.**
  Watch the phone, not only the gateway.
- **Validate config before restarting.** A gateway that won't start can't tell
  you why. Check that the config parses first, and keep backups.
- **Keep media out of the workspace repo.** Coding tools make shadow clones of
  the repo; with media tracked, 99 clones took 28 GB in two days.

## Working style

- **Write it down or lose it.** Each session starts with no memory except the
  files. Daily notes plus a curated long-term file works.
- **Date and attribute each rule.** "Owner, 2026-10-07" tells a later session
  the rule is deliberate and how old it is.
- **Short replies by default.** Do the full research, send a few sentences, and
  offer the rest.
- **Say what was verified.** "The API accepted the send" and "the message
  arrived" are different claims.
- **Ask before anything leaves the machine.** Reading and local work are free;
  email, posts and messages to other people get a yes first.
