// sha256_batch: SHA-256 of n independent 32-byte messages, one per clock cycle.
//
// in[i]  : message i, byte j of the message in bits [8j+7:8j]
// out[i] : digest i in the same byte order (as hashlib's .digest())
//
// A 32-byte message fits in one SHA-256 block (message, 0x80, zeros, length 256),
// so each hash is one pass through the 64 rounds. The rounds are unrolled inside a
// pipelined loop: the tool builds a 64-round pipeline that accepts a new message
// every cycle.
#include <ap_int.h>

typedef ap_uint<32> u32;
typedef ap_uint<256> u256;

static const u32 K[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};

static const u32 H0[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                          0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};

static inline u32 rotr(u32 x, int n) { return (x >> n) | (x << (32 - n)); }

static u256 sha256_32(u256 msg) {
#pragma HLS INLINE
    u32 w[64];
    for (int i = 0; i < 8; i++) {
#pragma HLS UNROLL
        // big-endian word from message bytes 4i .. 4i+3
        w[i] = (u32(msg.range(32 * i + 7, 32 * i)) << 24) | (u32(msg.range(32 * i + 15, 32 * i + 8)) << 16) |
               (u32(msg.range(32 * i + 23, 32 * i + 16)) << 8) | u32(msg.range(32 * i + 31, 32 * i + 24));
    }
    w[8] = 0x80000000;
    for (int i = 9; i < 15; i++) {
#pragma HLS UNROLL
        w[i] = 0;
    }
    w[15] = 256;
    for (int i = 16; i < 64; i++) {
#pragma HLS UNROLL
        u32 s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        u32 s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    u32 a = H0[0], b = H0[1], c = H0[2], d = H0[3], e = H0[4], f = H0[5], g = H0[6], h = H0[7];
    for (int i = 0; i < 64; i++) {
#pragma HLS UNROLL
        u32 S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        u32 ch = (e & f) ^ (~e & g);
        u32 t1 = h + S1 + ch + K[i] + w[i];
        u32 S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        u32 maj = (a & b) ^ (a & c) ^ (b & c);
        u32 t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    u32 r[8] = {u32(a + H0[0]), u32(b + H0[1]), u32(c + H0[2]), u32(d + H0[3]),
                u32(e + H0[4]), u32(f + H0[5]), u32(g + H0[6]), u32(h + H0[7])};
    u256 out;
    for (int i = 0; i < 8; i++) {
#pragma HLS UNROLL
        out.range(32 * i + 7, 32 * i) = r[i].range(31, 24);
        out.range(32 * i + 15, 32 * i + 8) = r[i].range(23, 16);
        out.range(32 * i + 23, 32 * i + 16) = r[i].range(15, 8);
        out.range(32 * i + 31, 32 * i + 24) = r[i].range(7, 0);
    }
    return out;
}

extern "C" {
void sha256_batch(const u256 *in, u256 *out, unsigned int n) {
#pragma HLS INTERFACE m_axi port = in offset = slave bundle = gmem0 max_read_burst_length = 64
#pragma HLS INTERFACE m_axi port = out offset = slave bundle = gmem1 max_write_burst_length = 64
#pragma HLS INTERFACE s_axilite port = n
#pragma HLS INTERFACE s_axilite port = return
    for (unsigned int i = 0; i < n; i++) {
#pragma HLS PIPELINE II = 1
        out[i] = sha256_32(in[i]);
    }
}
}
