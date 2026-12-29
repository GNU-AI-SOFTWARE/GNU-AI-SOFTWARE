#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Convert .opencore/.opencode agent .md files → Vibe agent .toml files in ~/agents/.

Vibe reads agents from `agent_paths = ["/home/claire/agents"]` (config.toml).
Each agent is a .toml with: description, display_name, agent_type, instructions.
"""
import glob, os, re, sys

SOURCES = [
    "/home/claire/GNU-AI/.opencode/agents",
    "/home/claire/GNU-AI/GNU-AI-SOFTWARE/.opencore",
]
DEST = "/home/claire/agents"

def toml_escape(s):
    """Escape a value placed inside a '''...''' literal string."""
    return s.replace("\\", "\\\\").replace("'''", "'''\\")

def toml_dq_escape(s):
    """Escape a value placed inside a "..." basic string: backslash and
    double-quote must be escaped or the TOML (and the agent config)
    breaks / can be injected."""
    return s.replace("\\", "\\\\").replace('"', '\\"')

def convert(path, root):
    rel = os.path.relpath(path, root)
    if rel.endswith(".md"):
        rel = rel[:-3]
    # flatten: kernel-team/kernel-core-engineer → kernel-team-kernel-core-engineer
    flat = rel.replace("/", "-")
    text = open(path, encoding="utf-8", errors="replace").read()
    title = rel.split("/")[-1].replace("-", " ").title()
    for line in text.splitlines():
        if line.startswith("# "):
            title = line[2:].strip()
            break
    # Strip HTML comments (SPDX headers)
    body = re.sub(r"<!--.*?-->", "", text, flags=re.DOTALL).strip()
    desc = f"agent GNU-AI importé de {rel} (.opencore)"
    toml = f'''description = "{toml_dq_escape(desc)}"
display_name = "{toml_dq_escape(title)}"
agent_type = "subagent"
instructions = \'\'\'{toml_escape(body)}\'\'\'
'''
    return flat + ".toml", toml

def main():
    os.makedirs(DEST, exist_ok=True)
    count = 0
    skipped = 0
    for root in SOURCES:
        if not os.path.isdir(root):
            continue
        for path in sorted(glob.glob(root + "/**/*.md", recursive=True)):
            fname, toml = convert(path, root)
            dest = os.path.join(DEST, fname)
            # Don't overwrite existing (they may be hand-edited)
            if os.path.exists(dest):
                skipped += 1
                continue
            with open(dest, "w", encoding="utf-8") as f:
                f.write(toml)
            count += 1
    total = len(glob.glob(DEST + "/*.toml"))
    print(f"Created {count} new agent .toml files ({skipped} already existed)", file=sys.stderr)
    print(f"Total agents in {DEST}: {total}", file=sys.stderr)

if __name__ == "__main__":
    main()
