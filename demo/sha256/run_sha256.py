#!/usr/bin/env python3
# run_sha256.py <bdf of user function> <xclbin> [messages]
# Hashes random 32-byte messages on the card and checks every digest against hashlib.
import sys, os, time, hashlib
sys.path.insert(0, "/opt/xilinx/xrt/python")
import pyxrt

bdf, xclbin = sys.argv[1], sys.argv[2]
n = int(sys.argv[3], 0) if len(sys.argv) > 3 else 1 << 20
dev = pyxrt.device(bdf)
uuid = dev.load_xclbin(pyxrt.xclbin(xclbin))
k = pyxrt.kernel(dev, uuid, "sha256_batch")
size = n * 32
bo_in = pyxrt.bo(dev, size, pyxrt.bo.normal, k.group_id(0))
bo_out = pyxrt.bo(dev, size, pyxrt.bo.normal, k.group_id(1))

msgs = os.urandom(size - 96) + bytes(32) + b"\xff" * 32 + bytes(range(32))
bo_in.write(msgs, 0)
t0 = time.time()
bo_in.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_TO_DEVICE, size, 0)
t1 = time.time()
run = k(bo_in, bo_out, n)
state = run.wait(60000)
t2 = time.time()
bo_out.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_FROM_DEVICE, size, 0)
t3 = time.time()
out = bytes(bo_out.read(size, 0))

c0 = time.time()
ref = b"".join(hashlib.sha256(msgs[i:i + 32]).digest() for i in range(0, size, 32))
c1 = time.time()
bad = sum(out[i:i + 32] != ref[i:i + 32] for i in range(0, size, 32))

print("messages          :", n)
print("kernel state      :", state)
print("first message     :", msgs[:32].hex())
print("  digest from card:", out[:32].hex())
print("  digest hashlib  :", ref[:32].hex())
print("wrong digests     :", bad, "of", n)
print("card  : kernel %.3f s (%.1f M hashes/s), copy in %.3f s, copy out %.3f s" %
      (t2 - t1, n / (t2 - t1) / 1e6, t1 - t0, t3 - t2))
print("host  : hashlib, one core, %.3f s (%.1f M hashes/s)" % (c1 - c0, n / (c1 - c0) / 1e6))
print("SHA256_PASS" if bad == 0 and "COMPLETED" in str(state) else "SHA256_FAIL")
