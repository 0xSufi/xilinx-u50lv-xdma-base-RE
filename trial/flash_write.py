#!/usr/bin/env python3
# Write a binary to the card's flash through the xclmgmt flash device, only inside
# a fixed "trial" window that AMD's images do not use. Refuses anything else.
#   flash_write.py <flashdev> <bin> <addr> check|WRITE|verify|ERASE
import sys, os, hashlib, time
dev, binf, addr, mode = sys.argv[1], sys.argv[2], int(sys.argv[3], 0), sys.argv[4]
FLASH = 128 << 20
LO, HI = 0x04000000, 0x07000000          # allowed window: 64 MB .. 112 MB
CH = 1 << 20
data = open(binf, 'rb').read()
if len(data) % 4096: data += b'\xff' * (4096 - len(data) % 4096)
end = addr + len(data)
assert addr % 0x10000 == 0, "address must be 64K aligned"
assert LO <= addr and end <= HI, "outside the trial window"
print("range 0x%08x..0x%08x (%d bytes) sha256=%s" % (addr, end, len(data), hashlib.sha256(data).hexdigest()))
def rd(fd, a, n):
    out = bytearray()
    while len(out) < n:
        c = os.pread(fd, min(CH, n - len(out)), a + len(out))
        if not c: raise SystemExit("short read at 0x%x" % (a + len(out)))
        out += c
    return bytes(out)
fd = os.open(dev, os.O_RDWR)
if mode == 'check':
    cur = rd(fd, addr, len(data))
    print("TARGET_BLANK" if cur.count(0xff) == len(cur) else ("TARGET_SAME" if cur == data else "TARGET_NOT_BLANK"))
elif mode == 'WRITE':
    cur = rd(fd, addr, len(data))
    if cur.count(0xff) != len(cur) and cur != data: raise SystemExit("TARGET_NOT_BLANK, refusing")
    t = time.time()
    for o in range(0, len(data), CH):
        n = os.pwrite(fd, data[o:o+CH], addr + o)
        if n != len(data[o:o+CH]): raise SystemExit("short write at 0x%x: %d" % (addr + o, n))
        print("wrote 0x%08x" % (addr + o), flush=True)
    print("WRITE_DONE %.0fs" % (time.time() - t))
    cur = rd(fd, addr, len(data))
    print("VERIFY_OK" if cur == data else "VERIFY_FAIL")
elif mode == 'verify':
    cur = rd(fd, addr, len(data))
    print("VERIFY_OK" if cur == data else "VERIFY_FAIL")
elif mode == 'ERASE':
    ff = b'\xff' * CH
    for o in range(0, len(data), CH):
        os.pwrite(fd, ff[:min(CH, len(data) - o)], addr + o)
    cur = rd(fd, addr, len(data))
    print("ERASE_OK" if cur.count(0xff) == len(cur) else "ERASE_FAIL")
os.close(fd)
