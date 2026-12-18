---
name: new-claw
description: Start a new OpenClaw agent workspace from the claw-baby starter (github.com/yarn-co/claw-baby), for the owner, for a second agent on this gateway, or to help someone else set theirs up. Use when asked to start, spin up, bootstrap or hand someone a new claw, agent or workspace.
---

# new-claw

Sets up a fresh agent workspace from the claw-baby starter. The starter gives
the rule files, a neutral personality and the ops scripts. This skill is the
order to do things in and the mistakes to avoid.

## Hard rules

- **Never seed a new claw from an existing workspace.** Not `memory/`, not
  `MEMORY.md`, not `USER.md`, not `.env`, not `openclaw.json`. A new claw starts
  from the starter and from what its own owner tells it. If something from an
  existing workspace is worth sharing, add a cleaned copy to claw-baby first.
- **No secrets through chat.** Tokens go in with `scripts/set_secret.sh NAME`
  (hidden prompt) on the target machine, typed by the person who owns them.
- **Changing a gateway (adding an agent, channels, cron jobs) needs the
  gateway owner's yes.** So does creating or publishing any repo.
- Anything the new owner says about themselves goes into their workspace only.

## 1. Work out which case this is

Ask if it isn't clear:

- **A. Someone else's machine.** You can't reach it. Your output is
  instructions and answers, and step 2 onward is theirs to run.
- **B. A second agent on this gateway.** Separate workspace, same gateway.
- **C. A brand-new install on a machine you can reach.**

## 2. Get OpenClaw running (cases A and C)

On a fresh Mac the whole of steps 2 and 3 is one line, which the owner pastes
into Terminal themselves:

```sh
curl -fsSL https://raw.githubusercontent.com/yarn-co/claw-baby/main/install.sh | bash
```

Otherwise follow the current docs, don't work from memory:
<https://docs.openclaw.ai>. The setup wizard is `openclaw onboard`. Stop here until the gateway answers and
one chat channel works.

## 3. Create the workspace

```sh
# A / C: the default workspace
git clone https://github.com/yarn-co/claw-baby.git ~/.openclaw/workspace

# B: a second agent with its own workspace
git clone https://github.com/yarn-co/claw-baby.git ~/.openclaw/workspace-<name>
openclaw agents add <name> --workspace ~/.openclaw/workspace-<name>
```

If the target folder already has files, do not overwrite it. Clone elsewhere
and copy over only the files that are missing, asking about each conflict.

Then, inside the new workspace:

```sh
rm -rf .git && git init                      # its own history, not the starter's
git config core.hooksPath scripts/git-hooks  # secrets hook on
```

If the owner wants a remote, it must be a **private** repo.

## 4. Fill in the placeholders

If the installer was used, `BOOTSTRAP.md` already holds these steps and the new
agent runs them in its first chat; `docs/first-run.md` is the same list.
Interview the owner; don't guess. `grep -rnE '<[A-Za-z][^<>]*>' *.md | grep -vE '<https?:'` lists what's left.

1. `USER.md`: name, what to call them, timezone
2. `AGENTS.md`: their account IDs on each channel (IDs, not display names),
   any other authorized people and their limits, quiet hours (the plain
   sentence under `## Heartbeats`, not a config field)
3. `IDENTITY.md` and `SOUL.md`: name and voice. Offer two or three directions
   and let them pick. Keep the length and banned-habits sections.
4. `HEARTBEAT.md`: leave the cron list empty until step 5 is done

## 5. Schedule the basics

Add jobs with `openclaw automations add` (check `--help` for the current
flags). Start with the two command-payload jobs in `docs/cron-jobs.md`: system
health and disk cleanup. Read each script first and fix paths for the machine.
Add agent-turn jobs like the morning brief only when the owner asks for them.
Then list what you scheduled in `HEARTBEAT.md`.

## 6. Verify, then report

- `bash -n scripts/*.sh` passes and `scripts/health_check.sh` prints `NO_REPLY` or a real alert
- A test commit containing a made-up credential line (an uppercase name ending in `_TOKEN`, an equals sign, then a dozen random characters) is blocked by the hook; remove the line after
- The owner sends a message on their channel and gets a reply in the new voice
- A message from a non-owner account in a group gets conversation only

Report what was set up, what was skipped and what still needs the owner
(tokens, channel logins, a private remote). Point them at `docs/LESSONS.md`.
