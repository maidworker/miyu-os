#!/usr/bin/env python3
"""Create a tiny self-contained x86-64 ET_DYN image with one RELATIVE relocation."""
import struct
import sys

out = sys.argv[1]
image = bytearray(0x1400)
ident = b"\x7fELF" + bytes((2, 1, 1, 0, 0)) + bytes(7)
ehdr = struct.pack("<16sHHIQQQIHHHHHH", ident, 3, 62, 1, 0x100, 64, 0, 0,
                   64, 56, 3, 0, 0, 0)
image[:64] = ehdr
ph_load_rx = struct.pack("<IIQQQQQQ", 1, 5, 0, 0, 0, 0x200, 0x1000, 0x1000)
ph_load_rw = struct.pack("<IIQQQQQQ", 1, 6, 0x1000, 0x1000, 0, 0x400, 0x1000, 0x1000)
ph_dynamic = struct.pack("<IIQQQQQQ", 2, 6, 0x1200, 0x1200, 0, 64, 64, 8)
image[64:120] = ph_load_rx
image[120:176] = ph_load_rw
image[176:232] = ph_dynamic
dyn = [(7, 0x1300), (8, 24), (9, 24), (0, 0)]
for i, entry in enumerate(dyn):
    image[0x1200 + i * 16:0x1210 + i * 16] = struct.pack("<qQ", *entry)
image[0x1300:0x1318] = struct.pack("<QQq", 0x1380, 8, 0x1234)
with open(out, "wb") as f:
    f.write(image)
