# Changelog

## 0.6.0-dev
- Replace the hardcoded font and cursor C headers with runtime-loaded assets: GRUB modules for TrueType fonts, PNG icons, cursor and wallpapers, decoded by an in-tree PNG decoder and `stb_truetype`.
- Rewrite the desktop: back buffer with dirty rectangles, antialiased rounded shapes and shadows, Breeze light and dark themes with accent choice, panel, launcher with search, desktop icons, context menu, snapping, eight-way resize, Alt+Tab, toasts.
- Add Files, System Monitor and About apps; extend Terminal, Task Manager and Settings.
- Add a relocatable desktop payload (`desktop.bin`) so the kernel image stays under the Fabric stub's 0x119000 limit.
- Add a kernel-owned GDT and TSS with IST stacks, CPUID detection, PAT write-combining framebuffer, NX, TSC calibration, mapping of RAM above 4 GiB, SSE2 blits and a halting idle loop.
- Add a graphical panic screen for CPU exceptions.
- Add UEFI boot through the same Multiboot image (GRUB x86_64-efi) and `run.sh --uefi`.
- Add a generated `grub.cfg` listing every asset module.
- Add host UI harness and a QEMU BIOS/UEFI boot test.
- Remove `desktop.c`, `cursor.h`, `font8x16*.h` and the old asset scripts.
- Make `fos_vmm_init` idempotent and add 2 MiB mappings with caching flags.

## 0.5.0-dev
- Keep FOS as a standalone project with an explicit external Fabric compiler dependency.
- Add x86-64 IDT exception and IRQ stubs, legacy PIC remapping, 100 Hz PIT timer, and IRQ-driven PS/2 keyboard and mouse queues.
- Add early four-level virtual-memory map, unmap and translate operations.

## 0.4.1-dev baseline
- GRUB bootable ISO and 800x600x32 framebuffer mode.
- Software framebuffer compositor and kernel desktop/window manager foundation.
