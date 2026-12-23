// collider: parallel collision search on (truncated) SHA-1, the engine behind a
// ColliderScript-style equivalence check.
//
// Goal: find messages x, y of two different forms A and B with
//     trunc_n(SHA1(A(x))) == trunc_n(SHA1(B(y)))
// using the distinguished-point method (van Oorschot, Wiener): every chain
//     v -> trunc_n(SHA1(T[v & 1](v)))
// walks pseudo-randomly through the n-bit values; T[0], T[1] are two one-block
// message templates into which v is inserted as nonce. A chain stops at a
// "distinguished" value (low d bits after the selector zero) and reports
// (start, end, length). Two chains ending in the same point have merged, and the
// host walks them again to find the two colliding messages.
//
// Hardware: the 80 SHA-1 rounds are unrolled into one pipeline. A chain needs its
// own result before it can take the next step, so SLOTS independent chains share the
// pipeline, one per clock cycle. Only distinguished points leave the card.
#include <ap_int.h>
#include <hls_stream.h>

typedef ap_uint<32> u32;
typedef ap_uint<64> u64;
typedef ap_uint<128> u128;
typedef ap_uint<256> u256;
typedef ap_uint<512> u512;

#define SLOTS 512 // must exceed the pipeline depth of the search loop

static inline u32 rotl(u32 x, int n) { return (x << n) | (x >> (32 - n)); }

// SHA-1 of one already padded 64-byte block; word i of the block in bits [32i+31:32i].
static ap_uint<160> sha1_block(u512 blk) {
#pragma HLS INLINE
    u32 w[80];
    for (int i = 0; i < 16; i++) {
#pragma HLS UNROLL
        w[i] = blk.range(32 * i + 31, 32 * i);
    }
    for (int i = 16; i < 80; i++) {
#pragma HLS UNROLL
        w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    u32 a = 0x67452301, b = 0xEFCDAB89, c = 0x98BADCFE, d = 0x10325476, e = 0xC3D2E1F0;
    for (int i = 0; i < 80; i++) {
#pragma HLS UNROLL
        u32 f, k;
        if (i < 20) { f = (b & c) | (~b & d); k = 0x5A827999; }
        else if (i < 40) { f = b ^ c ^ d; k = 0x6ED9EBA1; }
        else if (i < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC; }
        else { f = b ^ c ^ d; k = 0xCA62C1D6; }
        u32 t = rotl(a, 5) + f + e + k + w[i];
        e = d; d = c; c = rotl(b, 30); b = a; a = t;
    }
    ap_uint<160> h;
    h.range(31, 0) = u32(a + 0x67452301);
    h.range(63, 32) = u32(b + 0xEFCDAB89);
    h.range(95, 64) = u32(c + 0x98BADCFE);
    h.range(127, 96) = u32(d + 0x10325476);
    h.range(159, 128) = u32(e + 0xC3D2E1F0);
    return h;
}

// One step of the walk. The nonce goes into words 8..11 of the chosen template.
// The next value is the first four digest words, truncated by mask.
static u128 step(u128 v, u512 t0, u512 t1, u128 mask) {
#pragma HLS INLINE
    u512 blk = v[0] ? t1 : t0;
    blk.range(32 * 12 - 1, 32 * 8) = v;
    ap_uint<160> h = sha1_block(blk);
    return u128(h.range(127, 0)) & mask;
}

struct rec_t { u256 d; bool last; };

static void search(u512 t0, u512 t1, u128 mask, u128 dpmask, u64 seed, u64 steps, u32 maxlen,
                   hls::stream<rec_t> &out) {
    static u128 cur[SLOTS];
    static u128 start[SLOTS];
    static u32 len[SLOTS];
#pragma HLS DEPENDENCE variable = cur inter false
#pragma HLS DEPENDENCE variable = start inter false
#pragma HLS DEPENDENCE variable = len inter false
    u64 fresh = seed; // start values: seed, seed + C, seed + 2C, ... (C odd, so all distinct)
    for (u64 i = 0; i < steps + SLOTS; i++) {
#pragma HLS PIPELINE II = 1
        ap_uint<9> s = i.range(8, 0);
        bool init = i < SLOTS;
        u128 nv = u128(fresh) & mask;
        u128 v = cur[s], st = start[s];
        u32 l = len[s];
        if (init) {
            cur[s] = nv; start[s] = nv; len[s] = 0;
            fresh += 0x9E3779B97F4A7C15ull;
        } else {
            u128 nx = step(v, t0, t1, mask);
            bool dp = (nx & dpmask) == 0;
            bool dead = l >= maxlen;
            if (dp) {
                rec_t r;
                r.d.range(127, 0) = st;
                r.d.range(255, 128) = nx;
                // the length travels in the unused top bits of the 128-bit fields
                r.d.range(127, 96) = l + 1;
                r.last = false;
                out.write(r);
            }
            if (dp || dead) {
                cur[s] = nv; start[s] = nv; len[s] = 0;
                fresh += 0x9E3779B97F4A7C15ull;
            } else {
                cur[s] = nx; len[s] = l + 1;
            }
        }
    }
    rec_t e; e.d = 0; e.last = true;
    out.write(e);
}

static void load(const u512 *cfg, u512 &t0, u512 &t1, u128 &mask, u128 &dpmask) {
    u512 m = cfg[2];
    t0 = cfg[0];
    t1 = cfg[1];
    mask = m.range(127, 0);
    dpmask = m.range(255, 128);
}

// out[0] receives the number of records, the records follow from out[1].
static void store(hls::stream<rec_t> &in, u256 *out, unsigned int maxrec) {
    unsigned int n = 0;
    for (;;) {
#pragma HLS PIPELINE II = 1
        rec_t r = in.read();
        if (r.last) break;
        if (n < maxrec) { out[n + 1] = r.d; n++; }
    }
    out[0] = n;
}

extern "C" {
// cfg[0], cfg[1]: the two message templates (padded 64-byte SHA-1 blocks, big-endian
//                 words, word i in bits [32i+31:32i]); words 8..11 are overwritten
// cfg[2]:         bits 127:0 value mask (n low bits set, n <= 96),
//                 bits 255:128 distinguished-point mask
// out:            out[0] = number of records, then records
//                 {start[95:0], length[127:96], end[223:128]}
void collider(const u512 *cfg, u256 *out, unsigned long seed, unsigned long steps,
              unsigned int maxlen, unsigned int maxrec) {
#pragma HLS INTERFACE m_axi port = cfg offset = slave bundle = gmem
#pragma HLS INTERFACE m_axi port = out offset = slave bundle = gmem
#pragma HLS INTERFACE s_axilite port = seed
#pragma HLS INTERFACE s_axilite port = steps
#pragma HLS INTERFACE s_axilite port = maxlen
#pragma HLS INTERFACE s_axilite port = maxrec
#pragma HLS INTERFACE s_axilite port = return
#pragma HLS DATAFLOW
    u512 t0, t1;
    u128 mask, dpmask;
    hls::stream<rec_t> q("q");
#pragma HLS STREAM variable = q depth = 512
    load(cfg, t0, t1, mask, dpmask);
    search(t0, t1, mask, dpmask, seed, steps, maxlen, q);
    store(q, out, maxrec);
}
}
