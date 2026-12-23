#!/usr/bin/env python3
# make_redirect.py <full flash backup> <target address> <out>
#
# Builds a 4 KiB "redirect page": the card's own factory boot header (flash 0x0,
# up to and including its IPROG command) with only the warm-boot address replaced.
# An FPGA that starts reading configuration data at this page jumps on to <target>.
# The factory header jumps to 0x01002000; AMD's image starts one page later, at
# 0x01003000, and the page in between is blank.
import struct, sys
src, target, out = sys.argv[1], int(sys.argv[2], 0), sys.argv[3]
h = bytearray(open(src, 'rb').read(0x90))
w = lambda o: struct.unpack_from('>I', h, o)[0]
assert w(0x50) == 0xAA995566, 'no sync word at 0x50'
assert (w(0x58), w(0x5c)) == (0x3003E001, 0x0000066C), 'BSPI'
assert (w(0x60), w(0x64)) == (0x30008001, 0x00000012), 'BSPI_READ'
assert (w(0x70), w(0x74)) == (0x30022001, 0x4000A000), 'TIMER'
assert (w(0x78), w(0x7c)) == (0x30020001, 0x01002000), 'WBSTAR'
assert (w(0x80), w(0x84)) == (0x30008001, 0x0000000F), 'IPROG'
assert w(0x88) == 0x20000000
assert target % 0x1000 == 0 and 0 < target < 0x08000000
struct.pack_into('>I', h, 0x7c, target)
page = bytes(h) + struct.pack('>I', 0x20000000) * 16
page += b'\xff' * (4096 - len(page))
open(out, 'wb').write(page)
print('redirect page -> 0x%08x, %d bytes' % (target, len(page)))
