// sha256_stream: hash a long run of 32-byte messages on the card with the three
// stages overlapped instead of one after the other.
//
//   fill thread(s):    messages -> buffer
//   writer thread(s):  DMA to the card
//   kernel thread:     start sha256_batch on a buffer pair, wait
//   reader thread(s):  DMA from the card
//   drain thread(s):   buffer -> digests
//
// A ring of buffer pairs ("slots") travels through the stages, so while the kernel
// hashes batch i, batch i+1 is being copied in and batch i-1 copied out. With
// --serial the same batches go through one at a time, for comparison.
//
// Every digest is checked afterwards against OpenSSL on the host.
//
// build: g++ -O2 -std=c++17 sha256_stream.cpp -o sha256_stream \
//            -I/opt/xilinx/xrt/include -L/opt/xilinx/xrt/lib -lxrt_coreutil -lcrypto -pthread
// run:   sha256_stream <bdf> <xclbin> [--total N] [--batch N] [--slots N]
//                      [--writers N] [--readers N] [--fillers N] [--serial]

#include <xrt/xrt_bo.h>
#include <xrt/xrt_device.h>
#include <xrt/xrt_kernel.h>

#include <openssl/evp.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <algorithm>
#include <deque>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

using Clock = std::chrono::steady_clock;
static double secs(Clock::time_point a, Clock::time_point b) {
    return std::chrono::duration<double>(b - a).count();
}

// Blocking queue; pop() returns false once it is closed and empty.
template <typename T> class Queue {
    std::mutex m;
    std::condition_variable cv;
    std::deque<T> q;
    bool closed = false;

  public:
    void push(T v) {
        { std::lock_guard<std::mutex> l(m); q.push_back(v); }
        cv.notify_one();
    }
    bool pop(T &v) {
        std::unique_lock<std::mutex> l(m);
        cv.wait(l, [&] { return closed || !q.empty(); });
        if (q.empty()) return false;
        v = q.front();
        q.pop_front();
        return true;
    }
    void close() {
        { std::lock_guard<std::mutex> l(m); closed = true; }
        cv.notify_all();
    }
};

struct Job { int slot; size_t batch; };

static void parallel_for(size_t n, unsigned threads, const std::function<void(size_t, size_t)> &f) {
    std::vector<std::thread> t;
    for (unsigned i = 0; i < threads; i++)
        t.emplace_back([&, i] { f(n * i / threads, n * (i + 1) / threads); });
    for (auto &x : t) x.join();
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <bdf> <xclbin> [--total N] [--batch N] [--slots N] [--writers N] [--readers N] [--fillers N] [--serial]\n", argv[0]);
        return 2;
    }
    std::string bdf = argv[1], xclbin = argv[2];
    size_t total = 64u << 20, batch = 1u << 20;
    int slots = 3, writers = 1, readers = 1, fillers = 1;
    bool serial = false;
    for (int i = 3; i < argc; i++) {
        std::string a = argv[i];
        auto val = [&] { return strtoull(argv[++i], nullptr, 0); };
        if (a == "--total" && i + 1 < argc) total = val();
        else if (a == "--batch" && i + 1 < argc) batch = val();
        else if (a == "--slots" && i + 1 < argc) slots = (int)val();
        else if (a == "--writers" && i + 1 < argc) writers = (int)val();
        else if (a == "--readers" && i + 1 < argc) readers = (int)val();
        else if (a == "--fillers" && i + 1 < argc) fillers = (int)val();
        else if (a == "--serial") serial = true;
        else { fprintf(stderr, "unknown option %s\n", a.c_str()); return 2; }
    }
    size_t nbatch = total / batch;
    total = nbatch * batch;
    const size_t bytes = batch * 32;
    unsigned cpus = std::max(1u, std::thread::hardware_concurrency());
    unsigned helpers = std::min(cpus, 32u);

    xrt::device dev(bdf);
    auto uuid = dev.load_xclbin(xclbin);
    xrt::kernel krnl(dev, uuid, "sha256_batch");

    std::vector<xrt::bo> bo_in, bo_out;
    std::vector<uint8_t *> map_in, map_out;
    std::vector<xrt::run> runs;
    for (int s = 0; s < slots; s++) {
        bo_in.emplace_back(dev, bytes, krnl.group_id(0));
        bo_out.emplace_back(dev, bytes, krnl.group_id(1));
        map_in.push_back(bo_in[s].map<uint8_t *>());
        map_out.push_back(bo_out[s].map<uint8_t *>());
        runs.emplace_back(krnl);
        runs[s].set_arg(0, bo_in[s]);
        runs[s].set_arg(1, bo_out[s]);
        runs[s].set_arg(2, (unsigned int)batch);
    }

    // Messages: pseudo-random, different every run.
    std::vector<uint8_t> msgs(total * 32), digests(total * 32);
    uint64_t seed = (uint64_t)Clock::now().time_since_epoch().count();
    parallel_for(total * 4, helpers, [&](size_t a, size_t b) {
        uint64_t *p = (uint64_t *)msgs.data();
        for (size_t i = a; i < b; i++) {
            uint64_t z = seed + (i + 1) * 0x9E3779B97F4A7C15ull; // splitmix64
            z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
            z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
            p[i] = z ^ (z >> 31);
        }
    });
    memset(digests.data(), 0, digests.size());

    std::atomic<uint64_t> t_in{0}, t_run{0}, t_out{0}; // busy time per stage, microseconds
    auto us = [](Clock::time_point a) {
        return (uint64_t)std::chrono::duration_cast<std::chrono::microseconds>(Clock::now() - a).count();
    };
    std::atomic<uint64_t> t_fill{0}, t_drain{0};
    auto stage_fill = [&](int s, size_t b) {
        auto t = Clock::now();
        memcpy(map_in[s], msgs.data() + b * bytes, bytes);
        t_fill += us(t);
    };
    auto stage_in = [&](int s, size_t) {
        auto t = Clock::now();
        bo_in[s].sync(XCL_BO_SYNC_BO_TO_DEVICE);
        t_in += us(t);
    };
    auto stage_run = [&](int s) {
        auto t = Clock::now();
        runs[s].start();
        runs[s].wait();
        t_run += us(t);
    };
    auto stage_out = [&](int s, size_t) {
        auto t = Clock::now();
        bo_out[s].sync(XCL_BO_SYNC_BO_FROM_DEVICE);
        t_out += us(t);
    };
    auto stage_drain = [&](int s, size_t b) {
        auto t = Clock::now();
        memcpy(digests.data() + b * bytes, map_out[s], bytes);
        t_drain += us(t);
    };

    auto t0 = Clock::now();
    if (serial) {
        for (size_t b = 0; b < nbatch; b++) {
            stage_fill(0, b);
            stage_in(0, b);
            stage_run(0);
            stage_out(0, b);
            stage_drain(0, b);
        }
    } else {
        Queue<int> free_q;
        Queue<Job> in_q, run_q, out_q, drain_q;
        for (int s = 0; s < slots; s++) free_q.push(s);
        std::atomic<size_t> next{0};
        std::vector<std::thread> ft, wt, rt, dt;
        for (int f = 0; f < fillers; f++)
            ft.emplace_back([&] {
                for (;;) {
                    size_t b = next++;
                    if (b >= nbatch) break;
                    int s;
                    free_q.pop(s);
                    stage_fill(s, b);
                    in_q.push({s, b});
                }
            });
        for (int w = 0; w < writers; w++)
            wt.emplace_back([&] {
                Job j;
                while (in_q.pop(j)) {
                    stage_in(j.slot, j.batch);
                    run_q.push(j);
                }
            });
        std::thread kt([&] {
            Job j;
            while (run_q.pop(j)) {
                stage_run(j.slot);
                out_q.push(j);
            }
        });
        for (int r = 0; r < readers; r++)
            rt.emplace_back([&] {
                Job j;
                while (out_q.pop(j)) {
                    stage_out(j.slot, j.batch);
                    drain_q.push(j);
                }
            });
        for (int d = 0; d < fillers; d++)
            dt.emplace_back([&] {
                Job j;
                while (drain_q.pop(j)) {
                    stage_drain(j.slot, j.batch);
                    free_q.push(j.slot);
                }
            });
        for (auto &t : ft) t.join();
        in_q.close();
        for (auto &t : wt) t.join();
        run_q.close();
        kt.join();
        out_q.close();
        for (auto &t : rt) t.join();
        drain_q.close();
        for (auto &t : dt) t.join();
    }
    double wall = secs(t0, Clock::now());

    // Check every digest on the host.
    std::atomic<size_t> wrong{0};
    EVP_MD *md = EVP_MD_fetch(nullptr, "SHA256", nullptr); // fetched once: per-call lookup is slow and contended
    auto v0 = Clock::now();
    parallel_for(total, helpers, [&](size_t a, size_t b) {
        uint8_t d[32];
        unsigned int len = 0;
        size_t bad = 0;
        EVP_MD_CTX *ctx = EVP_MD_CTX_new();
        for (size_t i = a; i < b; i++) {
            EVP_DigestInit_ex(ctx, md, nullptr);
            EVP_DigestUpdate(ctx, msgs.data() + i * 32, 32);
            EVP_DigestFinal_ex(ctx, d, &len);
            bad += memcmp(d, digests.data() + i * 32, 32) != 0;
        }
        EVP_MD_CTX_free(ctx);
        wrong += bad;
    });
    double vt = secs(v0, Clock::now());

    double mb = total * 32 / 1e6;
    printf("mode              : %s\n", serial ? "serial (one batch at a time)" : "overlapped");
    printf("messages          : %zu in %zu batches of %zu, %d slots, threads: %d fill, %d write, %d read, %d drain\n",
           total, nbatch, batch, serial ? 1 : slots, serial ? 1 : fillers, serial ? 1 : writers, serial ? 1 : readers, serial ? 1 : fillers);
    printf("wall time         : %.3f s  ->  %.1f M hashes/s end to end, %.0f MB/s each way\n",
           wall, total / wall / 1e6, mb / wall);
    printf("stage busy time   : fill %.3f s, DMA in %.3f s, kernel %.3f s, DMA out %.3f s, drain %.3f s (sum %.3f s)\n",
           t_fill / 1e6, t_in / 1e6, t_run / 1e6, t_out / 1e6, t_drain / 1e6,
           (t_fill + t_in + t_run + t_out + t_drain) / 1e6);
    printf("stage rate        : DMA in %.0f MB/s, kernel %.1f M hashes/s, DMA out %.0f MB/s (per thread)\n",
           mb / (t_in / 1e6), total / (t_run / 1e6) / 1e6, mb / (t_out / 1e6));
    printf("host check        : OpenSSL on %u threads, %.3f s (%.1f M hashes/s)\n", helpers, vt, total / vt / 1e6);
    printf("wrong digests     : %zu of %zu\n", wrong.load(), total);
    printf("%s\n", wrong == 0 ? "SHA256_STREAM_PASS" : "SHA256_STREAM_FAIL");
    return wrong == 0 ? 0 : 1;
}
