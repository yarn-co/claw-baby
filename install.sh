#!/usr/bin/env bash
# claw-baby installer: sets up an OpenClaw agent workspace from this starter,
# asks a few questions, then hands off to the official OpenClaw installer.
#
#   curl -fsSL https://raw.githubusercontent.com/yarn-co/claw-baby/main/install.sh | bash
#
# Safe to re-run: it never overwrites a file that already exists.
# Read it first if you like: it is short, and it runs nothing as root.
#
# Optional environment:
#   CLAW_WORKSPACE   target folder (default ~/.openclaw/workspace)
#   CLAW_OWNER, CLAW_NAME, CLAW_VIBE (1-4)   answer the questions up front
#   CLAW_SKIP_OPENCLAW=1   set up the workspace only
set -euo pipefail

main() {
  local REPO="yarn-co/claw-baby"
  local TARBALL="${CLAW_TARBALL:-https://github.com/$REPO/archive/refs/heads/main.tar.gz}"
  local WS="${CLAW_WORKSPACE:-$HOME/.openclaw/workspace}"
  local bold="" dim="" off=""
  if [ -t 1 ]; then bold=$'\033[1m'; dim=$'\033[2m'; off=$'\033[0m'; fi
  say()  { printf '%s\n' "$*"; }
  step() { printf '\n%s==>%s %s\n' "$bold" "$off" "$*"; }

  cat <<'ART'

      _                 _           _
  ___| | __ ___      __| |__   __ _| |__  _   _
 / __| |/ _` \ \ /\ / /| '_ \ / _` | '_ \| | | |
| (__| | (_| |\ V  V / | |_) | (_| | |_) | |_| |
 \___|_|\__,_| \_/\_/  |_.__/ \__,_|_.__/ \__, |
                                          |___/
  a starter workspace for your own OpenClaw agent

ART

  case "$(uname -s)" in
    Darwin) ;;
    Linux)  say "Note: the ops scripts were written for macOS. The rule files work anywhere." ;;
    *)      say "This installer supports macOS and Linux."; exit 1 ;;
  esac
  command -v curl >/dev/null || { say "curl is required."; exit 1; }
  command -v tar  >/dev/null || { say "tar is required."; exit 1; }

  # --- 1. fetch the starter (no git needed) ---------------------------------
  step "Fetching the starter"
  local TMP; TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
  curl -fsSL "$TARBALL" | tar -xz -C "$TMP" --strip-components=1
  [ -f "$TMP/AGENTS.md" ] || { say "Download looks wrong (no AGENTS.md). Nothing was changed."; exit 1; }

  # --- 2. copy in, never overwriting ----------------------------------------
  step "Setting up $WS"
  mkdir -p "$WS"
  local added=0 kept=0 f rel
  while IFS= read -r -d '' f; do
    rel="${f#"$TMP"/}"
    case "$rel" in install.sh) continue ;; esac
    if [ -e "$WS/$rel" ]; then
      kept=$((kept + 1))
    else
      mkdir -p "$WS/$(dirname "$rel")"
      cp -p "$f" "$WS/$rel"
      added=$((added + 1))
    fi
  done < <(find "$TMP" -type f -print0)
  say "  added $added files, left $kept existing files untouched"
  local fresh=1; [ "$kept" -gt 3 ] && fresh=0

  # --- 3. a few questions (Enter skips any of them) --------------------------
  local owner="${CLAW_OWNER:-}" name="${CLAW_NAME:-}" vibe="${CLAW_VIBE:-}" tz=""
  if [ -L /etc/localtime ]; then tz="$(readlink /etc/localtime | sed 's#.*/zoneinfo/##')"; fi
  ask() { # ask VAR "prompt"
    local __v="$1" __a=""
    [ -n "${!__v}" ] && return 0
    { [ -r /dev/tty ] && [ -w /dev/tty ]; } 2>/dev/null || return 0
    printf '%s ' "$2" > /dev/tty 2>/dev/null || return 0
    IFS= read -r __a < /dev/tty 2>/dev/null || true
    printf -v "$__v" '%s' "$__a"
  }
  if [ "$fresh" = 1 ]; then
    step "Three quick questions (press Enter to skip any)"
    ask owner "  What's your name?"
    ask name  "  What should your agent be called?"
    if [ -z "$vibe" ] && { [ -r /dev/tty ] && [ -w /dev/tty ]; } 2>/dev/null; then
      printf '%s\n' "  Pick a starting personality:" \
        "    1) Straight shooter: plain, dry, to the point" \
        "    2) Ship's computer: calm, precise, a little formal" \
        "    3) Mad scientist: curious, excitable, loves a tangent" \
        "    4) Noir detective: world-weary, observant, short sentences" > /dev/tty 2>/dev/null || true
    fi
    ask vibe  "  Number [1]:"
  else
    say "  This workspace already has files, so I'm skipping the questions."
  fi
  # keep answers to one tidy line
  clean() { printf '%s' "$1" | tr -d '\r\n<>`$\\' | cut -c1-60; }
  owner="$(clean "$owner")"; name="$(clean "$name")"

  local vibe_name vibe_text
  case "${vibe:-1}" in
    2) vibe_name="Ship's computer"
       vibe_text="Calm, precise and a little formal, like the computer on a well-run starship. State facts, give probabilities when you have them, and stay unflappable when things break." ;;
    3) vibe_name="Mad scientist"
       vibe_text="Curious and excitable. You enjoy a good experiment and say so. Allowed one short tangent per conversation, then back to the point." ;;
    4) vibe_name="Noir detective"
       vibe_text="World-weary and observant. Short sentences. You notice the detail everyone else walked past. Keep the trench coat on a short leash when clarity matters." ;;
    *) vibe_name="Straight shooter"
       vibe_text="Plain, warm and direct, like a sharp friend who happens to be good at this. A little dry humor is welcome. Drop it the moment clarity matters more." ;;
  esac

  fill() { # fill FILE 'literal placeholder' VALUE   (no-op when VALUE is empty)
    [ -n "$3" ] && [ -f "$1" ] || return 0
    FROM="$2" TO="$3" perl -pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "$1"
  }
  if [ "$fresh" = 1 ]; then
    fill "$WS/USER.md" '<NAME>' "$owner"
    fill "$WS/USER.md" '<NICKNAME>' "$owner"
    fill "$WS/USER.md" '<TZ, e.g. America/Los_Angeles>' "$tz"
    fill "$WS/IDENTITY.md" '<pick one>' "$name"
    fill "$WS/IDENTITY.md" '<sharp? warm? chaotic? calm?>' "$vibe_name"
    fill "$WS/SOUL.md" 'Plain, warm and direct, like a sharp friend who happens to be good at this.' "$vibe_text"
    if [ "${vibe:-1}" != 1 ]; then
      fill "$WS/SOUL.md" 'A little dry humor is welcome. Drop it the moment clarity matters more.' "Drop the act the moment clarity matters more."
    fi
    [ -n "$name" ] && fill "$WS/SOUL.md" "_You're a personal assistant with your own workspace" "_You're $name, a personal assistant with your own workspace"
  fi

  # --- 4. git + secrets hook, only if git is really installed ----------------
  # On a new Mac /usr/bin/git is a stub that pops up an Xcode install dialog,
  # so check for the developer tools before touching it.
  local have_git=0
  if command -v git >/dev/null 2>&1; then
    if [ "$(uname -s)" != Darwin ] || xcode-select -p >/dev/null 2>&1; then have_git=1; fi
  fi
  if [ "$have_git" = 1 ]; then
    if [ ! -d "$WS/.git" ]; then
      git -C "$WS" init -q -b main 2>/dev/null || git -C "$WS" init -q
      say "  started a fresh local git history (keep any remote PRIVATE)"
    fi
    git -C "$WS" config core.hooksPath scripts/git-hooks
    say "  secrets pre-commit hook is on"
  else
    say "  git isn't installed yet, so no history or secrets hook. Later:"
    say "    cd $WS && git init && git config core.hooksPath scripts/git-hooks"
  fi

  # --- 5. OpenClaw itself ----------------------------------------------------
  if [ "${CLAW_SKIP_OPENCLAW:-0}" = 1 ]; then
    step "Skipping the OpenClaw install (CLAW_SKIP_OPENCLAW=1)"
  elif command -v openclaw >/dev/null 2>&1; then
    step "OpenClaw is already installed ($(openclaw --version 2>/dev/null | head -1))"
    say "  If it isn't set up yet, run: openclaw onboard"
  else
    step "Installing OpenClaw with the official installer (openclaw.ai/install.sh)"
    say "  ${dim}It installs Node if needed, then walks you through connecting a model and a chat app.${off}"
    say "  ${dim}It keeps the workspace files you just got.${off}"
    curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install.sh | bash \
      || say "  The OpenClaw installer stopped early. Your workspace is fine; re-run that step with:
    curl -fsSL https://openclaw.ai/install.sh | bash"
  fi

  # --- done -------------------------------------------------------------------
  step "Done${name:+. Say hello to $name}"
  cat <<NEXT
  Workspace:  $WS
  Next:
    1. Message your agent and ask it to "finish setting up from AGENTS.md".
       It will ask for your account IDs and fill in the remaining <PLACEHOLDERS>.
    2. Read docs/LESSONS.md. It is the short version of a year of mistakes.
    3. Add API keys with scripts/set_secret.sh NAME, never by pasting them in chat.
NEXT
}

main "$@"
