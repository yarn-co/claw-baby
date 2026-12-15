# claw-baby: an OpenClaw workspace starter

A starting workspace for a personal [OpenClaw](https://github.com/openclaw/openclaw)
agent: the rule files, a neutral personality, and the ops scripts that kept one
long-running agent alive on a Mac mini for most of a year.

## Quick start

On a new Mac, paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/yarn-co/claw-baby/main/install.sh | bash
```

It walks through six steps, asks before each one, and lets you skip any of
them (Enter = yes, `n` = skip, `q` = stop):

1. Copies this starter into `~/.openclaw/workspace`
2. Asks your name, your agent's name and a starting personality
3. Starts a local git history with the secrets hook on. A brand-new Mac has no
   git yet, so there this step runs right after step 4, which brings it
4. Installs OpenClaw with the official installer from openclaw.ai
5. Runs OpenClaw's normal setup wizard: connect a model, then a chat app
6. Turns on OpenClaw's `coding-agent` skill, which ships switched off and shows
   as "blocked" until it is enabled. It also needs a coding CLI (`claude`,
   `codex` or `opencode`) installed and signed in

It never overwrites an existing file and runs nothing as root.
[Read the script](install.sh) first if you like. To skip steps up front:

```sh
curl -fsSL https://raw.githubusercontent.com/yarn-co/claw-baby/main/install.sh | bash -s -- --skip-git --skip-onboard
```

Flags: `--yes`, `--skip-starter`, `--skip-questions`, `--skip-git`,
`--skip-openclaw`, `--skip-onboard`, `--skip-coding-agent`.

Then say hi to your agent. Its first chat runs OpenClaw's usual welcome (name,
vibe, avatar, recommendations) and then the starter's own steps from
[docs/first-run.md](docs/first-run.md): your account IDs, who else may give it
orders, quiet hours and the health-check jobs.

Prefer to do it by hand? Install OpenClaw from <https://docs.openclaw.ai>, then:

```sh
git clone https://github.com/yarn-co/claw-baby.git ~/.openclaw/workspace
cd ~/.openclaw/workspace && rm -rf .git && git init
git config core.hooksPath scripts/git-hooks     # turn on the secrets hook
```

Then ask your agent to "follow docs/first-run.md".

If you push your workspace anywhere, make that repo private. Your agent will
write notes about you into it every day.

## What's here

| File | What it does |
| --- | --- |
| `AGENTS.md` | The rulebook: session routine, memory layout, prompt-injection and credential rules, who may ask for what |
| `SOUL.md` | Personality and writing style, including a list of chatbot habits to avoid |
| `USER.md`, `IDENTITY.md`, `MEMORY.md` | Templates |
| `HEARTBEAT.md` | Checklist for the periodic heartbeat turn |
| `docs/LESSONS.md` | What went wrong for us and what we changed |
| `docs/first-run.md` | What the agent does in its first chat to finish the setup |
| `docs/cron-jobs.md` | Scheduled jobs worth having, with example prompts |
| `skills/new-claw/` | A skill your agent can follow to set up another workspace from this starter |

| Script | What it does |
| --- | --- |
| `scripts/health_check.sh` | Disk, gateway, channels, plugins, delivery queue and cron health in one run. Silent when healthy |
| `scripts/disk_cleanup.sh` | Prunes Claude Code's snapshot clones in `/tmp` and reports low disk |
| `scripts/git-hooks/pre-commit` | Blocks commits that contain a credential, by live value and by shape |
| `scripts/set_secret.sh` | Adds a secret through a hidden prompt, so it never passes through chat |
| `scripts/export_config_template.py` | Writes a redacted copy of `openclaw.json` you can keep in git |
| `scripts/restart_gateway.sh`, `scripts/upgrade_openclaw.sh` | For gateways run as a macOS system LaunchDaemon |
| `scripts/whatsapp_watchdog.sh` | Restarts only on sustained WhatsApp downtime, never on normal reconnects |
| `scripts/tailscale_watchdog.sh` | Brings Tailscale back up on a headless Mac |
| `scripts/x_fetch.py` | Reads an X/Twitter post from a link, no API key |
| `scripts/trello.py` | Small Trello CLI |

## Assumptions

The scripts were written for macOS on Apple Silicon with Homebrew in
`/opt/homebrew` and OpenClaw state in `~/.openclaw`. `health_check.sh` and
`upgrade_openclaw.sh` read OpenClaw's SQLite state and CLI JSON output, whose
shape changes between versions. Read a script before you schedule it, and
expect to adjust it.

No warranty. These are working notes from one setup, shared as a head start.
