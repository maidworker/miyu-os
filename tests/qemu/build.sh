#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${OUT:-build/qemu-test}
CC=${CC:-clang}
LD=${LD:-ld.lld}
RES=${RES:-1280x720}
rm -rf "$OUT"
mkdir -p "$OUT/obj" "$OUT/pobj" "$OUT/iso/boot/grub"
COMMON=(--target=x86_64-elf -m64 -std=c11 -O2 -ffreestanding -fno-builtin -fno-stack-protector -mno-red-zone -fno-math-errno -Wall -Wextra -Werror -Iinclude -Iui -Ithird_party)
KFLAGS=("${COMMON[@]}" -fno-pic -fno-pie -c)
PFLAGS=("${COMMON[@]}" -fPIE -fvisibility=hidden -c)
for f in boot/boot.c boot/libc.c boot/fallback_font.c ui/format.c arch/x86_64/cpu.c arch/x86_64/platform.c arch/x86_64/panic.c arch/x86_64/paging.c tests/qemu/main.c; do
  $CC "${KFLAGS[@]}" "$f" -o "$OUT/obj/$(basename "$f" .c).o"
done
$CC "${KFLAGS[@]}" -mgeneral-regs-only arch/x86_64/interrupts.c -o "$OUT/obj/interrupts.o"
$CC --target=x86_64-elf -c arch/x86_64/interrupts.S -o "$OUT/obj/interrupt-stubs.o"
$CC --target=x86_64-elf -c arch/x86_64/start.S -o "$OUT/obj/start.o"
$CC --target=x86_64-elf -DMB_W=${MB_W:-800} -DMB_H=${MB_H:-600} -c tests/qemu/stub.S -o "$OUT/obj/stub.o"
$LD -T tests/qemu/link.ld -z norelro -nostdlib "$OUT"/obj/*.o -o "$OUT/test.elf"
llvm-objcopy -O binary "$OUT/test.elf" "$OUT/fos.elf"
for f in payload/entry.c boot/libc.c boot/fallback_font.c gfx/heap.c gfx/png.c gfx/font.c gfx/gfx.c ui/format.c ui/desktop.c ui/apps.c; do
  $CC "${PFLAGS[@]}" "$f" -o "$OUT/pobj/$(basename "$f" .c).o"
done
$LD -T payload/payload.ld --emit-relocs -z norelro -nostdlib "$OUT"/pobj/*.o -o "$OUT/payload.elf"
python3 -I tools/make_payload.py "$OUT/payload.elf" "$OUT/desktop.bin"
mkdir -p "$OUT/iso/boot/assets"
cp -r assets/runtime/. "$OUT/iso/boot/assets/"
cp "$OUT/fos.elf" "$OUT/iso/boot/fos.elf"
cp "$OUT/desktop.bin" "$OUT/iso/boot/desktop.bin"
python3 -I tools/make_grub_cfg.py assets/runtime "$OUT/iso/boot/grub/grub.cfg" "$RES"
grub-mkrescue -o "$OUT/fos.iso" "$OUT/iso" 2>&1 | tail -2
ls -l "$OUT/fos.elf" "$OUT/desktop.bin" "$OUT/fos.iso"
