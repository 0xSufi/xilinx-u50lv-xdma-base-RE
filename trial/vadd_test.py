#!/usr/bin/env python3
# Load an xclbin on the card and run the vadd kernel once; compare against numpy.
#   vadd_test.py <bdf of user function> <xclbin> [elements] [runs]
import sys, numpy as np
import pyxrt
bdf, xb = sys.argv[1], sys.argv[2]
dev = pyxrt.device(bdf)
x = pyxrt.xclbin(xb)
uuid = dev.load_xclbin(x)
print("xclbin loaded, uuid", uuid.to_string())
k = pyxrt.kernel(dev, uuid, "vadd")
N = int(sys.argv[3], 0) if len(sys.argv) > 3 else 1 << 16
RUNS = int(sys.argv[4]) if len(sys.argv) > 4 else 1
bo_a = pyxrt.bo(dev, N * 4, pyxrt.bo.normal, k.group_id(0))
bo_b = pyxrt.bo(dev, N * 4, pyxrt.bo.normal, k.group_id(1))
bo_o = pyxrt.bo(dev, N * 4, pyxrt.bo.normal, k.group_id(2))
import time
bad_runs = 0; t0 = time.time()
for r in range(RUNS):
    a = np.random.randint(0, 1 << 31, N, dtype=np.uint32)
    b = np.random.randint(0, 1 << 31, N, dtype=np.uint32)
    bo_a.write(a.tobytes(), 0); bo_b.write(b.tobytes(), 0)
    bo_a.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_TO_DEVICE, N * 4, 0)
    bo_b.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_TO_DEVICE, N * 4, 0)
    run = k(bo_a, bo_b, bo_o, N)
    state = run.wait(20000)
    bo_o.sync(pyxrt.xclBOSyncDirection.XCL_BO_SYNC_BO_FROM_DEVICE, N * 4, 0)
    out = np.frombuffer(bytes(bo_o.read(N * 4, 0)), dtype=np.uint32)
    bad = int(np.count_nonzero(out != (a + b)))
    if bad or "COMPLETED" not in str(state):
        bad_runs += 1; print("run", r, "state", state, "wrong", bad)
print("elements", N, "runs", RUNS, "failed runs", bad_runs, "time %.1fs" % (time.time() - t0))
print("VADD_PASS" if bad_runs == 0 else "VADD_FAIL")
