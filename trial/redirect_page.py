#!/usr/bin/env python3
# redirect_page.py <flash device> <redirect page (4096 bytes)> <flash backup> check|WRITE|ERASE
#
# Makes the trial image the one the card loads at power-on without touching AMD's
# image: the factory header jumps to 0x01002000, a blank 4 KiB page; AMD's image
# starts at 0x01003000. WRITE puts the redirect page (make_redirect.py) there,
# ERASE blanks it again, which makes AMD's image the power-on default again.
#
# Only this one page is ever written. The driver erases exactly 4 KiB for a 4 KiB
# write at an address that is not 32K-aligned (flash.c, flash_get_page_io_size).
# Before and after, the 8 KiB in front and the first 64 KiB of AMD's image are
# compared with the backup.
import os, sys
ADDR, N = 0x01002000, 4096
dev, pagef, backup, mode = sys.argv[1:5]
page = open(pagef, 'rb').read()
assert len(page) == N and page[0x50:0x54] == b'\xaa\x99\x55\x66'
bk = open(backup, 'rb')
def ref(a, n):
    bk.seek(a); return bk.read(n)
fd = os.open(dev, os.O_RDWR if mode in ('WRITE', 'ERASE') else os.O_RDONLY)
def rd(a, n):
    out = b''
    while len(out) < n:
        d = os.pread(fd, n - len(out), a + len(out))
        if not d: raise SystemExit('short read at 0x%x' % (a + len(out)))
        out += d
    return out
def neighbours():
    ok = rd(ADDR - 0x2000, 0x2000) == ref(ADDR - 0x2000, 0x2000) and \
         rd(ADDR + N, 0x10000) == ref(ADDR + N, 0x10000)
    print('NEIGHBOURS_SAME_AS_BACKUP' if ok else 'NEIGHBOURS_DIFFER')
    return ok
def state():
    cur = rd(ADDR, N)
    s = 'BLANK' if cur == b'\xff' * N else 'REDIRECT' if cur == page else 'OTHER'
    print('page 0x%08x: %s' % (ADDR, s))
    return s
assert ref(ADDR, N) == b'\xff' * N, 'backup shows the page was not blank'
s = state()
if not neighbours(): raise SystemExit('refusing: flash around the page differs from the backup')
if mode == 'check':
    pass
elif mode == 'WRITE':
    if s != 'BLANK': raise SystemExit('refusing: page is not blank')
    assert os.pwrite(fd, page, ADDR) == N
    ok = state() == 'REDIRECT' and neighbours()
    print('WRITE_OK' if ok else 'WRITE_PROBLEM')
elif mode == 'ERASE':
    if s != 'REDIRECT': raise SystemExit('refusing: page does not hold this redirect page')
    assert os.pwrite(fd, b'\xff' * N, ADDR) == N
    ok = state() == 'BLANK' and neighbours()
    print('ERASE_OK' if ok else 'ERASE_PROBLEM')
else:
    raise SystemExit('mode must be check, WRITE or ERASE')
