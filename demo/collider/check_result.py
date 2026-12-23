#!/usr/bin/env python3
# check_result.py <bits> <c> <xf hex> <xg hex> : independent check of a result printed by
# cscript_host, from the transaction itself (hashlib, libsecp256k1).
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cslib import *
P = Params(Tx(), int(sys.argv[1]), int(sys.argv[2]), 8)
xf, xg = int(sys.argv[3], 16), int(sys.argv[4], 16)
assert P.is_f(xf) and not P.is_f(xg)
print("WITNESS_OK" if check_witness(P, xf, xg) else "WITNESS_BAD")
