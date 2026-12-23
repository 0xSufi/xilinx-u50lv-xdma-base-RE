#!/usr/bin/env python3
# make_job.py <out file> [bits] [c] [dp bits] : writes the job for cscript_host: the kernel
# configuration followed by the transaction pieces the host needs to compute h itself.
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cslib import *
bits = int(sys.argv[2]) if len(sys.argv) > 2 else 64
c = int(sys.argv[3]) if len(sys.argv) > 3 else 4
dp = int(sys.argv[4]) if len(sys.argv) > 4 else max(5, bits // 2 - 16)
tx = Tx()
P = Params(tx, bits, c, dp)
outs = tx.outputs(bytes(12))
pre, suf = tx.sigmsg_prefix(), tx.sigmsg_suffix()
assert len(outs[:88]) == 88 and len(tx.tail) == 8 and len(pre) == 138 and len(suf) == 42
job = P.config() + outs[:88] + tx.tail + pre + suf
assert len(job) == 660
open(sys.argv[1], "wb").write(job)
print("job: %d bits, c = %d, distinguished points with %d zero bits, t of %d bits -> %s" % (bits, c, dp, P.tlen, sys.argv[1]))
