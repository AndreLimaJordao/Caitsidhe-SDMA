"""Modelo de referência ChaCha20 (RFC 8439) em Python puro."""
import struct

MASK = 0xFFFFFFFF


def _rotl(v, n):
    return ((v << n) | (v >> (32 - n))) & MASK


def _qr(x, a, b, c, d):
    x[a] = (x[a] + x[b]) & MASK; x[d] = _rotl(x[d] ^ x[a], 16)
    x[c] = (x[c] + x[d]) & MASK; x[b] = _rotl(x[b] ^ x[c], 12)
    x[a] = (x[a] + x[b]) & MASK; x[d] = _rotl(x[d] ^ x[a], 8)
    x[c] = (x[c] + x[d]) & MASK; x[b] = _rotl(x[b] ^ x[c], 7)


def chacha20_block(key: bytes, counter: int, nonce: bytes):
    """Retorna as 16 palavras de 32 bits do bloco de keystream."""
    assert len(key) == 32 and len(nonce) == 12
    st = [0x61707865, 0x3320646E, 0x79622D32, 0x6B206574]
    st += list(struct.unpack("<8I", key))
    st += [counter & MASK]
    st += list(struct.unpack("<3I", nonce))
    x = st[:]
    for _ in range(10):
        _qr(x, 0, 4, 8, 12); _qr(x, 1, 5, 9, 13)
        _qr(x, 2, 6, 10, 14); _qr(x, 3, 7, 11, 15)
        _qr(x, 0, 5, 10, 15); _qr(x, 1, 6, 11, 12)
        _qr(x, 2, 7, 8, 13); _qr(x, 3, 4, 9, 14)
    return [(x[i] + st[i]) & MASK for i in range(16)]


def chacha20_words(key: bytes, nonce: bytes, counter: int, words):
    """Cifra/decifra uma lista de palavras de 32 bits (little-endian)."""
    out = []
    for i, w in enumerate(words):
        if i % 16 == 0:
            ks = chacha20_block(key, counter + i // 16, nonce)
        out.append(w ^ ks[i % 16])
    return out


if __name__ == "__main__":
    # RFC 8439 §2.3.2
    key = bytes(range(32))
    nonce = bytes.fromhex("000000090000004a00000000")
    blk = chacha20_block(key, 1, nonce)
    assert blk[0] == 0xE4E7F110 and blk[15] == 0x4E3C50A2, hex(blk[0])
    print("RFC 8439 2.3.2 OK")
