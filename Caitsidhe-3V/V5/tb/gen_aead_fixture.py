#!/usr/bin/env python3
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from pathlib import Path
p=Path(__file__).resolve().parent/'fixtures'
p.mkdir(exist_ok=True)
key=bytes(range(32)); nonce=bytes(range(0x50,0x5c)); aad=b'CAITSITHE-AEAD-AAD'; pt=bytes((7+i*11)&255 for i in range(32))
data=ChaCha20Poly1305(key).encrypt(nonce,pt,aad)
for name,buf in [('aead_aad',aad),('aead_plaintext',pt),('aead_ciphertext',data[:-16])]:
    (p/(name+'.mem')).write_text(''.join(f'{x:02x}\n' for x in buf))
(p/'aead_vectors.vh').write_text(f"localparam [255:0] KEY = 256'h{int.from_bytes(key,'little'):064x};\nlocalparam [95:0] NONCE = 96'h{int.from_bytes(nonce,'little'):024x};\nlocalparam [127:0] TAG = 128'h{int.from_bytes(data[-16:],'little'):032x};\n")
print('AEAD reference generated independently with cryptography.ChaCha20Poly1305')
print('aad:',len(aad),'plaintext:',len(pt),'tag:',data[-16:].hex())
