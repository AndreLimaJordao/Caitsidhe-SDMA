#!/usr/bin/env python3
"""Generate deterministic OBJECT_VERIFICATION authenticated SOF1 test object (no production keys)."""
import hashlib
import hmac
import struct
from pathlib import Path

payload = b"CAITSITHE-OBJECT_VERIFICATION!"
key = bytes(range(32))  # Test-only constant; NEVER use in deployed equipment.
header = bytearray(128)
struct.pack_into("<IHHQQQIIIIIIII", header, 0,
                 0x31464F53, 1, 128, 0x1024, 7, len(payload),
                 0, 0, 3, 1, 1, 0, 0, 0)
header[64:96] = hashlib.sha256(payload).digest()
header[96:128] = hmac.new(key, header[:96], hashlib.sha256).digest()
output = Path(__file__).resolve().parent.parent / "tb/fixtures/verified_object.mem"
output.write_text("\n".join(f"{b:02x}" for b in header + payload + bytes(4)) + "\n")
print(f"Generated {output} — for simulation only")
