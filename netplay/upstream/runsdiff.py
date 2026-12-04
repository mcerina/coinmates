#!/usr/bin/env python3
"""usage: runsdiff.py <set dir>
Compares the dumps of runs r1 and r2 with r0 at every frame, and of r3, if there is one, at the
frames it has (it starts from a state of r0). Prints: the device items that
differ (tag/name), and how many items without a device differ (the machine's own: timers...).
Device items matching the regular expression in IGNORE, if set, are left out."""
import os, re, sys

def load(d, f):
    data = open(f"{d}/{f}.bin", "rb").read()
    items = {}
    for line in open(f"{d}/{f}.tsv"):
        name, off, size = line.rstrip("\n").split("\t")
        items[name] = data[int(off):int(off) + int(size)]
    return items

d = sys.argv[1]
ignore = re.compile(os.environ["IGNORE"]) if os.environ.get("IGNORE") else None
frames = sorted({f[:-4] for f in os.listdir(f"{d}/r0/dump") if f.endswith(".bin")}, key=lambda f: int(f[1:]))
named, unnamed = set(), set()
runs = ["r1", "r2"]
if os.path.isdir(f"{d}/r3"):
    runs.append("r3")
    if not any(f.endswith(".bin") for f in os.listdir(f"{d}/r3/dump")):
        named.add("<r3 missing>")
for f in frames:
    a = load(f"{d}/r0/dump", f)
    for r in runs:
        try:
            b = load(f"{d}/{r}/dump", f)
        except FileNotFoundError:
            if r != "r3":
                named.add(f"<{r} missing {f}>")
            continue
        for n in set(a) | set(b):
            if a.get(n) != b.get(n) and not (ignore and ignore.search(n)):
                (unnamed if n.startswith("#") else named).add(n)
print(",".join(sorted(named)) or "-", len(unnamed), len(frames), sep="\t")
