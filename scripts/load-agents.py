#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""load-agents.py — load .opencore/.opencode agent definitions into GNU AI.

Reads all agent .md files from:
  - GNU-AI/.opencode/agents/       (30 agents, source personas)
  - GNU-AI/GNU-AI-SOFTWARE/.opencore/  (42 test/review/loadtest docs)

Emits NDJSON to stdout: one record per agent file:
  {"source_url": "agent://<team>/<name>", "content": "{\"input\":..., \"output\":...}"}

Ingest into PostgreSQL training_data (host or VM):
  python3 load-agents.py | python3 ingest-hf.py /dev/stdin | psql ...
  or simply:
  python3 load-agents.py > agents.ndjson
  python3 ingest-hf.py agents.ndjson | psql -h 127.0.0.1 -U gnuai -d gnuai
"""
import json, os, sys, hashlib, glob

ROOTS = [
    "/home/claire/GNU-AI/.opencode/agents",
    "/home/claire/GNU-AI/GNU-AI-SOFTWARE/.opencore",
]

def agent_name(path, root):
    rel = os.path.relpath(path, root)
    return rel[:-3] if rel.endswith(".md") else rel  # strip .md

def load_agents():
    records = []
    seen = set()
    for root in ROOTS:
        if not os.path.isdir(root):
            continue
        for path in sorted(glob.glob(root + "/**/*.md", recursive=True)):
            name = agent_name(path, root)
            if name in seen:
                continue
            seen.add(name)
            try:
                text = open(path, encoding="utf-8", errors="replace").read()
            except:
                continue
            if not text.strip():
                continue
            # Extract title (first # heading)
            title = name
            for line in text.splitlines():
                if line.startswith("# "):
                    title = line[2:].strip()
                    break
            # Agent record: input = "agent persona request", output = full definition
            content = json.dumps({
                "kind": "agent-persona",
                "agent": name,
                "title": title,
                "definition": text[:8000],
            }, ensure_ascii=False)
            records.append({
                "source_url": f"agent://{name}",
                "content": content,
            })
    return records

def main():
    records = load_agents()
    out = sys.stdout
    for r in records:
        out.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(f"# {len(records)} agents loaded", file=sys.stderr)
    # Also emit a summary to stderr
    teams = {}
    for r in records:
        team = r["source_url"].split("/")[1] if "/" in r["source_url"][8:] else "core"
        teams[team] = teams.get(team, 0) + 1
    for t, n in sorted(teams.items()):
        print(f"#   {t}: {n} agents", file=sys.stderr)

if __name__ == "__main__":
    main()
