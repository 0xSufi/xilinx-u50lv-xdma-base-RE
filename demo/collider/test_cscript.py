#!/usr/bin/env python3
# test_cscript.py <cs_tb binary> [bits] : runs the cscript kernel source natively on a
# small problem, checks its chains against the reference model (hashlib on whole
# messages), extracts a useful collision and checks the witness.
import sys, subprocess, os, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cslib import *
NB = int(sys.argv[2]) if len(sys.argv) > 2 else 32
P = Params(Tx(), NB, 3, 5)
with tempfile.NamedTemporaryFile(delete=False) as f: f.write(P.config()); cfg = f.name
out = subprocess.run([sys.argv[1], cfg, "0x1234567", str(1 << (NB // 2 + 8)), "2000", "400000"], capture_output=True, text=True).stdout
recs = [(int(a, 16), int(l), int(e, 16)) for a, l, e in (x.split() for x in out.splitlines())]
bad, nf, ng = 0, 0, 0
for s, l, e in recs[:400]:
    v = s
    for _ in range(l):
        if P.is_f(v): nf += 1
        else: ng += 1
        v = P.h(v)
    bad += v != e or not P.is_dp(e)
print("records %d, chains re-walked %d (%d f steps, %d g steps), wrong %d" % (len(recs), min(400, len(recs)), nf, ng, bad))
ends, found, useful = {}, 0, None
for s, l, e in recs:
    if e in ends and ends[e][0] != s:
        r = locate(P, s, l, *ends[e])
        if r:
            found += 1
            if P.is_f(r[0]) != P.is_f(r[1]):
                useful = r
                break
    else: ends[e] = (s, l)
print("collisions located %d, useful (one f, one g): %s" % (found, "yes" if useful else "no"))
ok = False
if useful:
    xf, xg = (useful if P.is_f(useful[0]) else useful[::-1])
    ok = check_witness(P, xf, xg)
print("NATIVE_PASS" if bad == 0 and ok else "NATIVE_FAIL")
