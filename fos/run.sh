#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

UEFI=0
NO_RUN=0
for arg in "$@"; do
  case "$arg" in
    --uefi) UEFI=1 ;;
    --no-run) NO_RUN=1 ;;
    *) echo "usage: $0 [--uefi] [--no-run]" >&2; exit 2 ;;
  esac
done

die() { echo "run.sh: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "'$1' not found. $2"; }

[[ -n "${FABRIC_EXE:-}" ]] || die "FABRIC_EXE is not set. Run: export FABRIC_EXE=/path/to/fabric"
if [[ ! -x "$FABRIC_EXE" ]] && ! command -v "$FABRIC_EXE" >/dev/null 2>&1; then
  die "FABRIC_EXE='$FABRIC_EXE' is not an executable file or a command on PATH."
fi
: "${FABRIC_ROOT:=$(cd .. && pwd)/Fabric}"
[[ -f "$FABRIC_ROOT/Cargo.toml" ]] || die "Fabric workspace not found at '$FABRIC_ROOT'. Set FABRIC_ROOT."
: "${ELF_CC:=x86_64-elf-gcc}"
: "${ELF_LD:=x86_64-elf-ld}"
: "${OVMF_CODE:=/usr/share/OVMF/OVMF_CODE_4M.fd}"
: "${OVMF_VARS:=/usr/share/OVMF/OVMF_VARS_4M.fd}"
need python3 "Install Python 3."
need "${ELF_CC%% *}" "Install an x86_64-elf GCC, or set ELF_CC, e.g. ELF_CC='clang --target=x86_64-elf'."
need "${ELF_LD%% *}" "Install x86_64-elf binutils, or set ELF_LD=ld.lld."
need grub-mkrescue "Install GRUB (grub-pc-bin, grub-efi-amd64-bin) and mtools."
need xorriso "Install xorriso."
if [[ $NO_RUN == 0 ]]; then
  need qemu-system-x86_64 "Install QEMU, or pass --no-run to only build the ISO."
  if [[ $UEFI == 1 ]]; then
    [[ -f "$OVMF_CODE" && -f "$OVMF_VARS" ]] || die "OVMF firmware not found. Set OVMF_CODE and OVMF_VARS."
  fi
fi

echo "run.sh: building with ELF_CC=$ELF_CC ELF_LD=$ELF_LD FABRIC_EXE=$FABRIC_EXE"
rm -rf build/obj build/pobj
mkdir -p build
export ELF_CC ELF_LD FABRIC_EXE FABRIC_ROOT
python3 tools/build.py

OBJS=(boot fabric_libc fallback_font format cpu platform panic paging process interrupts interrupt-stubs start user)
ASM=()
for o in "${OBJS[@]}"; do ASM+=(--asm "build/obj/$o.o"); done
"$FABRIC_EXE" build --freestanding build/kernel_fabric.f --boot multiboot "${ASM[@]}" -o build/fos.elf

rm -rf build/iso
mkdir -p build/iso/boot/grub build/iso/boot/assets
cp build/fos.elf build/iso/boot/fos.elf
cp build/desktop.bin build/iso/boot/desktop.bin
cp -r assets/runtime/. build/iso/boot/assets/
python3 tools/make_grub_cfg.py assets/runtime build/iso/boot/grub/grub.cfg 800x600
grub-mkrescue -o build/fos.iso build/iso

echo "run.sh: build/fos.iso created"
if [[ $NO_RUN == 1 ]]; then exit 0; fi
if [[ ! -f build/fos-data.img ]]; then
  truncate -s 128M build/fos-data.img
fi
QEMU=(qemu-system-x86_64 -m 512M -cpu max -netdev user,id=net0 -device virtio-net-pci,netdev=net0,disable-modern=on -drive file=build/fos-data.img,if=none,format=raw,id=fosdisk -device virtio-blk-pci,drive=fosdisk,disable-modern=on -cdrom build/fos.iso -boot d -display sdl -vga std -serial none -monitor none -no-reboot)
if [[ $UEFI == 1 ]]; then
  cp "$OVMF_VARS" build/ovmf-vars.fd
  QEMU+=(-drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=build/ovmf-vars.fd")
fi
"${QEMU[@]}"
