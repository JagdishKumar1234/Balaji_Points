#!/usr/bin/env python3
"""Collects Test DB UI runs (tool/testdb_ui.sh output folders) into one
report folder: small JPEG screenshots plus data.json with every check,
UI error, missed tap and screen text, by run and section.

  python3 tool/testdb_report.py build/testdb/report build/testdb/explore build/testdb/flow

TESTDB_DEVICE / TESTDB_PUSHRESULT / TESTDB_PUSHGOT lines (the push test) go
into each run's devices, pushes and received lists.

Needs macOS `sips` for the JPEG copies.
"""
import json
import os
import re
import subprocess
import sys

out = sys.argv[1]
runs = sys.argv[2:]

# Never publish the test admin's password or email: text fields hold them in
# plain text even where the screen shows dots. They come from the same
# git-ignored file the runner passes to the tests.
_login = os.path.join(os.path.dirname(__file__), "..", "integration_test",
                      "testdb", "testdb_login.json")
SECRETS = {}
if os.path.exists(_login):
    _values = json.load(open(_login, encoding="utf-8"))
    for key, mask in (("TESTDB_ADMIN_PASSWORD", "••••••"),
                      ("TESTDB_ADMIN_EMAIL", "(test admin email)")):
        if _values.get(key):
            SECRETS[_values[key]] = mask


def scrub(text):
    for secret, mask in SECRETS.items():
        text = text.replace(secret, mask)
    return text
os.makedirs(os.path.join(out, "shots"), exist_ok=True)

data = {"runs": []}
for run in runs:
    name = os.path.basename(run.rstrip("/"))
    log = open(os.path.join(run, "run.log"), encoding="utf-8", errors="replace").read()
    lines = scrub(log).replace("\r", "\n").split("\n")
    sections, cur = [], None

    def section(n):
        global cur
        cur = {"name": n, "checks": [], "errors": [], "misses": [], "shots": [], "texts": {}}
        sections.append(cur)

    section("start")
    summary = ""
    devices, pushes, got = [], [], []
    for raw in lines:
        i = raw.find("TESTDB_")
        if i < 0:
            continue
        line = raw[i:].rstrip()
        if line.startswith("TESTDB_STEP:"):
            section(line[len("TESTDB_STEP:"):])
        elif line.startswith("TESTDB_CHECK:"):
            m = re.match(r"TESTDB_CHECK:(PASS|FAIL):[^:]*:(.*)", line)
            if m:
                text, _, detail = m.group(2).partition(" · ")
                cur["checks"].append({"ok": m.group(1) == "PASS", "name": text, "detail": detail})
        elif line.startswith("TESTDB_UIERROR:"):
            cur["errors"].append(line.split(":", 2)[2].strip())
        elif line.startswith("TESTDB_MISS:"):
            cur["misses"].append(line.split(":", 2)[2].strip())
        elif line.startswith("TESTDB_SHOT:"):
            shot = re.sub(r"[^a-z0-9_].*", "", line[len("TESTDB_SHOT:"):])
            src = os.path.join(run, shot + ".png")
            if os.path.exists(src):
                dst = f"{name}_{shot}.jpg"
                subprocess.run(
                    ["sips", "-Z", "560", "-s", "format", "jpeg", "-s",
                     "formatOptions", "62", src, "--out",
                     os.path.join(out, "shots", dst)],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                cur["shots"].append({"file": "shots/" + dst, "name": shot.split("_", 1)[1]})
        elif line.startswith("TESTDB_TEXTS:"):
            rest = line[len("TESTDB_TEXTS:"):]
            key, _, js = rest.partition(":")
            try:
                cur["texts"][key] = json.loads(js)
            except ValueError:
                pass
        elif line.startswith("TESTDB_DEVICE:"):
            try:
                dev = json.loads(line[len("TESTDB_DEVICE:"):])
            except ValueError:
                continue
            # Tokens shortened: the full ones stay in the local run.log.
            for k in ("apnsToken", "fcmToken", "savedToken"):
                t = dev.get(k)
                if isinstance(t, str) and len(t) > 20:
                    dev[k] = f"{t[:10]}…{t[-6:]}"
            dev.pop("host", None)
            dev["section"] = cur["name"]
            devices.append(dev)
        elif line.startswith("TESTDB_PUSHRESULT:"):
            try:
                pushes.append(json.loads(line[len("TESTDB_PUSHRESULT:"):]))
            except ValueError:
                pass
        elif line.startswith("TESTDB_PUSHGOT:"):
            got.append({"section": cur["name"],
                        "what": line[len("TESTDB_PUSHGOT:"):]})
        elif line.startswith("TESTDB_SUMMARY:"):
            summary = line[len("TESTDB_SUMMARY:"):]
    passed = sum(c["ok"] for s in sections for c in s["checks"])
    failed = sum(not c["ok"] for s in sections for c in s["checks"])
    finished = "TESTDB_DONE" in log
    data["runs"].append({
        "name": name, "summary": summary, "passed": passed, "failed": failed,
        "finished": finished, "devices": devices, "pushes": pushes,
        "received": got,
        "result": "passed" if "All tests passed" in log else
                  ("failed" if "Some tests failed" in log else "unknown"),
        "sections": [s for s in sections if s["checks"] or s["errors"] or s["shots"] or s["misses"]],
    })

json.dump(data, open(os.path.join(out, "data.json"), "w"), ensure_ascii=False, indent=1)
for r in data["runs"]:
    print(r["name"], r["result"], f'{r["passed"]} passed, {r["failed"]} failed',
          sum(len(s["shots"]) for s in r["sections"]), "shots")
