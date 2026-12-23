// cscript_host: runs the ColliderScript prover's search (ePrint 2024/1802, Algorithm 3)
// on the card and turns its distinguished points into a witness:
//     D.Gen(w, t)  ==  SHA1(G || s)      in the first NBITS bits
// where (G, s) is a valid Schnorr signature on the transaction that carries the grinding
// value. See cscript.cpp for the functions and cslib.py for the reference model.
//
// The card walks the chains; the host stores the distinguished points, and when two
// chains end in the same point it walks both again on the CPU (OpenSSL, whole messages)
// to find the two inputs that collide. A collision between an f input and a g input is
// the witness; f-f and g-g collisions are useless and the search goes on.
//
// build: g++ -O2 -std=c++17 cscript_host.cpp -o cscript_host \
//            -I/opt/xilinx/xrt/include -L/opt/xilinx/xrt/lib -lxrt_coreutil -lcrypto -pthread
// run:   cscript_host <bdf> <xclbin> <job file from make_job.py> [--steps LOG2] [--max-rounds N]

#include <xrt/xrt_bo.h>
#include <xrt/xrt_device.h>
#include <xrt/xrt_kernel.h>
#include <xrt/experimental/xrt_xclbin.h>

#include <openssl/evp.h>

#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <random>
#include <string>
#include <unordered_map>
#include <vector>

typedef unsigned __int128 u128;
using Clock = std::chrono::steady_clock;

static const uint8_t GX[32] = {0x79, 0xBE, 0x66, 0x7E, 0xF9, 0xDC, 0xBB, 0xAC, 0x55, 0xA0, 0x62, 0x95, 0xCE, 0x87, 0x0B, 0x07,
                               0x02, 0x9B, 0xFC, 0xDB, 0x2D, 0xCE, 0x28, 0xD9, 0x59, 0xF2, 0x81, 0x5B, 0x16, 0xF8, 0x17, 0x98};
static const uint8_t NSECP[32] = {0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE,
                                  0xBA, 0xAE, 0xDC, 0xE6, 0xAF, 0x48, 0xA0, 0x3B, 0xBF, 0xD2, 0x5E, 0x8C, 0xD0, 0x36, 0x41, 0x41};

// ---- the job
static uint8_t job[660];
static u128 MASK, DPMASK, FMASK, TKEY;
static int NBITS, TLEN, CBITS, DPBITS;
static const uint8_t *out_prefix, *out_tail, *sig_prefix, *sig_suffix;

static EVP_MD *md_sha1, *md_sha256, *md_rmd;
static EVP_MD_CTX *ctx, *ctx_out, *ctx_sig, *ctx_ch;
static uint64_t cpu_hashes;

static uint32_t get_be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static void put_be32(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }

static void digest(const EVP_MD *md, const uint8_t *m, size_t n, uint8_t *d) {
    unsigned int len = 0;
    EVP_DigestInit_ex(ctx, md, nullptr);
    EVP_DigestUpdate(ctx, m, n);
    EVP_DigestFinal_ex(ctx, d, &len);
    cpu_hashes++;
}
// continue a hash whose constant beginning is already in `from`
static void finish(const EVP_MD_CTX *from, const uint8_t *a, size_t na, const uint8_t *b, size_t nb, uint8_t *d) {
    unsigned int len = 0;
    EVP_MD_CTX_copy_ex(ctx, from);
    EVP_DigestUpdate(ctx, a, na);
    if (nb) EVP_DigestUpdate(ctx, b, nb);
    EVP_DigestFinal_ex(ctx, d, &len);
    cpu_hashes++;
}

// chain value <-> the first 12 digest bytes (kernel layout: big-endian words w0 | w1 << 32 | w2 << 64)
static u128 from_digest(const uint8_t *d) {
    return ((u128)get_be32(d) | (u128)get_be32(d + 4) << 32 | (u128)get_be32(d + 8) << 64) & MASK;
}
static void to_bytes12(u128 v, uint8_t *b) {
    put_be32(b, (uint32_t)v); put_be32(b + 4, (uint32_t)(v >> 32)); put_be32(b + 8, (uint32_t)(v >> 64));
}
static bool is_f(u128 v) { return (v & FMASK) == 0; }

struct Witness { uint64_t w; uint8_t t[80]; };
static Witness witness(u128 v) {
    uint8_t b[12];
    to_bytes12(v, b);
    u128 xb = 0; // 96 bits, the first digest bit on top
    for (int i = 0; i < 12; i++) xb = xb << 8 | b[i];
    u128 y = (xb << CBITS) & (((u128)1 << 96) - 1);
    Witness o;
    o.w = (uint64_t)(y >> 63);
    for (int i = 0; i < TLEN; i++) {
        int raw = i < 63 ? (int)((y >> (62 - i)) & 1) : 0;
        o.t[i] = raw ^ (int)((TKEY >> i) & 1);
    }
    return o;
}
static void dgen(const Witness &wt, uint8_t d[20]) {
    uint8_t m[20];
    size_t n = 0;
    for (uint64_t w = wt.w; w; w >>= 8) m[n++] = w & 0xFF; // Script number: little-endian, minimal
    if (n && (m[n - 1] & 0x80)) m[n++] = 0;
    for (int i = 0; i < TLEN; i++) {
        digest(wt.t[i] ? md_rmd : md_sha1, m, n, d);
        memcpy(m, d, 20);
        n = 20;
    }
}
static void sighash(u128 v, uint8_t msg[32]) {
    uint8_t rho[12], so[32];
    to_bytes12(v, rho);
    finish(ctx_out, rho, 12, out_tail, 8, so);
    finish(ctx_sig, so, 32, sig_suffix, 42, msg);
}
static void signature(u128 v, uint8_t sig[64]) {
    uint8_t msg[32], e[32];
    sighash(v, msg);
    finish(ctx_ch, msg, 32, nullptr, 0, e);
    // s = e + 1 mod n
    int cy = 1;
    for (int i = 31; i >= 0; i--) { int t = e[i] + cy; e[i] = t; cy = t >> 8; }
    if (cy || memcmp(e, NSECP, 32) >= 0) {
        int bw = 0;
        for (int i = 31; i >= 0; i--) { int t = e[i] - NSECP[i] - bw; e[i] = t; bw = t < 0; }
    }
    memcpy(sig, GX, 32);
    memcpy(sig + 32, e, 32);
}
static void h_full(u128 v, uint8_t d[20]) {
    if (is_f(v)) { dgen(witness(v), d); return; }
    uint8_t sig[64];
    signature(v, sig);
    digest(md_sha1, sig, 64, d);
}
static u128 h(u128 v) {
    uint8_t d[20];
    h_full(v, d);
    return from_digest(d);
}

struct Chain { u128 start; uint32_t len; };
struct Hash128 { size_t operator()(u128 v) const { return (size_t)(v ^ (v >> 64)) * 0x9E3779B97F4A7C15ull; } };

// Chains a and b end in the same point: find x != y with h(x) == h(y).
static bool locate(Chain a, Chain b, u128 &x, u128 &y) {
    u128 p = a.start, q = b.start;
    uint32_t la = a.len, lb = b.len;
    while (la > lb) { p = h(p); la--; }
    while (lb > la) { q = h(q); lb--; }
    if (p == q) return false; // one chain is the tail of the other
    for (uint32_t i = 0; i < la; i++) {
        u128 np = h(p), nq = h(q);
        if (np == nq) { x = p; y = q; return true; }
        p = np; q = nq;
    }
    return false;
}

static std::string hex(const uint8_t *p, size_t n) {
    static const char *hd = "0123456789abcdef";
    std::string s;
    for (size_t i = 0; i < n; i++) { s += hd[p[i] >> 4]; s += hd[p[i] & 15]; }
    return s;
}
static std::string hexv(u128 v) {
    uint8_t b[12];
    for (int i = 0; i < 12; i++) b[i] = (uint8_t)(v >> (8 * (11 - i)));
    return hex(b, 12);
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "usage: %s <bdf> <xclbin> <job file> [--steps LOG2] [--max-rounds N]\n", argv[0]);
        return 2;
    }
    int logsteps = 32, max_rounds = 1 << 30;
    bool selftest = std::string(argv[1]) == "selftest"; // selftest - <job> <value hex>... : print h(value)
    for (int i = 4; !selftest && i + 1 < argc; i += 2) {
        std::string a = argv[i];
        if (a == "--steps") logsteps = atoi(argv[i + 1]);
        else if (a == "--max-rounds") max_rounds = atoi(argv[i + 1]);
        else { fprintf(stderr, "unknown option %s\n", a.c_str()); return 2; }
    }
    std::ifstream jf(argv[3], std::ios::binary);
    if (!jf.read((char *)job, sizeof job)) { fprintf(stderr, "cannot read job file\n"); return 2; }
    const uint8_t *last = job + 320;
    memcpy(&MASK, last, 16);
    memcpy(&DPMASK, last + 16, 16);
    memcpy(&FMASK, last + 32, 16);
    memcpy(&TKEY, last + 48, 12);
    TLEN = last[60];
    CBITS = last[61];
    NBITS = __builtin_popcountll((uint64_t)MASK) + __builtin_popcountll((uint64_t)(MASK >> 64));
    DPBITS = __builtin_popcountll((uint64_t)DPMASK) + __builtin_popcountll((uint64_t)(DPMASK >> 64));
    out_prefix = job + 384;
    out_tail = out_prefix + 88;
    sig_prefix = out_tail + 8;
    sig_suffix = sig_prefix + 138;

    md_sha1 = EVP_MD_fetch(nullptr, "SHA1", nullptr);
    md_sha256 = EVP_MD_fetch(nullptr, "SHA256", nullptr);
    md_rmd = EVP_MD_fetch(nullptr, "RIPEMD160", nullptr);
    if (!md_sha1 || !md_sha256 || !md_rmd) { fprintf(stderr, "OpenSSL lacks SHA1, SHA256 or RIPEMD160\n"); return 2; }
    ctx = EVP_MD_CTX_new();
    ctx_out = EVP_MD_CTX_new();
    ctx_sig = EVP_MD_CTX_new();
    ctx_ch = EVP_MD_CTX_new();
    uint8_t tag[32];
    EVP_DigestInit_ex(ctx_out, md_sha256, nullptr);
    EVP_DigestUpdate(ctx_out, out_prefix, 88);
    digest(md_sha256, (const uint8_t *)"TapSighash", 10, tag);
    EVP_DigestInit_ex(ctx_sig, md_sha256, nullptr);
    EVP_DigestUpdate(ctx_sig, tag, 32);
    EVP_DigestUpdate(ctx_sig, tag, 32);
    EVP_DigestUpdate(ctx_sig, sig_prefix, 138);
    digest(md_sha256, (const uint8_t *)"BIP0340/challenge", 17, tag);
    EVP_DigestInit_ex(ctx_ch, md_sha256, nullptr);
    EVP_DigestUpdate(ctx_ch, tag, 32);
    EVP_DigestUpdate(ctx_ch, tag, 32);
    EVP_DigestUpdate(ctx_ch, GX, 32);
    EVP_DigestUpdate(ctx_ch, GX, 32);

    if (selftest) {
        for (int i = 4; i < argc; i++) {
            u128 v = 0;
            for (const char *c = argv[i]; *c; c++) v = v << 4 | (u128)(*c <= '9' ? *c - '0' : (*c | 32) - 'a' + 10);
            printf("%s %s\n", hexv(v).c_str(), hexv(h(v)).c_str());
        }
        return 0;
    }
    const uint64_t steps = 1ull << logsteps;
    const uint32_t maxlen = 20u << DPBITS;
    const uint32_t maxrec = 1u << 18;
    double p = std::pow(2.0, -CBITS);
    double per_h = p * TLEN + (1 - p) * 6; // pipeline passes per h
    double expect_h = std::pow(2.0, NBITS / 2.0) / std::sqrt(p * (1 - p));

    xrt::device dev(argv[1]);
    auto uuid = dev.load_xclbin(argv[2]);
    xrt::kernel krnl(dev, uuid, "cscript");
    xrt::xclbin xb{std::string(argv[2])};
    auto cu_list = xb.get_kernel("cscript").get_cus();
    int cus = (int)cu_list.size();

    xrt::bo cfg(dev, 384, krnl.group_id(0));
    memcpy(cfg.map<uint8_t *>(), job, 384);
    cfg.sync(XCL_BO_SYNC_BO_TO_DEVICE);

    std::vector<xrt::bo> out;
    std::vector<xrt::kernel> ks;
    std::vector<xrt::run> runs;
    for (int k = 0; k < cus; k++) {
        // one kernel object per compute unit, so that every call goes to the same unit
        // and finds its own chains again
        std::string name = cu_list[k].get_name();
        ks.emplace_back(dev, uuid, "cscript:{" + name.substr(name.find(':') + 1) + "}");
        out.emplace_back(dev, (size_t)(maxrec + 1) * 32, ks[k].group_id(1));
        runs.emplace_back(ks[k]);
        runs[k].set_arg(0, cfg);
        runs[k].set_arg(1, out[k]);
        runs[k].set_arg(3, steps);
        runs[k].set_arg(4, maxlen);
        runs[k].set_arg(5, maxrec);
    }

    printf("target            : D.Gen(w, t) == SHA1(G || s) in the first %d bits\n", NBITS);
    printf("parameters        : ||w|| = 33, ||t|| = %d, c = %d (1 input in %d goes to f), distinguished: %d zero bits\n", TLEN, CBITS, 1 << CBITS, DPBITS);
    printf("search            : %d kernels, 2^%d pipeline passes per call each, %.1f passes per h on average\n", cus, logsteps, per_h);
    printf("expected work     : about 2^%.1f evaluations of h = 2^%.1f compressions\n", std::log2(expect_h), std::log2(expect_h * per_h));
    fflush(stdout);

    std::unordered_map<u128, Chain, Hash128> table;
    std::mt19937_64 rng(std::random_device{}());
    uint64_t passes = 0, records = 0, hcalls = 0, merges = 0, useless_ff = 0, useless_gg = 0, checked = 0, check_bad = 0;
    double card_time = 0;
    bool found = false;
    u128 XF = 0, XG = 0;
    auto t0 = Clock::now();

    for (int round = 0; round < max_rounds && !found; round++) {
        auto r0 = Clock::now();
        for (int k = 0; k < cus; k++) {
            runs[k].set_arg(2, (uint64_t)rng());
            runs[k].set_arg(6, round ? 1u : 0u);
            runs[k].start();
        }
        for (int k = 0; k < cus; k++) runs[k].wait();
        card_time += std::chrono::duration<double>(Clock::now() - r0).count();
        passes += steps * cus;

        for (int k = 0; k < cus && !found; k++) {
            out[k].sync(XCL_BO_SYNC_BO_FROM_DEVICE, 32, 0);
            const uint8_t *o = out[k].map<const uint8_t *>();
            uint32_t n;
            memcpy(&n, o, 4);
            if (n > maxrec) n = maxrec;
            out[k].sync(XCL_BO_SYNC_BO_FROM_DEVICE, (size_t)(n + 1) * 32, 0);
            for (uint32_t i = 1; i <= n && !found; i++) {
                const uint8_t *r = o + (size_t)i * 32;
                u128 lo, hi;
                memcpy(&lo, r, 16);
                memcpy(&hi, r + 16, 16);
                Chain ch{lo & (((u128)1 << 96) - 1), (uint32_t)(lo >> 96)};
                u128 end = hi;
                records++;
                hcalls += ch.len;
                // Spot check of the hardware: walk the first chain of each buffer on the CPU.
                if (i == 1) {
                    u128 v = ch.start;
                    for (uint32_t s = 0; s < ch.len; s++) v = h(v);
                    checked++;
                    check_bad += v != end;
                }
                auto it = table.find(end);
                if (it == table.end()) { table.emplace(end, ch); continue; }
                if (it->second.start == ch.start) continue;
                u128 x, y;
                if (!locate(ch, it->second, x, y)) continue;
                merges++;
                if (is_f(x) == is_f(y)) { (is_f(x) ? useless_ff : useless_gg)++; continue; }
                XF = is_f(x) ? x : y;
                XG = is_f(x) ? y : x;
                found = true;
            }
        }
        double el = std::chrono::duration<double>(Clock::now() - t0).count();
        printf("round %-4d        : 2^%.2f compressions (%.0f M/s), 2^%.2f h in finished chains, %lu points, collisions: %lu f-f, %lu g-g, %d f-g, %.0f s\n",
               round + 1, std::log2((double)passes), passes / card_time / 1e6, std::log2((double)std::max<uint64_t>(hcalls, 1)),
               (unsigned long)table.size(), (unsigned long)useless_ff, (unsigned long)useless_gg, found ? 1 : 0, el);
        fflush(stdout);
    }

    double el = std::chrono::duration<double>(Clock::now() - t0).count();
    printf("hardware check    : %lu chains re-walked on the CPU, %lu wrong\n", (unsigned long)checked, (unsigned long)check_bad);
    printf("total             : 2^%.2f compressions on the card in %.1f s (%.0f M/s while running), %lu points, %lu CPU hashes\n",
           std::log2((double)passes), el, passes / card_time / 1e6, (unsigned long)records, (unsigned long)cpu_hashes);
    if (!found) { printf("CSCRIPT_NOT_FOUND\n"); return 1; }

    Witness wt = witness(XF);
    uint8_t d[20], sig[64], hs[20], msg[32], rho[12];
    dgen(wt, d);
    signature(XG, sig);
    digest(md_sha1, sig, 64, hs);
    sighash(XG, msg);
    to_bytes12(XG, rho);
    int same = 0;
    for (int b = 0; b < 160; b++) {
        if (((d[b / 8] ^ hs[b / 8]) >> (7 - b % 8)) & 1) break;
        same++;
    }
    std::string ts;
    for (int i = 0; i < TLEN; i++) ts += wt.t[i] ? '1' : '0';
    printf("w                 : %lu\n", (unsigned long)wt.w);
    printf("t                 : %s   (0 = SHA-1, 1 = RIPEMD-160)\n", ts.c_str());
    printf("D.Gen(w, t)       : %s\n", hex(d, 20).c_str());
    printf("grinding value    : OP_RETURN %s%s\n", hex(rho, 12).c_str(), hex(out_tail, 8).c_str());
    printf("sighash           : %s\n", hex(msg, 32).c_str());
    printf("signature G || s  : %s\n", hex(sig, 64).c_str());
    printf("SHA-1(G || s)     : %s\n", hex(hs, 20).c_str());
    printf("leading equal bits: %d of 160 (searched for %d)\n", same, NBITS);
    printf("RESULT %d %d %s %s\n", NBITS, CBITS, hexv(XF).c_str(), hexv(XG).c_str());
    bool ok = same >= NBITS && check_bad == 0;
    printf("%s\n", ok ? "CSCRIPT_PASS" : "CSCRIPT_FAIL");
    return ok ? 0 : 1;
}
