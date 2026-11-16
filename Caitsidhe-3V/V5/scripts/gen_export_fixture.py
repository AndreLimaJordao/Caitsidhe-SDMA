#!/usr/bin/env python3
"""Simulation-only SOF1 encrypt-export object and independent RFC8439 AEAD oracle."""
import hashlib, hmac, struct
from pathlib import Path
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
root = Path(__file__).resolve().parent.parent / 'tb' / 'fixtures'
payload = b'CAITSITHE-OBJECT_VERIFICATION!'
mac_key = bytes(range(32))
crypto_key = bytes(range(32))
nonce = bytes(range(0x50, 0x5c))
header = bytearray(128)
struct.pack_into('<IHHQQQIIIIIIII',header,0,
    0x31464F53,1,128,0x1024,7,len(payload),0,0,3,2,2,3,0,0)
header[64:96] = hashlib.sha256(payload).digest()
header[96:128] = hmac.new(mac_key,header[:96],hashlib.sha256).digest()
(root/'export_object.mem').write_text('\n'.join(f'{b:02x}' for b in header + payload + bytes(4))+'\n')
sealed = ChaCha20Poly1305(crypto_key).encrypt(nonce,payload,b'')
(root/'export_expected.mem').write_text('\n'.join(f'{b:02x}' for b in sealed)+'\n')
print('OBJECT_EXPORT fixture generated: 8-byte plaintext, 8-byte ciphertext, 16-byte tag')
