#!/usr/bin/env bash
# claw-baby installer: sets up an OpenClaw agent workspace from this starter,
# then installs OpenClaw and runs its normal setup wizard.
#
#   curl -fsSL https://raw.githubusercontent.com/yarn-co/claw-baby/main/install.sh | bash
#
# Every step asks first and can be skipped. It never overwrites a file that
# already exists, runs nothing as root, and is safe to re-run.
#
# Flags (pass them after `bash -s --`), or the matching environment variable:
#   --yes               CLAW_YES=1             don't ask, do every step
#   --skip-starter      CLAW_SKIP_STARTER=1    don't copy the starter files
#   --skip-questions    CLAW_SKIP_QUESTIONS=1  don't ask name / personality
#   --skip-git          CLAW_SKIP_GIT=1        no git history or secrets hook
#   --skip-openclaw     CLAW_SKIP_OPENCLAW=1   don't install OpenClaw
#   --skip-onboard      CLAW_SKIP_ONBOARD=1    don't run OpenClaw's setup wizard
#   --skip-coding-agent CLAW_SKIP_CODING_AGENT=1  leave the coding-agent skill off
# Other environment:
#   CLAW_WORKSPACE   target folder (default ~/.openclaw/workspace)
#   CLAW_OWNER, CLAW_NAME, CLAW_VIBE (1-4)   answer the questions up front
set -euo pipefail

main() {
  local REPO="yarn-co/claw-baby"
  local TARBALL="${CLAW_TARBALL:-https://github.com/$REPO/archive/refs/heads/main.tar.gz}"
  local WS="${CLAW_WORKSPACE:-$HOME/.openclaw/workspace}"
  local ORIG_PATH="$PATH"
  local bold="" dim="" off=""
  if [ -t 1 ]; then bold=$'\033[1m'; dim=$'\033[2m'; off=$'\033[0m'; fi
  say()  { printf '%s\n' "$*"; }
  step() { printf '\n%s==>%s %s\n' "$bold" "$off" "$*"; }

  local YES="${CLAW_YES:-0}" SKIP_STARTER="${CLAW_SKIP_STARTER:-0}" SKIP_QUESTIONS="${CLAW_SKIP_QUESTIONS:-0}"
  local SKIP_GIT="${CLAW_SKIP_GIT:-0}" SKIP_OPENCLAW="${CLAW_SKIP_OPENCLAW:-0}" SKIP_ONBOARD="${CLAW_SKIP_ONBOARD:-0}"
  local SKIP_CODING="${CLAW_SKIP_CODING_AGENT:-0}"
  while [ $# -gt 0 ]; do
    case "$1" in
      --yes|-y)         YES=1 ;;
      --skip-starter)   SKIP_STARTER=1 ;;
      --skip-questions) SKIP_QUESTIONS=1 ;;
      --skip-git)       SKIP_GIT=1 ;;
      --skip-openclaw)  SKIP_OPENCLAW=1 ;;
      --skip-onboard)   SKIP_ONBOARD=1 ;;
      --skip-coding-agent) SKIP_CODING=1 ;;
      --help|-h)        sed -n '2,21p' "$0" 2>/dev/null || say "See the comments at the top of install.sh"; exit 0 ;;
      *) say "Unknown option: $1 (try --help)"; exit 1 ;;
    esac
    shift
  done
  has_tty() { { [ -r /dev/tty ] && [ -w /dev/tty ] && : < /dev/tty; } 2>/dev/null; }
  # confirm "Question"  -> 0 = do it, 1 = skip. Enter means yes. With --yes or
  # no terminal it does not ask and answers yes.
  confirm() {
    local a=""
    [ "$YES" = 1 ] && return 0
    has_tty || return 0
    printf '  %s [Y/n/q] ' "$1" > /dev/tty
    IFS= read -r a < /dev/tty || a=""
    case "$a" in
      q|Q|quit) say "  Stopping here. Nothing else was changed."; exit 0 ;;
      n|N|no|No|s|S|skip) say "  ${dim}skipped${off}"; return 1 ;;
      *) return 0 ;;
    esac
  }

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

  # --- 1. the starter files -------------------------------------------------
  local fresh=0 did_starter=0 TMP=""
  step "Starter files"
  say "  ${dim}Rule files, a neutral personality and ops scripts, copied into $WS.${off}"
  say "  ${dim}Existing files are never overwritten.${off}"
  if [ "$SKIP_STARTER" = 1 ]; then
    say "  ${dim}skipped (--skip-starter)${off}"
  elif confirm "Copy the starter files?"; then
    TMP="$(mktemp -d)"; trap "rm -rf '$TMP'" EXIT
    curl -fsSL "$TARBALL" | tar -xz -C "$TMP" --strip-components=1
    [ -f "$TMP/AGENTS.md" ] || { say "Download looks wrong (no AGENTS.md). Nothing was changed."; exit 1; }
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
    did_starter=1
    [ "$kept" -le 3 ] && fresh=1
  fi

  # --- 3. a few questions (Enter skips any of them) --------------------------
  local owner="${CLAW_OWNER:-}" name="${CLAW_NAME:-}" vibe="${CLAW_VIBE:-}" tz=""
  if [ -L /etc/localtime ]; then tz="$(readlink /etc/localtime | sed 's#.*/zoneinfo/##')"; fi
  ask() { # ask VAR "prompt"
    local __v="$1" __a=""
    [ -n "${!__v}" ] && return 0
    [ "$YES" = 1 ] && return 0
    has_tty || return 0
    printf '%s ' "$2" > /dev/tty
    IFS= read -r __a < /dev/tty || true
    printf -v "$__v" '%s' "$__a"
  }
  if [ "$did_starter" != 1 ]; then
    :
  elif [ "$SKIP_QUESTIONS" = 1 ]; then
    step "Questions"; say "  ${dim}skipped (--skip-questions)${off}"
  elif [ "$fresh" = 1 ]; then
    step "Three quick questions (press Enter to skip any)"
    ask owner "  What's your name?"
    ask name  "  What should your agent be called?"
    if [ -z "$vibe" ] && [ "$YES" != 1 ] && has_tty; then
      printf '%s\n' "  Pick a starting personality:" \
        "    1) Straight shooter: plain, dry, to the point" \
        "    2) Ship's computer: calm, precise, a little formal" \
        "    3) Mad scientist: curious, excitable, loves a tangent" \
        "    4) Noir detective: world-weary, observant, short sentences" > /dev/tty
    fi
    ask vibe  "  Number [1]:"
  else
    step "Questions"
    say "  ${dim}This workspace already had files, so I'm leaving its name and personality alone.${off}"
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
  local answered=0
  [ "$did_starter" = 1 ] && [ "$fresh" = 1 ] && [ "$SKIP_QUESTIONS" != 1 ] && answered=1
  if [ "$answered" = 1 ]; then
    fill "$WS/USER.md" '<NAME>' "$owner"
    fill "$WS/USER.md" '<NICKNAME>' "$owner"
    fill "$WS/USER.md" '<TZ, e.g. America/Los_Angeles>' "$tz"
    fill "$WS/IDENTITY.md" '<pick one>' "$name"
    fill "$WS/IDENTITY.md" '<sharp? warm? chaotic? calm?>' "$vibe_name"
    if [ "${vibe:-1}" != 1 ]; then
      FROM="Plain, warm and direct, like a sharp friend who happens to be good at this.
A little dry humor is welcome. Drop it the moment clarity matters more." TO="$vibe_text" \
        perl -0pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/' "$WS/SOUL.md"
    fi
    [ -n "$name" ] && fill "$WS/SOUL.md" "_You're a personal assistant with your own workspace" "_You're $name, a personal assistant with your own workspace"
  fi

  # --- 3. git + secrets hook ---------------------------------------------------
  # On a new Mac /usr/bin/git is a stub that pops up an Xcode install dialog,
  # so check for the developer tools before touching it.
  step "Git history and secrets hook"
  say "  ${dim}A local git history for the workspace, plus a hook that blocks commits containing API keys.${off}"
  local have_git=0 git_deferred=0
  check_git() {
    have_git=0
    if command -v git >/dev/null 2>&1; then
      if [ "$(uname -s)" != Darwin ] || xcode-select -p >/dev/null 2>&1; then have_git=1; fi
    fi
  }
  setup_git() {
    if [ ! -d "$WS/.git" ]; then
      git -C "$WS" init -q -b main 2>/dev/null || git -C "$WS" init -q
      say "  started a fresh local git history (keep any remote PRIVATE)"
    fi
    if [ -f "$WS/scripts/git-hooks/pre-commit" ]; then
      git -C "$WS" config core.hooksPath scripts/git-hooks
      say "  secrets pre-commit hook is on"
    fi
  }
  check_git
  if [ "$SKIP_GIT" = 1 ]; then
    say "  ${dim}skipped (--skip-git)${off}"
  elif [ ! -d "$WS" ]; then
    say "  ${dim}no workspace folder yet, nothing to do${off}"
  elif [ "$have_git" != 1 ]; then
    # A brand-new Mac has no git until Apple's developer tools are installed,
    # and the OpenClaw install below usually brings them. Try again after it.
    git_deferred=1
    say "  git isn't installed yet. The OpenClaw install usually brings it, so this step comes back after that."
  elif confirm "Set up git and the secrets hook?"; then
    setup_git
  fi

  # --- 4. OpenClaw itself --------------------------------------------------------
  find_openclaw() {
    local c
    hash -r 2>/dev/null || true
    if command -v openclaw >/dev/null 2>&1; then command -v openclaw; return 0; fi
    for c in "$HOME/.local/bin/openclaw" /opt/homebrew/bin/openclaw /usr/local/bin/openclaw \
             "$HOME/.npm-global/bin/openclaw" "$HOME/.openclaw/bin/openclaw"; do
      [ -x "$c" ] && { printf '%s\n' "$c"; return 0; }
    done
    if command -v npm >/dev/null 2>&1; then
      c="$(npm prefix -g 2>/dev/null)/bin/openclaw"
      [ -x "$c" ] && { printf '%s\n' "$c"; return 0; }
    fi
    return 1
  }
  # A fresh install puts openclaw and node in a folder (often /opt/homebrew/bin)
  # that this already-running shell doesn't have on PATH yet. openclaw starts
  # through "env node", so without this the wizard dies with "node: No such file".
  path_add() { case ":$PATH:" in *":$1:"*) ;; *) [ -d "$1" ] && PATH="$1:$PATH" ;; esac; }
  fix_path() {
    local d
    [ -n "$claw" ] && path_add "$(dirname "$claw")"
    if ! command -v node >/dev/null 2>&1; then
      for d in /opt/homebrew/bin /usr/local/bin "$HOME/.local/bin" "$HOME/.npm-global/bin" \
               /opt/homebrew/opt/node/bin /opt/homebrew/opt/node@24/bin /opt/homebrew/opt/node@22/bin; do
        [ -x "$d/node" ] && { path_add "$d"; break; }
      done
    fi
    export PATH; hash -r 2>/dev/null || true
  }
  local claw=""; claw="$(find_openclaw || true)"; fix_path
  step "OpenClaw"
  if [ -n "$claw" ]; then
    say "  already installed ($("$claw" --version 2>/dev/null | head -1))"
  elif [ "$SKIP_OPENCLAW" = 1 ]; then
    say "  ${dim}skipped (--skip-openclaw)${off}"
  else
    say "  ${dim}Runs the official installer from openclaw.ai. It installs Node if needed.${off}"
    if confirm "Install OpenClaw?"; then
      # --no-onboard: the setup wizard is the next step here, so it can be
      # skipped on its own and so the first-run guide is in place before it.
      curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install.sh | bash -s -- --no-onboard \
        || say "  The OpenClaw installer stopped early. Re-run it with:
    curl -fsSL https://openclaw.ai/install.sh | bash"
      claw="$(find_openclaw || true)"; fix_path
    fi
  fi

  # --- 4b. git again, if it only just arrived ------------------------------------
  if [ "$git_deferred" = 1 ]; then
    check_git
    step "Git history and secrets hook"
    if [ "$have_git" = 1 ]; then
      say "  ${dim}git is installed now.${off}"
      if confirm "Set up git and the secrets hook?"; then setup_git; fi
    else
      say "  git still isn't installed, so this step is skipped. Later:"
      say "    cd $WS && git init && git config core.hooksPath scripts/git-hooks"
    fi
  fi

  # --- 5. first-run guide ----------------------------------------------------------
  # A bare OpenClaw install greets a brand-new workspace with a first-chat ritual
  # (name, vibe, avatar) from its BOOTSTRAP.md. It skips that when the workspace
  # already has files, which the starter just added. So put the ritual back:
  # OpenClaw's own BOOTSTRAP.md text for the installed version, plus the
  # claw-baby steps from docs/first-run.md.
  if [ "$did_starter" = 1 ] && [ "$fresh" = 1 ] && [ ! -e "$WS/BOOTSTRAP.md" ] && [ -f "$WS/docs/first-run.md" ]; then
    local tpl="" real="" d=""
    if [ -n "$claw" ]; then
      real="$(perl -MCwd=abs_path -e 'print abs_path($ARGV[0]) // ""' "$claw" 2>/dev/null || true)"
      d="$(dirname "${real:-$claw}")"
      while [ -n "$d" ] && [ "$d" != "/" ]; do
        for tpl in "$d/docs/reference/templates/BOOTSTRAP.md" "$d/lib/node_modules/openclaw/docs/reference/templates/BOOTSTRAP.md"; do
          [ -f "$tpl" ] && break 2
          tpl=""
        done
        d="$(dirname "$d")"
      done
    fi
    if [ -z "$tpl" ]; then
      for d in "$(command -v npm >/dev/null 2>&1 && npm root -g 2>/dev/null || true)" \
               /opt/homebrew/lib/node_modules /usr/local/lib/node_modules "$HOME/.local/lib/node_modules"; do
        [ -n "$d" ] && [ -f "$d/openclaw/docs/reference/templates/BOOTSTRAP.md" ] \
          && { tpl="$d/openclaw/docs/reference/templates/BOOTSTRAP.md"; break; }
      done
    fi
    {
      if [ -n "$tpl" ] && [ -f "$tpl" ]; then
        # drop the docs front matter (first ---...--- block)
        awk 'NR==1 && $0=="---" {fm=1; next} fm==1 { if ($0=="---") fm=0; next } {print}' "$tpl"
      else
        cat <<'RITUAL'
# BOOTSTRAP.md - First Run

_You just woke up. Keep this first conversation short._

The user's request always comes first. If the first message asks for real
work, do it and reply with the result; save this for afterwards.

1. Introduce yourself as the user's new assistant and settle what they want
   to call you.
2. Agree a one-line vibe and a signature emoji.
3. If you can generate images, offer a few avatar options; otherwise skip it.
4. Write the result to IDENTITY.md, USER.md and the top of SOUL.md.
RITUAL
      fi
      printf '\n---\n\n'
      cat "$WS/docs/first-run.md"
    } > "$WS/BOOTSTRAP.md"
    say ""
    say "  first-chat guide written to BOOTSTRAP.md${tpl:+ (OpenClaw's own, plus the starter's steps)}"
  fi

  # --- 6. OpenClaw's setup wizard --------------------------------------------------
  step "OpenClaw setup wizard"
  local cfg="" onboarded=0
  if [ -n "$claw" ]; then
    cfg="$("$claw" config file 2>/dev/null | tail -1 || true)"
    [ -n "$cfg" ] || cfg="$HOME/.openclaw/openclaw.json"
  fi
  if [ -z "$claw" ]; then
    say "  ${dim}OpenClaw isn't installed, so there is nothing to set up yet.${off}"
  elif [ -f "$cfg" ]; then
    say "  already set up ($cfg). To redo it: openclaw onboard"; onboarded=1
  elif [ "$SKIP_ONBOARD" = 1 ]; then
    say "  ${dim}skipped (--skip-onboard). Run it later with: openclaw onboard${off}"
  elif ! has_tty; then
    say "  No terminal to ask questions in. Run it yourself: openclaw onboard"
  else
    say "  ${dim}The same wizard a plain OpenClaw install runs: connect a model, then a chat app.${off}"
    if confirm "Run it now?"; then
      "$claw" onboard < /dev/tty && onboarded=1 || say "  The wizard stopped early. Pick it up again with: openclaw onboard"
    else
      say "  Run it later with: openclaw onboard"
    fi
  fi

  # --- 7. coding-agent skill --------------------------------------------------------
  # OpenClaw ships its bundled coding-agent skill switched off (it is opt-in), so
  # a new install shows it as "blocked" until this one config flag is set. It also
  # needs one coding CLI (claude, codex or opencode) installed and signed in.
  step "Coding-agent skill"
  local ca_key="skills.entries.coding-agent.enabled" ca_cli="" b=""
  for b in claude codex opencode; do
    command -v "$b" >/dev/null 2>&1 && { ca_cli="$b"; break; }
  done
  if [ -z "$claw" ] || [ ! -f "$cfg" ]; then
    say "  ${dim}OpenClaw isn't set up yet. Turn it on later with:${off}"
    say "    openclaw config set $ca_key true"
  elif [ "$("$claw" config get "$ca_key" 2>/dev/null | tail -1)" = "true" ]; then
    say "  already on"
  elif [ "$SKIP_CODING" = 1 ]; then
    say "  ${dim}skipped (--skip-coding-agent). Turn it on later with: openclaw config set $ca_key true${off}"
  else
    say "  ${dim}Lets your agent hand big coding jobs to Claude Code, Codex or OpenCode. OpenClaw ships it off.${off}"
    if confirm "Turn it on?"; then
      if "$claw" config set "$ca_key" true >/dev/null 2>&1; then
        say "  on"
      else
        say "  Couldn't set it. Try: openclaw config set $ca_key true"
      fi
    else
      say "  Turn it on later with: openclaw config set $ca_key true"
    fi
  fi
  if [ -n "$claw" ] && [ -f "$cfg" ]; then
    if [ -n "$ca_cli" ]; then
      say "  ${dim}coding CLI found: $ca_cli (make sure it is signed in)${off}"
    else
      say "  ${dim}It also needs a coding CLI. For Claude Code: npm install -g @anthropic-ai/claude-code, then run 'claude' once to sign in.${off}"
    fi
  fi

  # --- done -----------------------------------------------------------------------
  step "Done${name:+. Say hello to $name}"
  [ -d "$WS" ] && say "  Workspace:  $WS"
  local n=1
  if [ -z "$claw" ] || [ "$onboarded" != 1 ] || [ "$did_starter" = 1 ]; then say "  Next:"; else say "  Nothing left to do."; fi
  if [ -z "$claw" ]; then
    say "    $n. Install OpenClaw:  curl -fsSL https://openclaw.ai/install.sh | bash"; n=$((n + 1))
  elif [ "$onboarded" != 1 ]; then
    say "    $n. Finish setup:  openclaw onboard"; n=$((n + 1))
  fi
  if [ -e "$WS/BOOTSTRAP.md" ]; then
    say "    $n. Say hi to your agent. It will introduce itself and walk you through the rest."; n=$((n + 1))
  elif [ "$did_starter" = 1 ]; then
    say "    $n. Ask your agent to \"follow docs/first-run.md\" to fill in the remaining <PLACEHOLDERS>."; n=$((n + 1))
  fi
  if [ "$did_starter" = 1 ]; then
    say "    $n. Read docs/LESSONS.md. It is the short version of a year of mistakes."; n=$((n + 1))
    say "    $n. Add API keys with scripts/set_secret.sh NAME, never by pasting them in chat."
  fi
  # Compare with the PATH this script started with: fix_path only changed ours,
  # not the Terminal window that ran it.
  case ":$ORIG_PATH:" in
    *":$(dirname "${claw:-/usr/bin/x}"):"*) ;;
    *) [ -n "$claw" ] && say "
  Note: open a new Terminal window before typing 'openclaw' (or use $claw)." ;;
  esac
}

main "$@"
