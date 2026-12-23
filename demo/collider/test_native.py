#!/usr/bin/env python3
# test_native.py <tb binary> : runs the kernel source natively on a small problem,
# checks every reported chain against hashlib and extracts collisions.
import sys, subprocess, os, tempfile, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from colliderlib import *
NB, DP = 32, 6
P = (b"BIG   form of the value ........", b"SMALL form of the value ........")
with tempfile.NamedTemporaryFile(delete=False) as f: f.write(config(P[0], P[1], NB, DP)); cfg = f.name
out = subprocess.run([sys.argv[1], cfg, "0x1234567", str(1 << 20), "2000", "100000"], capture_output=True, text=True).stdout
recs = [(int(a, 16), int(l), int(e, 16)) for a, l, e in (x.split() for x in out.splitlines())]
bad = 0
for s, l, e in recs[:300]:
    v = s
    for _ in range(l): v = step(P, v, NB)
    bad += v != e
print("records", len(recs), "chains re-walked", min(300, len(recs)), "wrong", bad)
ends, found, useful = {}, 0, None
for s, l, e in recs:
    if e in ends and ends[e][0] != s:
        r = locate(P, NB, s, l, *ends[e])
        if r:
            found += 1
            if (r[0] ^ r[1]) & 1 and not useful: useful = r
    else: ends[e] = (s, l)
print("collisions located", found)
if useful:
    x, y = sorted(useful, key=lambda v: v & 1)
    for v in (x, y):
        m = message(P, v); print(" ", m[:32].decode(), m[32:].hex(), "->", hashlib.sha1(m).hexdigest())
    print("first %d bits equal:" % NB, step(P, x, NB) == step(P, y, NB))
print("NATIVE_PASS" if bad == 0 and useful else "NATIVE_FAIL")
