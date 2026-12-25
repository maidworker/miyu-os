# Changelog

## 0.6.1-dev
- Port the desktop shell, apps, 2D renderer, PNG decoder and payload entry to Fabric, and remove the C versions. The Fabric build is now the only build.
- Add `@indirect` function pointer calls, `@abi` type annotations and the `raw::blend32` / `raw::mask32` pixel operations to the compiler.
- Fix terminal history recall going back only one command.
- Add a native x86-64 pointer ABI for exported freestanding Fabric functions using `raw::Block` parameters and pointer results; remove pointer-to-`double` conversions from the FOS runtime adapters.
- Move the FOS memory, string, formatting, window-geometry and input exports onto native pointer parameters.
- Add a freestanding compiler regression test for exported pointer parameters and results.
- Add a reproducible FOS C/Fabric source ownership counter and record the current 29/71 baseline.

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

## Fabric runtime migration update — 2026-12-21

- Moved desktop window-stack mutation, focus selection, hit testing, window creation, close/minimize/maximize state transitions and placement into Fabric.
- Moved widget registration, owner-scoped registry compaction, hover matching and reverse-order widget hit testing into Fabric.
- Added explicit Fabric ABI records for the 56-byte desktop window and 24-byte widget record; added C compile-time layout assertions.
- Included the FOS ABI module in the freestanding runtime bundle and added a build-profile-aware Fabric/C ownership report.
- Verified all 17 FOS C translation units with Clang freestanding syntax checks in the Fabric-runtime profile and checked the legacy desktop fallback.
- Fabric compiler compilation, mixed-language linking and QEMU boot remain pending on the Windows toolchain.

- Move terminal output buffering, command editing/history, command tokenization/classification, app lookup, Files selection and Settings action routing into the Fabric FOS runtime.
- Include `apps.f` in the generated runtime bundle and compiler regression test.
- Raise measured active-profile Fabric ownership from 32.9% to 36.5%; 75/25 remains an outstanding target.
