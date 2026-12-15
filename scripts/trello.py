#!/usr/bin/env python3
"""Trello helper. Reads TRELLO_API_KEY / TRELLO_TOKEN from env or ~/.openclaw/.env.

  trello.py boards
  trello.py lists <board>
  trello.py cards <board> [list]
  trello.py add <board> <list> <name> [--desc TEXT] [--due ISO]
  trello.py move <cardId> <list>          (list name on the card's board)
  trello.py comment <cardId> <text>
  trello.py done <cardId>                  (archive the card)

<board>/<list> match by id or case-insensitive name prefix.
"""
import json, os, sys, urllib.parse, urllib.request

API = "https://api.trello.com/1"


def load_env():
    path = os.path.expanduser("~/.openclaw/.env")
    if os.path.exists(path):
        for line in open(path):
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def call(method, path, **params):
    params.update(key=os.environ["TRELLO_API_KEY"], token=os.environ["TRELLO_TOKEN"])
    url = f"{API}{path}?{urllib.parse.urlencode(params)}"
    req = urllib.request.Request(url, method=method)
    with urllib.request.urlopen(req) as r:
        return json.load(r)


def pick(items, query, kind):
    for it in items:
        if it["id"] == query:
            return it
    q = query.lower()
    hits = [it for it in items if it["name"].lower() == q] or \
           [it for it in items if it["name"].lower().startswith(q)]
    if len(hits) != 1:
        names = ", ".join(it["name"] for it in (hits or items))
        sys.exit(f"{kind} '{query}' {'ambiguous' if hits else 'not found'}: {names}")
    return hits[0]


def board(q):
    return pick(call("GET", "/members/me/boards", filter="open", fields="name"), q, "board")


def blist(board_id, q):
    return pick(call("GET", f"/boards/{board_id}/lists", filter="open", fields="name"), q, "list")


def main(argv):
    load_env()
    if not argv:
        sys.exit(__doc__)
    cmd, args = argv[0], argv[1:]
    if cmd == "boards":
        for b in call("GET", "/members/me/boards", filter="open", fields="name"):
            print(b["id"], b["name"])
    elif cmd == "lists":
        for l in call("GET", f"/boards/{board(args[0])['id']}/lists", filter="open", fields="name"):
            print(l["id"], l["name"])
    elif cmd == "cards":
        b = board(args[0])
        lists = {l["id"]: l["name"] for l in call("GET", f"/boards/{b['id']}/lists", filter="open", fields="name")}
        only = blist(b["id"], args[1])["id"] if len(args) > 1 else None
        for c in call("GET", f"/boards/{b['id']}/cards", fields="name,idList,due,shortUrl"):
            if only and c["idList"] != only:
                continue
            due = f"  due {c['due'][:10]}" if c.get("due") else ""
            print(f"{c['id']}  [{lists.get(c['idList'], '?')}] {c['name']}{due}")
    elif cmd == "add":
        b = board(args[0])
        l = blist(b["id"], args[1])
        extra, rest = {}, args[3:]
        for flag, field in (("--desc", "desc"), ("--due", "due")):
            if flag in rest:
                extra[field] = rest[rest.index(flag) + 1]
        c = call("POST", "/cards", idList=l["id"], name=args[2], **extra)
        print(c["id"], c["shortUrl"])
    elif cmd == "move":
        c = call("GET", f"/cards/{args[0]}", fields="idBoard,name")
        l = blist(c["idBoard"], args[1])
        call("PUT", f"/cards/{args[0]}", idList=l["id"])
        print(f"moved '{c['name']}' -> {l['name']}")
    elif cmd == "comment":
        call("POST", f"/cards/{args[0]}/actions/comments", text=args[1])
        print("commented")
    elif cmd == "done":
        c = call("PUT", f"/cards/{args[0]}", closed="true")
        print(f"archived '{c['name']}'")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
