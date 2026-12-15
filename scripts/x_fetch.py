#!/usr/bin/env python3
"""
x_fetch.py — read X/Twitter posts without an API key.

Uses the public fxtwitter API (no account, no auth, no rate limit worth
worrying about). Handles the case where someone pastes an x.com link and
we need to actually see what it says.

Usage:
  x_fetch.py <url-or-id>              # one post
  x_fetch.py <url-or-id> --thread     # walk up the reply chain to the root
  x_fetch.py <url-or-id> --json       # raw JSON

Examples:
  x_fetch.py https://x.com/jack/status/20
  x_fetch.py 20 --thread
"""

import argparse
import json
import re
import sys
import urllib.error
import urllib.request

API = "https://api.fxtwitter.com"
UA = "Mozilla/5.0 (compatible; claw-baby/1.0)"
MAX_THREAD = 25  # don't walk forever on a long chain


def extract_id(s):
    """Pull a status id out of a URL, or accept a bare id."""
    s = s.strip()
    if s.isdigit():
        return s
    m = re.search(r"/status(?:es)?/(\d+)", s)
    if m:
        return m.group(1)
    raise SystemExit(f"could not find a post id in: {s}")


def fetch(post_id):
    req = urllib.request.Request(f"{API}/status/{post_id}", headers={"User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            data = json.load(r)
    except urllib.error.HTTPError as e:
        if e.code == 404:
            raise SystemExit(f"post {post_id} not found (deleted, private, or bad id)")
        raise SystemExit(f"fxtwitter HTTP {e.code} for {post_id}")
    except Exception as e:
        raise SystemExit(f"fetch failed for {post_id}: {e}")

    if data.get("code") != 200 or not data.get("tweet"):
        raise SystemExit(f"post {post_id} unavailable ({data.get('message')})")
    return data["tweet"]


def media_urls(t):
    m = t.get("media") or {}
    return [(x.get("type"), x.get("url")) for x in (m.get("all") or []) if x.get("url")]


def render(t):
    a = t.get("author") or {}
    out = []
    out.append(f"@{a.get('screen_name')} ({a.get('name')}) — {t.get('created_at')}")
    out.append(t.get("text") or "")

    for kind, url in media_urls(t):
        out.append(f"[{kind}] {url}")

    note = t.get("community_note")
    if note:
        text = note.get("text") if isinstance(note, dict) else note
        out.append(f"[COMMUNITY NOTE] {text}")

    q = t.get("quote")
    if q:
        qa = q.get("author") or {}
        out.append(f"  ┌ quoting @{qa.get('screen_name')}: {(q.get('text') or '')[:280]}")

    stats = " · ".join(
        f"{t.get(k)} {k}"
        for k in ("likes", "retweets", "replies", "views")
        if t.get(k) is not None
    )
    if stats:
        out.append(f"({stats})")
    out.append(t.get("url") or "")
    return "\n".join(out)


def main():
    p = argparse.ArgumentParser(description="Read an X/Twitter post without an API key.")
    p.add_argument("target", help="x.com URL or bare post id")
    p.add_argument("--thread", action="store_true", help="walk up to the thread root")
    p.add_argument("--json", action="store_true", help="raw JSON output")
    args = p.parse_args()

    tweet = fetch(extract_id(args.target))

    if args.json:
        print(json.dumps(tweet, indent=2))
        return

    chain = [tweet]
    if args.thread:
        seen = {tweet.get("id")}
        cur = tweet
        while len(chain) < MAX_THREAD:
            parent = cur.get("replying_to_status")
            if not parent or parent in seen:
                break
            seen.add(parent)
            cur = fetch(parent)
            chain.append(cur)
        chain.reverse()  # oldest first reads better

    print(("\n\n" + "-" * 60 + "\n\n").join(render(t) for t in chain))


if __name__ == "__main__":
    main()
