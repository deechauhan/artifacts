#!/usr/bin/env bash
# Prints the UDID of an iPhone simulator on the newest iOS version: the highest-numbered plain
# "iPhone N Pro" if there is one (what the UI tests are written against), else "iPhone N", else
# any iPhone. Foldables and other shapes ("iPhone Duo") lay the tab bar out differently, so they
# are only a last resort (#265).
set -euo pipefail
xcrun simctl list devices available -j | python3 -c '
import json, re, sys
devs = json.load(sys.stdin)["devices"]

def rank(name):
    """Higher is better: a plain Pro, then a plain numbered iPhone, then anything else."""
    if m := re.fullmatch(r"iPhone (\d+) Pro", name):
        return (2, int(m.group(1)))
    if m := re.fullmatch(r"iPhone (\d+)", name):
        return (1, int(m.group(1)))
    return (0, 0)

best = None
for runtime, items in devs.items():
    if "iOS" not in runtime:
        continue
    ver = tuple(int(p) for p in runtime.rsplit("iOS-", 1)[-1].split("-") if p.isdigit())
    for d in items:
        if not d["name"].startswith("iPhone"):
            continue
        # Major.minor first, then the model, then any patch: a patch runtime that only carries
        # an odd shape (iOS 27.2.4 with just an iPhone Duo) must not beat 27.2 with a plain Pro.
        key = (ver[:2], rank(d["name"]), ver)
        if best is None or key > best[0]:
            best = (key, d["udid"], d["name"])
if not best:
    sys.exit("no iPhone simulator available")
print(best[1])
print("picked", best[2], "iOS", ".".join(map(str, best[0][2])), file=sys.stderr)
'
