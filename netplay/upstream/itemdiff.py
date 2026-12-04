#!/usr/bin/env python3
"""usage: itemdiff.py <dumpdir A> <dumpdir B> <frame>
The save state items whose contents differ between two dumps of statehash.lua."""
import sys

def load(d, f):
    data = open(f"{d}/f{f}.bin", "rb").read()
    items = {}
    for line in open(f"{d}/f{f}.tsv"):
        name, off, size = line.rstrip("\n").split("\t")
        items[name] = data[int(off):int(off) + int(size)]
    return items

a, b = load(sys.argv[1], sys.argv[3]), load(sys.argv[2], sys.argv[3])
for name in sorted(set(a) | set(b)):
    va, vb = a.get(name), b.get(name)
    if va != vb:
        n = sum(x != y for x, y in zip(va or b"", vb or b""))
        print(f"{n:8d}  {name}")
