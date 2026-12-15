#!/bin/bash
# Put a new secret onto this box WITHOUT it ever passing through chat or shell
# history. Reads it from a hidden prompt, writes it where it is needed, backs up
# first, and never echoes the value.
#
#   scripts/set_secret.sh NAME            -> ~/.openclaw/.env and the gateway
#                                            service-env (daemon reads that one)
#
# Values are never written into this repo. The pre-commit hook enforces that.
set -e
NAME="$1"
[[ "$NAME" =~ ^[A-Z][A-Z0-9_]+$ ]] || { echo "usage: $0 NAME   (UPPER_SNAKE_CASE)"; exit 1; }

read -r -s -p "Paste new value for $NAME (hidden): " VAL; echo
read -r -s -p "Paste it again to confirm: " VAL2; echo
[ -n "$VAL" ] && [ "$VAL" = "$VAL2" ] || { echo "❌ empty or didn't match — nothing changed"; exit 1; }

TS=$(date +%Y%m%d_%H%M%S)
BK="$HOME/.openclaw/backups/set-secret-$NAME-$TS"; mkdir -p "$BK"; chmod 700 "$BK"

VAL="$VAL" NAME="$NAME" BK="$BK" python3 - <<'PY'
import json, os, re, shutil
name, val, bk = os.environ["NAME"], os.environ["VAL"], os.environ["BK"]
home = os.path.expanduser("~")
targets = [(f"{home}/.openclaw/.env", "{n}={v}\n"),
           (f"{home}/.openclaw/service-env/ai.openclaw.gateway.env", "export {n}='{v}'\n")]
for path, fmt in targets:
    if not os.path.exists(path):
        continue
    shutil.copy2(path, os.path.join(bk, os.path.basename(path)))
    lines = open(path).readlines()
    pat = re.compile(rf"\s*(export\s+)?{re.escape(name)}=")
    hit = False
    for i, l in enumerate(lines):
        if pat.match(l):
            lines[i] = fmt.format(n=name, v=val); hit = True
    if not hit:
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        lines.append(fmt.format(n=name, v=val))
    open(path, "w").writelines(lines); os.chmod(path, 0o600)
    print(f"  {'updated' if hit else 'added'} {name} in {path.replace(home, '~')}")
PY
unset VAL VAL2
echo "✅ done. Backups: $BK"
echo "   The gateway only picks up service-env changes on restart: scripts/restart_gateway.sh"
