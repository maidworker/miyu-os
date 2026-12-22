#!/usr/bin/env python3
import os
import shlex
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COMMON = ["-m64", "-std=c11", "-O2", "-ffreestanding", "-fno-builtin", "-fno-stack-protector", "-mno-red-zone",
          "-fno-math-errno", "-Wall", "-Wextra", "-Werror", "-Iinclude", "-Iui", "-Ithird_party"]

KERNEL_C = [
    "boot/boot.c", "boot/libc.c", "boot/fallback_font.c", "ui/format.c",
    "arch/x86_64/cpu.c", "arch/x86_64/platform.c", "arch/x86_64/panic.c", "arch/x86_64/paging.c",
]
KERNEL_S = ["arch/x86_64/interrupts.S", "arch/x86_64/start.S"]
PAYLOAD_C = [
    "payload/entry.c", "boot/libc.c", "boot/fallback_font.c", "gfx/heap.c", "gfx/png.c", "gfx/font.c",
    "gfx/gfx.c", "ui/format.c", "ui/desktop.c", "ui/apps.c",
]

FABRIC_MODULES = ["lib.f", "mem.f", "str.f", "fmt.f", "wm.f", "input.f", "apps.f"]
KERNEL_FABRIC_MODULES = ["str.f"]


def split(text):
    parts = shlex.split(text, posix=os.name != "nt")
    return [p[1:-1] if len(p) > 1 and p[0] == p[-1] and p[0] in "\"'" else p for p in parts]


def run(cmd):
    print(" ".join(shlex.quote(c) for c in cmd))
    subprocess.run(cmd, check=True, cwd=ROOT)


def combine_fabric_sources(fabric_root, build_dir):
    package = os.path.join(fabric_root, "packages", "fos", "src")

    def read_modules(names):
        sources = []
        for name in names:
            path = os.path.join(package, name)
            if not os.path.isfile(path):
                raise RuntimeError(f"Fabric FOS module is missing: {path}")
            with open(path, "r", encoding="utf-8") as source:
                sources.append(source.read())
        return "\n\n".join(sources)

    runtime_source = os.path.join(build_dir, "fabric_runtime.f")
    with open(runtime_source, "w", encoding="utf-8", newline="\n") as output:
        output.write(read_modules(FABRIC_MODULES))
        output.write("\n")

    kernel_source = os.path.join(build_dir, "kernel_fabric.f")
    with open(os.path.join(ROOT, "kernel.f"), "r", encoding="utf-8") as source:
        kernel = source.read()
    with open(kernel_source, "w", encoding="utf-8", newline="\n") as output:
        output.write(read_modules(KERNEL_FABRIC_MODULES))
        output.write("\n\n")
        output.write(kernel)
    return runtime_source, kernel_source


def main():
    fabric_runtime = "--fabric-runtime" in sys.argv[1:]
    if fabric_runtime:
        fabric_exe = os.environ.get("FABRIC_EXE")
        fabric_root = os.environ.get("FABRIC_ROOT")
        if not fabric_exe or not os.path.isfile(fabric_exe):
            raise RuntimeError("FABRIC_EXE must point to the Fabric compiler when --fabric-runtime is used")
        if not fabric_root or not os.path.isfile(os.path.join(fabric_root, "Cargo.toml")):
            raise RuntimeError("FABRIC_ROOT must point to the main Fabric workspace when --fabric-runtime is used")

    cc = split(os.environ.get("ELF_CC", "x86_64-elf-gcc"))
    ld = split(os.environ.get("ELF_LD", "x86_64-elf-ld"))
    out = os.path.join("build", "obj")
    pout = os.path.join("build", "pobj")
    build_dir = os.path.join(ROOT, "build")
    os.makedirs(os.path.join(ROOT, out), exist_ok=True)
    os.makedirs(os.path.join(ROOT, pout), exist_ok=True)
    runtime_object = None
    kernel_source = "kernel.f"

    if fabric_runtime:
        runtime_source, kernel_source = combine_fabric_sources(fabric_root, build_dir)
        runtime_object = os.path.join("build", "fabric_runtime.o")
        run([fabric_exe, "build", "--freestanding", "--no-entry", "--emit", "obj", runtime_source, "-o", runtime_object])
        kernel_c = [
            "boot/boot.c", "boot/fabric_libc.c", "boot/fallback_font.c", "ui/format.c",
            "arch/x86_64/cpu.c", "arch/x86_64/platform.c", "arch/x86_64/panic.c", "arch/x86_64/paging.c",
        ]
        payload_c = [
            "payload/entry.c", "boot/fabric_libc.c", "boot/fabric_ui.c", "boot/fallback_font.c", "gfx/heap.c", "gfx/png.c", "gfx/font.c",
            "gfx/gfx.c", "ui/format.c", "ui/desktop.c", "ui/apps.c",
        ]
        common = COMMON + ["-DFOS_FABRIC_RUNTIME"]
    else:
        kernel_c = KERNEL_C
        payload_c = PAYLOAD_C
        common = COMMON

    kflags = common + ["-fno-pic", "-fno-pie", "-c"]
    pflags = common + ["-fPIE", "-fvisibility=hidden", "-c"]
    for src in kernel_c:
        run(cc + kflags + [src, "-o", os.path.join(out, os.path.basename(src)[:-2] + ".o")])
    run(cc + kflags + ["-mgeneral-regs-only", "arch/x86_64/interrupts.c", "-o", os.path.join(out, "interrupts.o")])
    for src in KERNEL_S:
        name = "interrupt-stubs.o" if "interrupts" in src else "start.o"
        run(cc + ["-m64", "-ffreestanding", "-fno-pic", "-fno-pie", "-mno-red-zone", "-c", src, "-o", os.path.join(out, name)])
    pobjs = []
    for src in payload_c:
        obj = os.path.join(pout, os.path.basename(src)[:-2] + ".o")
        run(cc + pflags + [src, "-o", obj])
        pobjs.append(obj)
    if fabric_runtime:
        pobjs.extend([runtime_object, os.path.join("build", "fabric_runtime.rt.o")])
    run(ld + ["-T", "payload/payload.ld", "--emit-relocs", "-z", "norelro", "-nostdlib"] + pobjs + ["-o", os.path.join("build", "payload.elf")])
    run([sys.executable, "-I", "tools/make_payload.py", "build/payload.elf", "build/desktop.bin"])


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"FOS BUILD ERROR: {error}", file=sys.stderr)
        raise
