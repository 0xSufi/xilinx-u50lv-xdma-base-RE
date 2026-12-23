// collider_host: drives the collider kernels on the card until it has a collision
//     trunc_n(SHA1(A || x)) == trunc_n(SHA1(B || y))
// between the two message forms A and B, then prints and checks it with OpenSSL.
//
// The card walks the chains and reports only distinguished points. The host keeps
// them in a table; when two chains end in the same point it walks both again on the
// CPU to find where they merge. A merge between an A-step and a B-step is the wanted
// collision (about every second merge is one).
//
// build: g++ -O2 -std=c++17 collider_host.cpp -o collider_host \
//            -I/opt/xilinx/xrt/include -L/opt/xilinx/xrt/lib -lxrt_coreutil -lcrypto -pthread
// run:   collider_host <bdf> <xclbin> [--bits N] [--dp N] [--cus N] [--steps LOG2]
//                      [--a 32-char-string] [--b 32-char-string] [--max-rounds N]

#include <xrt/xrt_bo.h>
#include <xrt/xrt_device.h>
#include <xrt/xrt_kernel.h>

#include <openssl/evp.h>

#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <unordered_map>
#include <vector>

typedef unsigned __int128 u128;
using Clock = std::chrono::steady_clock;

static std::string prefix[2] = {"BIG   form of the value ........", "SMALL form of the value ........"};
static int NBITS = 64;
static u128 MASK; // the first NBITS bits of the digest, in the kernel's word layout
static EVP_MD *md;
static EVP_MD_CTX *ctx;

static void put_be32(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }
static uint32_t get_be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }

// The 48-byte message hashed for chain value v: prefix[v & 1] (32 bytes) || nonce (16 bytes).
static void message(u128 v, uint8_t m[48]) {
    memcpy(m, prefix[(int)(v & 1)].data(), 32);
    for (int k = 0; k < 4; k++) put_be32(m + 32 + 4 * k, (uint32_t)(v >> (32 * k)));
}
static void sha1(const uint8_t *m, size_t n, uint8_t d[20]) {
    unsigned int len = 0;
    EVP_DigestInit_ex(ctx, md, nullptr);
    EVP_DigestUpdate(ctx, m, n);
    EVP_DigestFinal_ex(ctx, d, &len);
}
static u128 step(u128 v) {
    uint8_t m[48], d[20];
    message(v, m);
    sha1(m, 48, d);
    u128 r = 0;
    for (int k = 3; k >= 0; k--) r = r << 32 | get_be32(d + 4 * k);
    return r & MASK;
}

// The kernel's template: the padded block as 16 words, word i in bits [32i+31:32i].
static void make_template(const std::string &p, uint8_t out[64]) {
    uint8_t blk[64] = {0};
    memcpy(blk, p.data(), 32);
    blk[48] = 0x80;
    put_be32(blk + 60, 48 * 8);
    for (int i = 0; i < 16; i++) {
        uint32_t w = get_be32(blk + 4 * i);
        memcpy(out + 4 * i, &w, 4); // host is little-endian
    }
}

struct Chain { u128 start; uint32_t len; };
struct Hash128 { size_t operator()(u128 v) const { return (size_t)(v ^ (v >> 64)) * 0x9E3779B97F4A7C15ull; } };

// Chains a and b end in the same point: find x != y with step(x) == step(y).
static bool locate(Chain a, Chain b, u128 &x, u128 &y, uint64_t &walked) {
    u128 p = a.start, q = b.start;
    uint32_t la = a.len, lb = b.len;
    while (la > lb) { p = step(p); la--; walked++; }
    while (lb > la) { q = step(q); lb--; walked++; }
    if (p == q) return false; // one chain is the tail of the other
    for (uint32_t i = 0; i < la; i++) {
        u128 np = step(p), nq = step(q);
        walked += 2;
        if (np == nq) { x = p; y = q; return true; }
        p = np; q = nq;
    }
    return false;
}

static std::string hex(const uint8_t *p, size_t n) {
    static const char *h = "0123456789abcdef";
    std::string s;
    for (size_t i = 0; i < n; i++) { s += h[p[i] >> 4]; s += h[p[i] & 15]; }
    return s;
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <bdf> <xclbin> [--bits N] [--dp N] [--cus N] [--steps LOG2] [--a str32] [--b str32] [--max-rounds N]\n", argv[0]);
        return 2;
    }
    int dp = -1, cus = 8, logsteps = 32, max_rounds = 1 << 30;
    for (int i = 3; i + 1 < argc; i += 2) {
        std::string a = argv[i];
        if (a == "--bits") NBITS = atoi(argv[i + 1]);
        else if (a == "--dp") dp = atoi(argv[i + 1]);
        else if (a == "--cus") cus = atoi(argv[i + 1]);
        else if (a == "--steps") logsteps = atoi(argv[i + 1]);
        else if (a == "--max-rounds") max_rounds = atoi(argv[i + 1]);
        else if (a == "--a") prefix[0] = argv[i + 1];
        else if (a == "--b") prefix[1] = argv[i + 1];
        else { fprintf(stderr, "unknown option %s\n", a.c_str()); return 2; }
    }
    if (prefix[0].size() != 32 || prefix[1].size() != 32 || NBITS < 32 || NBITS > 96 || NBITS % 8) {
        fprintf(stderr, "prefixes must be 32 characters; bits 32..96, a multiple of 8\n");
        return 2;
    }
    // Digest byte j is bits [8*(3-j%4)+7 : 8*(3-j%4)] of word j/4; the kernel's value is
    // word0 | word1 << 32 | word2 << 64. Keep the first NBITS/8 digest bytes.
    for (int j = 0; j < NBITS / 8; j++) MASK |= (u128)0xFF << (32 * (j / 4) + 8 * (3 - j % 4));
    // Chains of about 2^dp steps: short against one kernel call, long enough to keep the table small.
    if (dp < 0) dp = std::max(4, std::min(NBITS / 2 - 12, logsteps - 14));
    dp = std::max(dp, logsteps - 17); // keeps the result buffers small
    const uint64_t steps = 1ull << logsteps;
    const uint32_t maxlen = 20u << dp;
    const uint32_t maxrec = (uint32_t)std::min<uint64_t>((steps >> dp) * 2 + 4096, 1u << 19);

    md = EVP_MD_fetch(nullptr, "SHA1", nullptr);
    ctx = EVP_MD_CTX_new();

    xrt::device dev(argv[1]);
    auto uuid = dev.load_xclbin(argv[2]);
    xrt::kernel krnl(dev, uuid, "collider");

    // cfg: template A, template B, masks
    xrt::bo cfg(dev, 192, krnl.group_id(0));
    uint8_t *c = cfg.map<uint8_t *>();
    memset(c, 0, 192);
    make_template(prefix[0], c);
    make_template(prefix[1], c + 64);
    u128 mask = MASK, dpmask = (((u128)1 << dp) - 1) << 1;
    memcpy(c + 128, &mask, 16);
    memcpy(c + 144, &dpmask, 16);
    cfg.sync(XCL_BO_SYNC_BO_TO_DEVICE);

    std::vector<xrt::bo> out;
    std::vector<xrt::run> runs;
    for (int k = 0; k < cus; k++) {
        out.emplace_back(dev, (size_t)(maxrec + 1) * 32, krnl.group_id(1));
        runs.emplace_back(krnl);
        runs[k].set_arg(0, cfg);
        runs[k].set_arg(1, out[k]);
        runs[k].set_arg(3, steps);
        runs[k].set_arg(4, maxlen);
        runs[k].set_arg(5, maxrec);
    }

    double expect = 1.7725 * std::pow(2.0, NBITS / 2.0); // sqrt(pi * 2^n): two merges on average
    printf("target            : the first %d bits of SHA-1 equal for one message of each form\n", NBITS);
    printf("form A / form B   : \"%s\" / \"%s\" + 16-byte nonce\n", prefix[0].c_str(), prefix[1].c_str());
    printf("search            : %d kernels, 2^%d steps per call each, distinguished points: %d zero bits\n", cus, logsteps, dp);
    printf("expected work     : about 2^%.1f hashes\n", std::log2(expect));
    fflush(stdout);

    std::unordered_map<u128, Chain, Hash128> table;
    std::mt19937_64 rng(std::random_device{}());
    uint64_t hashes = 0, records = 0, merges = 0, same_form = 0, checked = 0, check_bad = 0, walked = 0;
    double card_time = 0;
    bool found = false;
    u128 X = 0, Y = 0;
    auto t0 = Clock::now();

    for (int round = 0; round < max_rounds && !found; round++) {
        auto r0 = Clock::now();
        for (int k = 0; k < cus; k++) {
            runs[k].set_arg(2, (uint64_t)rng());
            runs[k].start();
        }
        for (int k = 0; k < cus; k++) runs[k].wait();
        card_time += std::chrono::duration<double>(Clock::now() - r0).count();
        hashes += steps * cus;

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
                // Spot check of the hardware: walk the first chain of each buffer on the CPU.
                if (i == 1) {
                    u128 v = ch.start;
                    for (uint32_t s = 0; s < ch.len; s++) v = step(v);
                    checked++;
                    check_bad += v != end;
                }
                auto it = table.find(end);
                if (it == table.end()) { table.emplace(end, ch); continue; }
                if (it->second.start == ch.start) continue;
                u128 x, y;
                if (!locate(ch, it->second, x, y, walked)) continue;
                merges++;
                if (((x ^ y) & 1) == 0) { same_form++; continue; }
                X = (x & 1) ? y : x;
                Y = (x & 1) ? x : y;
                found = true;
            }
        }
        double el = std::chrono::duration<double>(Clock::now() - t0).count();
        printf("round %-4d        : 2^%.2f hashes, %.2f G hashes/s on the card, %lu points stored, %lu merges (%lu same form), %.0f s\n",
               round + 1, std::log2((double)hashes), hashes / card_time / 1e9, (unsigned long)table.size(),
               (unsigned long)merges, (unsigned long)same_form, el);
        fflush(stdout);
    }

    double el = std::chrono::duration<double>(Clock::now() - t0).count();
    printf("hardware check    : %lu chains re-walked on the CPU, %lu wrong\n", (unsigned long)checked, (unsigned long)check_bad);
    printf("total             : 2^%.2f hashes on the card in %.1f s (%.2f G hashes/s while running), %lu points, %lu CPU steps to locate\n",
           std::log2((double)hashes), el, hashes / card_time / 1e9, (unsigned long)records, (unsigned long)walked);
    if (!found) { printf("COLLIDER_NOT_FOUND\n"); return 1; }

    uint8_t ma[48], mb[48], da[20], db[20];
    message(X, ma);
    message(Y, mb);
    sha1(ma, 48, da);
    sha1(mb, 48, db);
    int same = 0; // leading digest bits that agree
    for (int b = 0; b < 160; b++) {
        if (((da[b / 8] ^ db[b / 8]) >> (7 - b % 8)) & 1) break;
        same++;
    }
    printf("message A         : \"%s\" || %s\n", prefix[0].c_str(), hex(ma + 32, 16).c_str());
    printf("message B         : \"%s\" || %s\n", prefix[1].c_str(), hex(mb + 32, 16).c_str());
    printf("SHA-1(A)          : %s\n", hex(da, 20).c_str());
    printf("SHA-1(B)          : %s\n", hex(db, 20).c_str());
    printf("leading equal bits: %d (wanted %d), checked with OpenSSL\n", same, NBITS);
    bool ok = same >= NBITS && memcmp(ma, mb, 48) != 0 && check_bad == 0;
    printf("%s\n", ok ? "COLLIDER_PASS" : "COLLIDER_FAIL");
    return ok ? 0 : 1;
}
