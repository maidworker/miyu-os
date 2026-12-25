#!/usr/bin/env python3
import struct
import sys

R_X86_64_64 = 1
R_X86_64_32S = 11
OK_RELOCS = {2, 4, 9, 41, 42}


def main(src, dst):
    d = open(src, "rb").read()
    if d[:4] != b"\x7fELF" or d[4] != 2:
        sys.exit("payload must be ELF64")
    e_entry = struct.unpack_from("<Q", d, 24)[0]
    e_phoff = struct.unpack_from("<Q", d, 32)[0]
    e_shoff = struct.unpack_from("<Q", d, 40)[0]
    e_phentsize, e_phnum, e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHHHH", d, 54)
    loads = []
    for i in range(e_phnum):
        p_type, p_flags, p_off, p_vaddr, p_paddr, p_filesz, p_memsz, p_align = struct.unpack_from("<IIQQQQQQ", d, e_phoff + i * e_phentsize)
        if p_type == 1 and p_memsz:
            loads.append((p_vaddr, p_off, p_filesz, p_memsz))
    if not loads:
        sys.exit("no loadable segments")
    base = min(l[0] for l in loads)
    top_file = max(l[0] + l[2] for l in loads)
    top_mem = max(l[0] + l[3] for l in loads)
    image = bytearray(top_file - base)
    for vaddr, off, filesz, memsz in loads:
        image[vaddr - base:vaddr - base + filesz] = d[off:off + filesz]
    sections = []
    for i in range(e_shnum):
        sections.append(struct.unpack_from("<IIQQQQIIQQ", d, e_shoff + i * e_shentsize))
    names = sections[e_shstrndx]
    def name_of(sec):
        start = names[4] + sec[0]
        return d[start:d.index(b"\0", start)].decode()
    relocs = []
    for sec in sections:
        if sec[1] != 4:
            continue
        target = sections[sec[7]]
        if not target[2] & 2:
            continue
        for k in range(sec[5] // 24):
            r_offset, r_info, r_addend = struct.unpack_from("<QQq", d, sec[4] + k * 24)
            kind = r_info & 0xffffffff
            off = r_offset - base
            if kind == R_X86_64_64:
                if off + 8 > len(image):
                    sys.exit("relocation in bss at %#x" % r_offset)
                value = struct.unpack_from("<Q", image, off)[0] - base
                if not 0 <= value <= 0xffffffff:
                    sys.exit("64-bit relocation target is outside the payload at %#x" % r_offset)
                relocs.append((kind, off, value))
            elif kind == R_X86_64_32S:
                if off + 4 > len(image):
                    sys.exit("32-bit relocation in bss at %#x" % r_offset)
                value = struct.unpack_from("<i", image, off)[0] - base
                if not 0 <= value <= 0xffffffff:
                    sys.exit("32S relocation target is outside the payload at %#x" % r_offset)
                relocs.append((kind, off, value))
            elif kind not in OK_RELOCS:
                sys.exit("unsupported relocation type %d in %s" % (kind, name_of(target)))
    header = b"FOSPAY02" + struct.pack("<IIII", len(image), top_mem - base, e_entry - base, len(relocs))
    out = header + bytes(image) + b"".join(struct.pack("<III", kind, off, value) for kind, off, value in relocs)
    open(dst, "wb").write(out)
    print("payload: %d bytes image, %d bytes memory, %d relocations" % (len(image), top_mem - base, len(relocs)))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: make_payload.py payload.elf desktop.bin")
    main(sys.argv[1], sys.argv[2])
