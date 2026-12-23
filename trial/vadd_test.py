#!/usr/bin/env python3
# Load an xclbin on the card and run the vadd kernel once; compare against numpy.
#   vadd_test.py <bdf of user function> <xclbin>
import sys, numpy as np
import pyxrt
bdf, xb = sys.argv[1], sys.argv[2]
dev = pyxrt.device(bdf)
x = pyxrt.xclbin(xb)
uuid = dev.load_xclbin(x)
print("xclbin loaded, uuid", uuid.to_string())
k = pyxrt.kernel(dev, uuid, "vadd")
N = 1 << 16
a = np.random.randint(0, 1 << 31, N, dtype=np.uint32)
b = np.random.randint(0, 1 << 31, N, dtype=np.uint32)
bo_a = pyxrt.bo(dev, N * 4, pyxrt.bo.normal, k.group_id(0))
bo_b = pyxrt.bo(dev, N * 4, pyxrt.bo.normal, k.group_id(1))
bo_o = pyxrt.bo(dev, N * 4, pyxrt.bo.normal, k.group_id(2))
bo_a.write(a.tobytes(), 0); bo_b.write(b.tobytes(), 0)
bo_a.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_TO_DEVICE, N * 4, 0)
bo_b.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_TO_DEVICE, N * 4, 0)
run = k(bo_a, bo_b, bo_o, N)
state = run.wait(10000)
print("run state", state)
bo_o.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_FROM_DEVICE, N * 4, 0)
out = np.frombuffer(bytes(bo_o.read(N * 4, 0)), dtype=np.uint32)
bad = int(np.count_nonzero(out != (a + b)))
print("VADD_PASS" if bad == 0 else "VADD_FAIL %d of %d wrong" % (bad, N))
