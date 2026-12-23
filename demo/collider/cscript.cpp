// cscript: the search of the ColliderScript prover (ePrint 2024/1802, Algorithm 3).
//
// It looks for a collision between the two sides of the covenant's equivalence check:
//
//   f(x) = D.Gen(w, t)   w, a 33-bit Script number, hashed ||t|| = 70 times; step i uses
//                        SHA-1 if t_i = 0 and RIPEMD-160 if t_i = 1
//   g(x) = SHA1(G || s)  where (G, s) is the Schnorr signature with key 1 and nonce 1 on
//                        the transaction that carries x in an OP_RETURN output:
//                        s = 1 + SHA256_challenge(G || G || TapSighash(tx)) mod n
//
//   h(x) = f(x) if the first c bits of x are zero, g(x) otherwise
//
// Chains x -> h(x) are walked until a distinguished point, as in the paper. x is the
// first NBITS (32..96) bits of the 160-bit result; with a 160-bit x this is the real
// thing, and the paper tests its own algorithm on truncated hashes in the same way.
//
// Hardware: one unrolled SHA-256, one SHA-1 and one RIPEMD-160 compression pipeline
// side by side. One h needs several compressions in a row (70 for f, 6 for g), so each
// chain passes through the pipeline once per compression and keeps a phase counter;
// SLOTS chains take turns, one per clock cycle.
//
//   g, phase 0: SHA-256   last block of the transaction outputs (holds x) -> sha_outputs
//      phase 1: SHA-256   4th block of the signature message (holds sha_outputs)
//      phase 2: SHA-256   5th block of the signature message              -> sighash
//      phase 3: SHA-256   challenge hash; then + 1 mod n                  -> s
//      phase 4: SHA-1     G || s
//      phase 5: SHA-1     padding block                                   -> g(x)
//   f, phase i: SHA-1 or RIPEMD-160 of the previous result (of w for i = 0)
#include <ap_int.h>
#include <hls_stream.h>

typedef ap_uint<32> u32;
typedef ap_uint<64> u64;
typedef ap_uint<96> u96;
typedef ap_uint<160> u160;
typedef ap_uint<256> u256;
typedef ap_uint<512> u512;

#define SLOTS 512 // must exceed the pipeline depth of the search loop
#define W(v, i) (v).range(32 * (i) + 31, 32 * (i))

static inline u32 rotl(u32 x, int n) { return (x << n) | (x >> (32 - n)); }
static inline u32 rotr(u32 x, int n) { return (x >> n) | (x << (32 - n)); }
static inline u32 bswap(u32 x) { return (x << 24) | ((x << 8) & 0x00ff0000) | ((x >> 8) & 0x0000ff00) | (x >> 24); }

static const u32 K256[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};

// SHA-256 compression. Chaining value and block: word i in bits [32i+31:32i].
static u256 sha256_c(u256 cv, u512 blk) {
#pragma HLS INLINE
    u32 w[64];
    for (int i = 0; i < 16; i++) {
#pragma HLS UNROLL
        w[i] = W(blk, i);
    }
    for (int i = 16; i < 64; i++) {
#pragma HLS UNROLL
        u32 s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        u32 s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    u32 a = W(cv, 0), b = W(cv, 1), c = W(cv, 2), d = W(cv, 3), e = W(cv, 4), f = W(cv, 5), g = W(cv, 6), h = W(cv, 7);
    for (int i = 0; i < 64; i++) {
#pragma HLS UNROLL
        u32 t1 = h + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + K256[i] + w[i];
        u32 t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    u256 o;
    W(o, 0) = u32(W(cv, 0) + a); W(o, 1) = u32(W(cv, 1) + b); W(o, 2) = u32(W(cv, 2) + c); W(o, 3) = u32(W(cv, 3) + d);
    W(o, 4) = u32(W(cv, 4) + e); W(o, 5) = u32(W(cv, 5) + f); W(o, 6) = u32(W(cv, 6) + g); W(o, 7) = u32(W(cv, 7) + h);
    return o;
}

static const u32 IV160[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};

// SHA-1 compression.
static u160 sha1_c(u160 cv, u512 blk) {
#pragma HLS INLINE
    u32 w[80];
    for (int i = 0; i < 16; i++) {
#pragma HLS UNROLL
        w[i] = W(blk, i);
    }
    for (int i = 16; i < 80; i++) {
#pragma HLS UNROLL
        w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    u32 a = W(cv, 0), b = W(cv, 1), c = W(cv, 2), d = W(cv, 3), e = W(cv, 4);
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
    u160 o;
    W(o, 0) = u32(W(cv, 0) + a); W(o, 1) = u32(W(cv, 1) + b); W(o, 2) = u32(W(cv, 2) + c);
    W(o, 3) = u32(W(cv, 3) + d); W(o, 4) = u32(W(cv, 4) + e);
    return o;
}

static const int RL[80] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 7, 4, 13, 1, 10, 6, 15, 3, 12, 0, 9, 5, 2, 14, 11, 8,
                           3, 10, 14, 4, 9, 15, 8, 1, 2, 7, 0, 6, 13, 11, 5, 12, 1, 9, 11, 10, 0, 8, 12, 4, 13, 3, 7, 15, 14, 5, 6, 2,
                           4, 0, 5, 9, 7, 12, 2, 10, 14, 1, 3, 8, 11, 6, 15, 13};
static const int RR[80] = {5, 14, 7, 0, 9, 2, 11, 4, 13, 6, 15, 8, 1, 10, 3, 12, 6, 11, 3, 7, 0, 13, 5, 10, 14, 15, 8, 12, 4, 9, 1, 2,
                           15, 5, 1, 3, 7, 14, 6, 9, 11, 8, 12, 2, 10, 0, 4, 13, 8, 6, 4, 1, 3, 11, 15, 0, 5, 12, 2, 13, 9, 7, 10, 14,
                           12, 15, 10, 4, 1, 5, 8, 7, 6, 2, 13, 14, 0, 3, 9, 11};
static const int SL[80] = {11, 14, 15, 12, 5, 8, 7, 9, 11, 13, 14, 15, 6, 7, 9, 8, 7, 6, 8, 13, 11, 9, 7, 15, 7, 12, 15, 9, 11, 7, 13, 12,
                           11, 13, 6, 7, 14, 9, 13, 15, 14, 8, 13, 6, 5, 12, 7, 5, 11, 12, 14, 15, 14, 15, 9, 8, 9, 14, 5, 6, 8, 6, 5, 12,
                           9, 15, 5, 11, 6, 8, 13, 12, 5, 12, 13, 14, 11, 8, 5, 6};
static const int SR[80] = {8, 9, 9, 11, 13, 15, 15, 5, 7, 7, 8, 11, 14, 14, 12, 6, 9, 13, 15, 7, 12, 8, 9, 11, 7, 7, 12, 7, 6, 15, 13, 11,
                           9, 7, 15, 11, 8, 6, 6, 14, 12, 13, 5, 14, 13, 13, 7, 5, 15, 5, 8, 11, 14, 14, 6, 14, 6, 9, 12, 9, 12, 5, 15, 8,
                           8, 5, 12, 9, 12, 5, 14, 6, 8, 13, 6, 5, 15, 13, 11, 11};

// RIPEMD-160 of one padded block, from the standard initial value. Block words are
// little-endian; the result has digest bytes 4i..4i+3 in bits [32i+31:32i], lowest first.
static u160 rmd160_c(u512 blk) {
#pragma HLS INLINE
    u32 x[16];
    for (int i = 0; i < 16; i++) {
#pragma HLS UNROLL
        x[i] = W(blk, i);
    }
    u32 al = IV160[0], bl = IV160[1], cl = IV160[2], dl = IV160[3], el = IV160[4];
    u32 ar = IV160[0], br = IV160[1], cr = IV160[2], dr = IV160[3], er = IV160[4];
    for (int j = 0; j < 80; j++) {
#pragma HLS UNROLL
        u32 fl, kl, fr, kr;
        if (j < 16) { fl = bl ^ cl ^ dl; kl = 0; fr = br ^ (cr | ~dr); kr = 0x50A28BE6; }
        else if (j < 32) { fl = (bl & cl) | (~bl & dl); kl = 0x5A827999; fr = (br & dr) | (cr & ~dr); kr = 0x5C4DD124; }
        else if (j < 48) { fl = (bl | ~cl) ^ dl; kl = 0x6ED9EBA1; fr = (br | ~cr) ^ dr; kr = 0x6D703EF3; }
        else if (j < 64) { fl = (bl & dl) | (cl & ~dl); kl = 0x8F1BBCDC; fr = (br & cr) | (~br & dr); kr = 0x7A6D76E9; }
        else { fl = bl ^ (cl | ~dl); kl = 0xA953FD4E; fr = br ^ cr ^ dr; kr = 0; }
        u32 tl = rotl(al + fl + x[RL[j]] + kl, SL[j]) + el;
        al = el; el = dl; dl = rotl(cl, 10); cl = bl; bl = tl;
        u32 tr = rotl(ar + fr + x[RR[j]] + kr, SR[j]) + er;
        ar = er; er = dr; dr = rotl(cr, 10); cr = br; br = tr;
    }
    u160 o;
    W(o, 0) = u32(IV160[1] + cl + dr);
    W(o, 1) = u32(IV160[2] + dl + er);
    W(o, 2) = u32(IV160[3] + el + ar);
    W(o, 3) = u32(IV160[4] + al + br);
    W(o, 4) = u32(IV160[0] + bl + cr);
    return o;
}

// e + 1 mod n for the secp256k1 group order n. Words: the most significant first.
// Done in 64-bit limbs so that no carry chain is longer than 64 bits.
static u256 inc_mod_n(u256 e) {
#pragma HLS INLINE
    static const u64 N[4] = {0xBFD25E8CD0364141ull, 0xBAAEDCE6AF48A03Bull, 0xFFFFFFFFFFFFFFFEull, 0xFFFFFFFFFFFFFFFFull};
    u64 l[4]; // l[0] least significant
    for (int k = 0; k < 4; k++) {
#pragma HLS UNROLL
        l[k] = (u64(W(e, 6 - 2 * k)) << 32) | u64(W(e, 7 - 2 * k));
    }
    u64 t[4];
    bool cy = true;
    for (int k = 0; k < 4; k++) {
#pragma HLS UNROLL
        t[k] = l[k] + (cy ? 1 : 0);
        cy = cy && l[k] == 0xFFFFFFFFFFFFFFFFull;
    }
    // t (with carry cy) >= n ?  e < 2^256 < 2n, so one subtraction is enough
    bool ge = true; // equal so far, scanning from the top
    bool decided = false;
    for (int k = 3; k >= 0; k--) {
#pragma HLS UNROLL
        if (!decided && t[k] != N[k]) { ge = t[k] > N[k]; decided = true; }
    }
    ge = ge || cy;
    u64 r[4];
    bool bw = false;
    for (int k = 0; k < 4; k++) {
#pragma HLS UNROLL
        ap_uint<65> d = ap_uint<65>(t[k]) - ap_uint<65>(N[k]) - (bw ? 1 : 0);
        r[k] = d.range(63, 0);
        bw = d[64];
    }
    u256 o;
    for (int k = 0; k < 4; k++) {
#pragma HLS UNROLL
        u64 v = ge ? r[k] : t[k];
        W(o, 6 - 2 * k) = v.range(63, 32);
        W(o, 7 - 2 * k) = v.range(31, 0);
    }
    return o;
}

struct cfg_t {
    u512 tO1, tS3, tS4;  // block templates: outputs block 2, signature message blocks 4 and 5
    u256 midO, midS, midC; // SHA-256 states before those blocks and before the challenge's last block
    u256 gx;             // x coordinate of G, 8 big-endian words
    u96 mask, dpmask, fmask;
    ap_uint<70> tkey;
    ap_uint<7> tlen;
    ap_uint<5> c;
};

struct rec_t { u256 d; bool last; };

static void load(const u512 *cfg, cfg_t &o) {
    u512 a = cfg[3], b = cfg[4], m = cfg[5];
    o.tO1 = cfg[0];
    o.tS3 = cfg[1];
    o.tS4 = cfg[2];
    o.midO = a.range(255, 0);
    o.midS = a.range(511, 256);
    o.midC = b.range(255, 0);
    o.gx = b.range(511, 256);
    o.mask = m.range(95, 0);
    o.dpmask = m.range(223, 128);
    o.fmask = m.range(351, 256);
    o.tkey = m.range(453, 384);
    o.tlen = m.range(486, 480);
    o.c = m.range(492, 488);
}

static void search(cfg_t cf, u64 seed, u64 steps, u32 maxlen, bool resume, hls::stream<rec_t> &out) {
    static u96 cur[SLOTS];   // the chain value x whose h is being computed
    static u96 start[SLOTS];
    static u32 len[SLOTS];   // h evaluations since the start value
    static ap_uint<7> phs[SLOTS];
    static u256 wrk[SLOTS];  // result of the previous phase
#pragma HLS DEPENDENCE variable = cur inter false
#pragma HLS DEPENDENCE variable = start inter false
#pragma HLS DEPENDENCE variable = len inter false
#pragma HLS DEPENDENCE variable = phs inter false
#pragma HLS DEPENDENCE variable = wrk inter false
    // Start values: seed, seed + C, seed + 2C, ... (C odd, so all distinct). With resume
    // set, the chains left unfinished by the previous call are continued instead.
    static u64 fresh;
    if (!resume) fresh = seed;
    for (u64 i = 0; i < steps + SLOTS; i++) {
#pragma HLS PIPELINE II = 1
        ap_uint<9> s = i.range(8, 0);
        bool init = !resume && i < SLOTS;
        u96 nv = u96(fresh) & cf.mask;
        u96 x = cur[s], st = start[s];
        u32 l = len[s];
        ap_uint<7> ph = phs[s];
        u256 wk = wrk[s];
        bool isf = (x & cf.fmask) == 0;

        // ---- f: witness (w, t) from x, and the message of this step
        u96 xb = (u96(W(x, 0)) << 64) | (u96(W(x, 1)) << 32) | u96(W(x, 2)); // first digest bit on top
        u96 y = xb << cf.c;
        ap_uint<33> w = y.range(95, 63);
        ap_uint<70> tv = cf.tkey;
        for (int j = 0; j < 63; j++) {
#pragma HLS UNROLL
            tv[j] = cf.tkey[j] ^ y[62 - j];
        }
        bool tb = tv[ph];
        // message words in little-endian form, the 0x80 padding byte, and the length in bits
        u32 m[6], mlen;
        if (ph == 0) { // w as a Script number: little-endian, minimal, top bit free
            ap_uint<3> nb = w == 0 ? 0 : w < 0x80 ? 1 : w < 0x8000 ? 2 : w < 0x800000 ? 3 : w < 0x80000000u ? 4 : 5;
            u64 mm = u64(w) | (u64(0x80) << (8 * nb));
            m[0] = mm.range(31, 0); m[1] = mm.range(63, 32); m[2] = 0; m[3] = 0; m[4] = 0; m[5] = 0;
            mlen = 8 * nb;
        } else {
            for (int k = 0; k < 5; k++) {
#pragma HLS UNROLL
                m[k] = W(wk, k);
            }
            m[5] = 0x80;
            mlen = 160;
        }
        u512 bF1 = 0, bFR = 0;
        for (int k = 0; k < 6; k++) {
#pragma HLS UNROLL
            W(bF1, k) = bswap(m[k]);
            W(bFR, k) = m[k];
        }
        W(bF1, 15) = mlen;
        W(bFR, 14) = mlen;

        // ---- g: the SHA-256 block of this phase
        u512 b256;
        u256 cv256;
        if (ph == 0) {
            b256 = cf.tO1;
            W(b256, 6) = W(x, 0); W(b256, 7) = W(x, 1); W(b256, 8) = W(x, 2);
            cv256 = cf.midO;
        } else if (ph == 1) { // sha_outputs sits at bytes 10..41 of this block
            b256 = cf.tS3;
            W(b256, 2) = (W(cf.tS3, 2) & 0xffff0000) | (W(wk, 0) >> 16);
            for (int k = 0; k < 7; k++) {
#pragma HLS UNROLL
                W(b256, 3 + k) = (W(wk, k) << 16) | (W(wk, k + 1) >> 16);
            }
            W(b256, 10) = (W(wk, 7) << 16) | (W(cf.tS3, 10) & 0x0000ffff);
            cv256 = cf.midS;
        } else if (ph == 2) {
            b256 = cf.tS4;
            cv256 = wk;
        } else { // challenge: the sighash, padding, length of 160 bytes
            b256 = 0;
            b256.range(255, 0) = wk;
            W(b256, 8) = 0x80000000;
            W(b256, 15) = 1280;
            cv256 = cf.midC;
        }

        // ---- the SHA-1 block: f step, or G || s, or its padding block
        u512 b1;
        u160 cv1;
        for (int k = 0; k < 5; k++) {
#pragma HLS UNROLL
            W(cv1, k) = IV160[k];
        }
        if (isf) {
            b1 = bF1;
        } else if (ph == 4) {
            b1.range(255, 0) = cf.gx;
            b1.range(511, 256) = wk;
        } else {
            b1 = 0;
            W(b1, 0) = 0x80000000;
            W(b1, 15) = 512;
            cv1 = wk.range(159, 0);
        }

        u256 r256 = sha256_c(cv256, b256);
        u160 r1 = sha1_c(cv1, b1);
        u160 rr = rmd160_c(bFR);

        // ---- what this pass produced
        bool done;
        u256 nwk = 0;
        u160 dg; // a finished h(x), digest words big-endian
        if (isf) {
            u160 d; // digest bytes in little-endian words
            for (int k = 0; k < 5; k++) {
#pragma HLS UNROLL
                W(d, k) = tb ? u32(W(rr, k)) : bswap(W(r1, k));
                W(dg, k) = bswap(W(d, k));
            }
            nwk.range(159, 0) = d;
            done = ph == cf.tlen - 1;
        } else {
            if (ph == 3) nwk = inc_mod_n(r256);
            else if (ph == 4) nwk.range(159, 0) = r1;
            else nwk = r256;
            dg = r1;
            done = ph == 5;
        }
        u96 nx = u96(dg.range(95, 0)) & cf.mask;

        if (init) {
            cur[s] = nv; start[s] = nv; len[s] = 0; phs[s] = 0;
            fresh += 0x9E3779B97F4A7C15ull;
        } else if (!done) {
            phs[s] = ph + 1;
            wrk[s] = nwk;
        } else {
            bool dp = (nx & cf.dpmask) == 0;
            bool dead = l + 1 >= maxlen;
            if (dp) {
                rec_t r;
                r.d = 0;
                r.d.range(95, 0) = st;
                r.d.range(127, 96) = l + 1;
                r.d.range(223, 128) = nx;
                r.last = false;
                out.write(r);
            }
            if (dp || dead) {
                cur[s] = nv; start[s] = nv; len[s] = 0;
                fresh += 0x9E3779B97F4A7C15ull;
            } else {
                cur[s] = nx; len[s] = l + 1;
            }
            phs[s] = 0;
        }
    }
    rec_t e;
    e.d = 0;
    e.last = true;
    out.write(e);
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
// cfg[0..5]: see cslib.py, Params.config()
// out:       out[0] = number of records, then records
//            {start[95:0], length[127:96], end[223:128]}
// steps:     number of pipeline passes (compressions), not of h evaluations
// resume:    0 starts new chains from seed; 1 continues the chains of the previous call
//            (same cfg), so that no work is lost at the end of a call
void cscript(const u512 *cfg, u256 *out, unsigned long seed, unsigned long steps, unsigned int maxlen,
             unsigned int maxrec, unsigned int resume) {
#pragma HLS INTERFACE m_axi port = cfg offset = slave bundle = gmem
#pragma HLS INTERFACE m_axi port = out offset = slave bundle = gmem
#pragma HLS INTERFACE s_axilite port = seed
#pragma HLS INTERFACE s_axilite port = steps
#pragma HLS INTERFACE s_axilite port = maxlen
#pragma HLS INTERFACE s_axilite port = maxrec
#pragma HLS INTERFACE s_axilite port = resume
#pragma HLS INTERFACE s_axilite port = return
#pragma HLS DATAFLOW
    cfg_t cf;
    hls::stream<rec_t> q("q");
#pragma HLS STREAM variable = q depth = 512
    load(cfg, cf);
    search(cf, seed, steps, maxlen, resume != 0, q);
    store(q, out, maxrec);
}
}
