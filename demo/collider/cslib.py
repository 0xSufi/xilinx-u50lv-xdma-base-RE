# Reference model of the ColliderScript prover (ePrint 2024/1802, Algorithm 3) and
# builder of the configuration the cscript kernel needs.
#
#   h(x) = f(x)  if the first c bits of x are zero
#          g(x)  otherwise
#   f(x) = D.Gen(w, t): w hashed ||t|| times, step i with SHA-1 (t_i = 0) or RIPEMD-160 (t_i = 1)
#   g(x) = SHA1(G || s),  s = SchnorrHash(TxGrind(tx, x)) + 1 mod n
#
# x is the first NBITS bits of the 160-bit result (the paper's own experiment truncates
# the same way, to 40 bits). With NBITS = 160 a collision f(x) = g(x') is exactly the
# witness the covenant asks for: (w, t) and the signature G || s.
#
# Everything here uses hashlib on whole messages. The kernel works from midstates and
# block templates instead, so agreement between the two checks the templates as well.
import hashlib, struct

N_SECP = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
GX = bytes.fromhex("79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798")
W_BITS = 33          # ||w|| in the paper
T_BITS = 70          # ||t|| in the paper
XBITS = 96           # width of the chain value in the kernel

def sha256(b): return hashlib.sha256(b).digest()
def sha1(b): return hashlib.sha1(b).digest()
def rmd160(b): return hashlib.new("ripemd160", b).digest()
def tagged(tag, b):
    t = sha256(tag.encode())
    return sha256(t + t + b)
def compact(n):
    assert n < 253
    return bytes([n])

# ---------------------------------------------------------------- SHA-256 compression
def _isqrt_frac(p): # first 32 fractional bits of sqrt(p)
    import math
    return math.isqrt(p << 64) & 0xFFFFFFFF
def _icbrt_frac(p):
    lo, hi = 0, 1 << 44
    v = p << 96
    while lo < hi:
        m = (lo + hi + 1) // 2
        if m * m * m <= v: lo = m
        else: hi = m - 1
    return lo & 0xFFFFFFFF
def _primes(n):
    out, k = [], 2
    while len(out) < n:
        if all(k % q for q in out): out.append(k)
        k += 1
    return out
K256 = [_icbrt_frac(p) for p in _primes(64)]
IV256 = [_isqrt_frac(p) for p in _primes(8)]

def sha256_compress(cv, block):
    r = lambda x, n: ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF
    w = list(struct.unpack(">16I", block))
    for i in range(16, 64):
        s0 = r(w[i - 15], 7) ^ r(w[i - 15], 18) ^ (w[i - 15] >> 3)
        s1 = r(w[i - 2], 17) ^ r(w[i - 2], 19) ^ (w[i - 2] >> 10)
        w.append((w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF)
    a, b, c, d, e, f, g, h = cv
    for i in range(64):
        t1 = (h + (r(e, 6) ^ r(e, 11) ^ r(e, 25)) + ((e & f) ^ (~e & g)) + K256[i] + w[i]) & 0xFFFFFFFF
        t2 = ((r(a, 2) ^ r(a, 13) ^ r(a, 22)) + ((a & b) ^ (a & c) ^ (b & c))) & 0xFFFFFFFF
        h, g, f, e, d, c, b, a = g, f, e, (d + t1) & 0xFFFFFFFF, c, b, a, (t1 + t2) & 0xFFFFFFFF
    return [(x + y) & 0xFFFFFFFF for x, y in zip(cv, (a, b, c, d, e, f, g, h))]

def midstate(prefix):
    assert len(prefix) % 64 == 0
    cv = IV256
    for i in range(0, len(prefix), 64): cv = sha256_compress(cv, prefix[i:i + 64])
    return cv

def pad_tail(msg, done):
    """The padded blocks of msg that follow its first `done` bytes."""
    p = msg + b"\x80" + bytes((55 - len(msg)) % 64) + struct.pack(">Q", 8 * len(msg))
    return p[done:]

# ---------------------------------------------------------------- the transaction
class Tx:
    """One-input Taproot script-path spend whose last output is OP_RETURN <20 bytes>;
    the first 12 of those bytes are the grinding value."""
    def __init__(self):
        self.version = 2
        self.locktime = 0
        self.prev_txid = sha256(b"ColliderScript demo: the coin locked by the covenant")
        self.prev_vout = 0
        self.prev_amount = 100_000
        self.sequence = 0xFFFFFFFD
        # the leaf this demo signs for: <G> OP_CHECKSIG (the paper's full covenant script
        # needs SHA-1 and RIPEMD-160 written in Small Script, which does not exist yet)
        self.leaf_script = bytes([0x20]) + GX + bytes([0xAC])
        self.leaf_hash = tagged("TapLeaf", bytes([0xC0]) + compact(len(self.leaf_script)) + self.leaf_script)
        # the coin being spent: Taproot output with an unspendable internal key (the point H
        # of BIP-341) and this one leaf
        import coincurve
        self.internal = bytes.fromhex("50929b74c1a04954b78b4b6035e97a5e078a5a0f28ec96d547bfee9ace803ac0")
        q = coincurve.PublicKey(b"\x02" + self.internal).add(tagged("TapTweak", self.internal + self.leaf_hash)).format()
        self.out_parity, self.out_key = q[0] & 1, q[1:]
        self.prev_spk = bytes([0x51, 0x20]) + self.out_key
        self.out_fixed = [
            (60_000, bytes([0x51, 0x20]) + sha256(b"ColliderScript demo: payment output")),       # P2TR, 43 bytes
            (39_000, bytes([0x76, 0xA9, 0x14]) + sha256(b"ColliderScript demo: change")[:20] + bytes([0x88, 0xAC])),  # P2PKH, 34 bytes
        ]
        self.tail = b"collider"  # the 8 bytes after the grinding value

    def outputs(self, rho12):
        assert len(rho12) == 12
        b = b""
        for amount, spk in self.out_fixed: b += struct.pack("<Q", amount) + compact(len(spk)) + spk
        spk = bytes([0x6A, 0x14]) + rho12 + self.tail
        return b + struct.pack("<Q", 0) + compact(len(spk)) + spk

    def sigmsg_prefix(self):
        """Epoch byte and SigMsg up to, not including, sha_outputs."""
        spk = self.prev_spk
        return (b"\x00" + b"\x00" + struct.pack("<II", self.version, self.locktime)
                + sha256(self.prev_txid + struct.pack("<I", self.prev_vout))
                + sha256(struct.pack("<Q", self.prev_amount))
                + sha256(compact(len(spk)) + spk)
                + sha256(struct.pack("<I", self.sequence)))

    def sigmsg_suffix(self):
        return bytes([0x02]) + struct.pack("<I", 0) + self.leaf_hash + b"\x00" + struct.pack("<I", 0xFFFFFFFF)

    def sighash(self, rho12):
        return tagged("TapSighash", self.sigmsg_prefix() + sha256(self.outputs(rho12)) + self.sigmsg_suffix())

def schnorr_s(msg32):
    """s of the signature (R, s) = (G, 1 + e) made with private key 1 and nonce 1."""
    e = int.from_bytes(tagged("BIP0340/challenge", GX + GX + msg32), "big") % N_SECP
    return ((e + 1) % N_SECP).to_bytes(32, "big")

# ---------------------------------------------------------------- chain values
# A chain value is the first NBITS bits of a digest. Kernel layout: digest words
# (big-endian) w0 | w1 << 32 | w2 << 64. "Bit string" order: bit 0 = top bit of byte 0.
def value_mask(nbits):
    assert nbits % 8 == 0 and 32 <= nbits <= XBITS
    m = 0
    for j in range(nbits // 8): m |= 0xFF << (32 * (j // 4) + 8 * (3 - j % 4))
    return m
def from_digest(d, nbits):
    w = struct.unpack(">3I", d[:12])
    return (w[0] | w[1] << 32 | w[2] << 64) & value_mask(nbits)
def to_bytes12(v):
    return struct.pack(">3I", v & 0xFFFFFFFF, (v >> 32) & 0xFFFFFFFF, (v >> 64) & 0xFFFFFFFF)
def bitstring(v):
    """The value as a 96-bit integer whose top bit is the first digest bit."""
    return int.from_bytes(to_bytes12(v), "big")

def scriptnum(n):
    """Minimal Script number encoding of n >= 0 (little-endian, top bit is the sign)."""
    b = b""
    while n: b += bytes([n & 0xFF]); n >>= 8
    if b and b[-1] & 0x80: b += b"\x00"
    return b

class Params:
    def __init__(self, tx, nbits, c, dpbits, tlen=T_BITS, tkey=None):
        self.tx, self.nbits, self.c, self.dpbits, self.tlen = tx, nbits, c, dpbits, tlen
        # t = (bits of x after w, zero-extended) xor tkey: with a short x there are fewer
        # than ||t|| bits left, so a fixed key fills the rest (any t is a valid witness)
        self.tkey = tkey if tkey is not None else int.from_bytes(sha256(b"ColliderScript demo: t key"), "big") & ((1 << tlen) - 1)
        self.mask = value_mask(nbits)
        self.fmask = from_digest((((1 << c) - 1) << (160 - c)).to_bytes(20, "big"), XBITS)
        # distinguished: the last dpbits bits of the truncated value are zero
        self.dpmask = from_digest((((1 << dpbits) - 1) << (160 - nbits)).to_bytes(20, "big"), XBITS)

    def is_f(self, v): return (v & self.fmask) == 0
    def is_dp(self, v): return (v & self.dpmask) == 0

    def witness(self, v):
        """(w, t) for a value on the f side; t as a list of bits."""
        y = (bitstring(v) << self.c) & ((1 << XBITS) - 1)
        w = y >> (XBITS - W_BITS)
        raw = y & ((1 << (XBITS - W_BITS)) - 1)          # 63 bits, first one on top
        t = []
        for i in range(self.tlen):
            b = (raw >> (XBITS - W_BITS - 1 - i)) & 1 if i < XBITS - W_BITS else 0
            t.append(b ^ ((self.tkey >> i) & 1))
        return w, t

    def dgen(self, w, t):
        d = scriptnum(w)
        for b in t: d = rmd160(d) if b else sha1(d)
        return d

    def signature(self, v):
        return GX + schnorr_s(self.tx.sighash(to_bytes12(v)))

    def h_full(self, v):
        if self.is_f(v): return self.dgen(*self.witness(v))
        return sha1(self.signature(v))
    def h(self, v): return from_digest(self.h_full(v), self.nbits)

    # ------------------------------------------------------------ kernel configuration
    def config(self):
        tx = self.tx
        w512 = lambda b: struct.pack("<16I", *struct.unpack(">16I", b))   # 16 words, word i in bits 32i
        w256 = lambda cv: struct.pack("<8I", *cv)
        outs = tx.outputs(bytes(12))
        assert len(outs) == 108 and outs[88:100] == bytes(12)
        o1 = pad_tail(outs, 64); assert len(o1) == 64
        pre = sha256(b"TapSighash") * 2 + tx.sigmsg_prefix()
        assert len(pre) == 202
        full = pre + bytes(32) + tx.sigmsg_suffix(); assert len(full) == 276
        tail = pad_tail(full, 192); assert len(tail) == 128
        ch = sha256(b"BIP0340/challenge") * 2 + GX + GX
        tk = self.tkey.to_bytes(16, "little")
        last = (self.mask.to_bytes(16, "little") + self.dpmask.to_bytes(16, "little")
                + self.fmask.to_bytes(16, "little") + tk[:12] + bytes([self.tlen, self.c, 0, 0]))
        return (w512(o1) + w512(tail[:64]) + w512(tail[64:])
                + w256(midstate(outs[:64])) + w256(midstate(full[:192]))
                + w256(midstate(ch)) + struct.pack("<8I", *struct.unpack(">8I", GX))
                + last)

def locate(P, a, la, b, lb):
    """Chains from a (la steps) and b (lb steps) end in the same point: returns (x, y),
    x != y, h(x) == h(y), or None if one chain is the tail of the other."""
    while la > lb: a = P.h(a); la -= 1
    while lb > la: b = P.h(b); lb -= 1
    if a == b: return None
    for _ in range(la):
        na, nb = P.h(a), P.h(b)
        if na == nb: return a, b
        a, b = na, nb
    return None

def check_witness(P, xf, xg, verbose=True):
    """Independent check of a useful collision: D.Gen(w, t) and SHA1(G || s) agree in the
    first nbits, and (G, s) is a valid BIP-340 signature by key G for the sighash."""
    import coincurve
    w, t = P.witness(xf)
    d = P.dgen(w, t)
    sig = P.signature(xg)
    hs = sha1(sig)
    msg = P.tx.sighash(to_bytes12(xg))
    same = 0
    for i in range(160):
        if ((d[i // 8] ^ hs[i // 8]) >> (7 - i % 8)) & 1: break
        same += 1
    valid = coincurve.PublicKeyXOnly(GX).verify(sig, msg)
    if verbose:
        print("w (%d bits)        : %d  -> script bytes %s" % (W_BITS, w, scriptnum(w).hex()))
        print("t (%d bits)        : %s   (0 = SHA-1, 1 = RIPEMD-160)" % (len(t), "".join(map(str, t))))
        print("D.Gen(w, t)        : %s" % d.hex())
        print("grinding value     : OP_RETURN %s" % (to_bytes12(xg) + P.tx.tail).hex())
        print("sighash            : %s" % msg.hex())
        print("signature G || s   : %s" % sig.hex())
        print("SHA-1(G || s)      : %s" % hs.hex())
        print("leading equal bits : %d of 160 (searched for %d)" % (same, P.nbits))
        print("BIP-340 signature  : %s (key G, nonce G, checked with libsecp256k1)" % ("valid" if valid else "INVALID"))
    return same >= P.nbits and valid
