#!/usr/bin/env python3
import os
import shlex
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KERNEL_C = [
    "boot/boot.c", "boot/libc.c", "boot/fallback_font.c", "ui/format.c",
    "arch/x86_64/cpu.c", "arch/x86_64/platform.c", "arch/x86_64/panic.c", "arch/x86_64/paging.c",
]
KERNEL_S = ["arch/x86_64/interrupts.S", "arch/x86_64/start.S"]
PAYLOAD_C = [
    "payload/entry.c", "boot/libc.c", "boot/fallback_font.c", "gfx/heap.c", "gfx/png.c", "gfx/font.c",
    "gfx/gfx.c", "ui/format.c", "ui/desktop.c", "ui/apps.c",
]
COMMON = ["-m64", "-std=c11", "-O2", "-ffreestanding", "-fno-builtin", "-fno-stack-protector", "-mno-red-zone",
          "-fno-math-errno", "-Wall", "-Wextra", "-Werror", "-Iinclude", "-Iui", "-Ithird_party"]


def split(text):
    parts = shlex.split(text, posix=os.name != "nt")
    return [p[1:-1] if len(p) > 1 and p[0] == p[-1] and p[0] in "\"'" else p for p in parts]


def run(cmd):
    print(" ".join(shlex.quote(c) for c in cmd))
    subprocess.run(cmd, check=True, cwd=ROOT)


def main():
    cc = split(os.environ.get("ELF_CC", "x86_64-elf-gcc"))
    ld = split(os.environ.get("ELF_LD", "x86_64-elf-ld"))
    out = os.path.join("build", "obj")
    pout = os.path.join("build", "pobj")
    os.makedirs(os.path.join(ROOT, out), exist_ok=True)
    os.makedirs(os.path.join(ROOT, pout), exist_ok=True)
    kflags = COMMON + ["-fno-pic", "-fno-pie", "-c"]
    pflags = COMMON + ["-fPIE", "-fvisibility=hidden", "-c"]
    for src in KERNEL_C:
        run(cc + kflags + [src, "-o", os.path.join(out, os.path.basename(src)[:-2] + ".o")])
    run(cc + kflags + ["-mgeneral-regs-only", "arch/x86_64/interrupts.c", "-o", os.path.join(out, "interrupts.o")])
    for src in KERNEL_S:
        name = "interrupt-stubs.o" if "interrupts" in src else "start.o"
        run(cc + ["-m64", "-ffreestanding", "-fno-pic", "-fno-pie", "-mno-red-zone", "-c", src, "-o", os.path.join(out, name)])
    pobjs = []
    for src in PAYLOAD_C:
        obj = os.path.join(pout, os.path.basename(src)[:-2] + ".o")
        run(cc + pflags + [src, "-o", obj])
        pobjs.append(obj)
    run(ld + ["-T", "payload/payload.ld", "--emit-relocs", "-z", "norelro", "-nostdlib"] + pobjs + ["-o", os.path.join("build", "payload.elf")])
    run([sys.executable, "-I", "tools/make_payload.py", "build/payload.elf", "build/desktop.bin"])


main()
