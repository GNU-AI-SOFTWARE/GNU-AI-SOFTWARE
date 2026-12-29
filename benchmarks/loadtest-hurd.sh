# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>

#!/bin/sh
# loadtest-hurd.sh — load benchmark of the full stack, meant to run
# INSIDE the Debian GNU/Hurd VM with /db, /llm1..32 and /orchestrate
# mounted (see docs/BENCHMARKS.md).  Measures:
#   - run latency vs instance count (1,4,8,16,32)
#   - throughput: 20 sequential 32-instance runs
#   - conversations under load: 5 x (4 rounds x 32 instances)
# Writes /root/benchmarks/loadtest-<ts>.{json,md}
set -u
OUT=/root/benchmarks
mkdir -p "$OUT"
TS=$(date -u +%Y%m%dT%H%M%SZ)

# private mktemp scratch file (not a predictable /root/loadtest-$$.py
# path that another guest process could pre-create or read)
PY=$(mktemp /root/.loadtest.XXXXXX.py)
trap 'rm -f "$PY"' EXIT

cat > "$PY" <<'PYEOF'
import os, time, json

def send(c):
    fd = os.open("/orchestrate", os.O_WRONLY | os.O_APPEND)
    os.write(fd, (c + "\n").encode())
    os.close(fd)

def slot():
    fd = os.open("/orchestrate", os.O_RDONLY)
    d = os.read(fd, 262144)
    os.close(fd)
    return d.decode(errors="replace")

def wait_done(timeout=120):
    t0 = time.time()
    while time.time() - t0 < timeout:
        time.sleep(0.5)
        r = slot()
        if '"done"' in r or '"failed"' in r:
            return time.time() - t0, r
    return time.time() - t0, slot()

res = {"runs": [], "conversations": []}
for n in (1, 4, 8, 16, 32):
    send('{"run": {"instances": %d, "topologies": ["2,4,1"], "input": [0.5, 0.3], "aggregate": "mean"}}' % n)
    dt, r = wait_done()
    res["runs"].append({"instances": n, "seconds": round(dt, 2),
                        "state": "done" if '"done"' in r else "failed"})

t0 = time.time(); ok = 0
for i in range(20):
    send('{"run": {"instances": 32, "topologies": ["2,4,1"], "input": [0.5, 0.3], "aggregate": "mean"}}')
    dt, r = wait_done()
    ok += '"done"' in r
total = time.time() - t0
res["throughput_32x20"] = {"ok": ok, "total_seconds": round(total, 1),
                            "runs_per_minute": round(ok / total * 60, 1)}

t0 = time.time()
for i in range(5):
    send('{"command": "conversation", "rounds": 4, "run": {"instances": 32, "topologies": ["2,4,1"], "input": [0.5, 0.3], "aggregate": "mean"}}')
    t1 = time.time()
    while time.time() - t1 < 120:
        time.sleep(0.5)
        if '"conversation"' in slot():
            break
    res["conversations"].append(round(time.time() - t1, 1))
res["conversations_total_seconds"] = round(time.time() - t0, 1)
print(json.dumps(res, indent=2))
PYEOF

timeout 580 python3 "$PY" > "$OUT/loadtest-$TS.json" 2>&1
rc=$?
rm -f "$PY"

python3 - "$OUT/loadtest-$TS.json" "$OUT/loadtest-$TS.md" <<'PYEOF'
import json, sys
data = json.load(open(sys.argv[1]))
md = ["# Test de charge GNU AI — VM Hurd — " + sys.argv[1].split("loadtest-")[1][:15],
      "", "| Scénario | Résultat |", "|---|---|"]
for r in data["runs"]:
    md.append("| run %d instances | %.2f s, %s |" % (r["instances"], r["seconds"], r["state"]))
t = data["throughput_32x20"]
md.append("| 20 runs x 32 instances | %d/20 OK, %.1f runs/min |" % (t["ok"], t["runs_per_minute"]))
md.append("| 5 conversations 4x32 | %.1f s total, %s |" % (data["conversations_total_seconds"], data["conversations"]))
open(sys.argv[2], "w").write("\n".join(md) + "\n")
PYEOF
echo "loadtest rc=$rc -> $OUT/loadtest-$TS.{json,md}"
cat "$OUT/loadtest-$TS.md"
