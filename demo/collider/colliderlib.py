# Host side of the collision search: templates, the reference step function
# (hashlib), and turning two merged chains into a collision.
import hashlib, struct

def template(prefix: bytes) -> bytes:
    """Padded SHA-1 block for the 48-byte message prefix(32) || nonce(16), as the
    kernel wants it: 16 words, each stored little-endian (word i in bits 32i+31:32i)."""
    assert len(prefix) == 32
    block = prefix + bytes(16) + b"\x80" + bytes(7) + struct.pack(">Q", 48 * 8)
    words = struct.unpack(">16I", block)
    return struct.pack("<16I", *words)

def value_mask(nbits: int) -> int:
    """The first nbits of the digest in the kernel's layout (word0 | word1 << 32 | ...)."""
    assert nbits % 8 == 0 and 32 <= nbits <= 96
    m = 0
    for j in range(nbits // 8): m |= 0xFF << (32 * (j // 4) + 8 * (3 - j % 4))
    return m

def config(prefix_a: bytes, prefix_b: bytes, nbits: int, dpbits: int) -> bytes:
    mask = value_mask(nbits)
    dpmask = ((1 << dpbits) - 1) << 1          # bit 0 selects the template
    third = mask.to_bytes(16, "little") + dpmask.to_bytes(16, "little") + bytes(32)
    return template(prefix_a) + template(prefix_b) + third

def message(prefixes, v: int) -> bytes:
    """The 48-byte message hashed for chain value v."""
    nonce = b"".join(struct.pack(">I", (v >> (32 * k)) & 0xFFFFFFFF) for k in range(4))
    return prefixes[v & 1] + nonce

def step(prefixes, v: int, nbits: int) -> int:
    d = struct.unpack(">5I", hashlib.sha1(message(prefixes, v)).digest())
    return (d[0] | d[1] << 32 | d[2] << 64 | d[3] << 96) & value_mask(nbits)

def locate(prefixes, nbits, a, la, b, lb):
    """Chains from a (length la) and b (length lb) end in the same point.
    Returns (x, y) with x != y and step(x) == step(y), or None if one chain is a
    tail of the other."""
    while la > lb: a = step(prefixes, a, nbits); la -= 1
    while lb > la: b = step(prefixes, b, nbits); lb -= 1
    if a == b: return None
    for _ in range(la):
        na, nb = step(prefixes, a, nbits), step(prefixes, b, nbits)
        if na == nb: return a, b
        a, b = na, nb
    return None
