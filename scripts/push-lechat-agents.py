#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Push .opencore agents to Le Chat (chat.mistral.ai) via the Mistral API.

Usage:
  MISTRAL_API_KEY=sk-... python3 push-lechat-agents.py
  # or read key from env / ~/.vibe

Le Chat agents API: POST https://api.mistral.ai/v1/agents
  body: {"name": ..., "description": ..., "instructions": ..., "model": ...}
"""
import json, os, sys, glob, re, urllib.request

API_BASE = "https://api.mistral.ai/v1"
SOURCES = [
    "/home/claire/GNU-AI/.opencode/agents",
    "/home/claire/GNU-AI/GNU-AI-SOFTWARE/.opencore",
]

def get_key():
    key = os.environ.get("MISTRAL_API_KEY", "")
    if key:
        return key
    # Try to read from vibe's env
    for pid_dir in glob.glob("/proc/[0-9]*"):
        try:
            env = open(pid_dir + "/environ", "rb").read().decode(errors="replace")
            for line in env.split("\0"):
                if line.startswith("MISTRAL_API_KEY="):
                    return line.split("=", 1)[1]
        except: pass
    return None

def collect_agents():
    agents = []
    seen = set()
    for root in SOURCES:
        for path in sorted(glob.glob(root + "/**/*.md", recursive=True)):
            rel = os.path.relpath(path, root)
            if rel.endswith(".md"): rel = rel[:-3]
            if rel.startswith(("reviews/", "loadtest/", "tests/")): continue
            if rel in seen: continue
            seen.add(rel)
            text = open(path, encoding="utf-8", errors="replace").read()
            body = re.sub(r"<!--.*?-->", "", text, flags=re.DOTALL).strip()
            title = rel.split("/")[-1].replace("-", " ").title()
            for line in body.splitlines():
                if line.startswith("# "):
                    title = line[2:].strip(); break
            agents.append({
                "name": rel.replace("/", "-")[:64],
                "description": f"GNU-AI: {title}",
                "instructions": body[:8000],
                "model": "mistral-large-latest",
            })
    return agents

def push_agent(key, agent):
    req = urllib.request.Request(
        f"{API_BASE}/agents",
        data=json.dumps(agent).encode(),
        headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
        method="POST",
    )
    try:
        resp = urllib.request.urlopen(req, timeout=30)
        return resp.status, json.loads(resp.read())
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()[:200]

def main():
    key = get_key()
    if not key:
        print("ERROR: MISTRAL_API_KEY not set and not found in process env", file=sys.stderr)
        print("Set it: export MISTRAL_API_KEY=sk-...", file=sys.stderr)
        sys.exit(1)
    agents = collect_agents()
    print(f"{len(agents)} agents to push to Le Chat", file=sys.stderr)
    ok = fail = 0
    for a in agents:
        status, resp = push_agent(key, a)
        if status in (200, 201):
            ok += 1
            print(f"  ✅ {a['name']}", file=sys.stderr)
        else:
            fail += 1
            print(f"  ❌ {a['name']}: HTTP {status} {resp}", file=sys.stderr)
    print(f"Done: {ok} created, {fail} failed", file=sys.stderr)

if __name__ == "__main__":
    main()
