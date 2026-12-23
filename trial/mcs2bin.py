#!/usr/bin/env python3
# Convert an Intel-HEX .mcs into a flat binary; print its address span.
import sys
src, dst = sys.argv[1], sys.argv[2]
upper = 0; base = None; out = bytearray(); nxt = None
for line in open(src):
    line = line.strip()
    if not line: continue
    n = int(line[1:3],16); a = int(line[3:7],16); t = int(line[7:9],16)
    d = bytes.fromhex(line[9:9+2*n])
    if t == 4: upper = int.from_bytes(d,'big') << 16
    elif t == 0:
        addr = upper + a
        if base is None: base = addr; nxt = addr
        if addr != nxt:
            assert addr > nxt, "non-monotonic"
            out += b'\xff' * (addr - nxt)
        out += d; nxt = addr + n
    elif t == 1: break
open(dst,'wb').write(out)
print("base=0x%08x end=0x%08x len=%d" % (base, base+len(out), len(out)))
