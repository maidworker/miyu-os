# FOS — Fabric Operating System 0.6.0-dev

FOS is a freestanding x86-64 operating-system project built with the Fabric compiler. 0.6.0 replaces the hardcoded C-header assets and the bitmap-font compositor with a runtime-loaded asset pipeline and a new desktop, and adds real x86-64 CPU setup and UEFI boot.

**FOS is a separate project. It must not be extracted into the Fabric compiler source tree.** Keep the FOS folder beside the Fabric compiler checkout and pass the compiler explicitly.

## What changed in 0.6.0

- **Runtime assets.** Fonts, icons, the cursor and wallpapers are ordinary files in `assets/runtime/`. GRUB loads each as a Multiboot module; the kernel copies them into RAM and the desktop decodes them at startup (TrueType via a bundled `stb_truetype`, PNG via an in-tree inflate and decoder). Nothing is compiled into the kernel as a C array any more. Replace a file, rebuild the ISO, and the desktop picks it up.
- **New desktop.** Antialiased Noto Sans text, rounded windows with soft shadows, Breeze light and dark themes with selectable accent, a panel with task buttons and tray, a launcher with search, desktop icons, context menu, volume popup and toasts. Windows drag, resize from all eight edges, snap left, right or maximized, and switch with Alt+Tab. Apps: Terminal, Files (browses boot modules, previews PNG and TTF), System Monitor, Task Manager, Settings, About. Rendering goes to a back buffer with dirty-rectangle presents.
- **Real x86-64 CPU setup.** A kernel-owned GDT and TSS with IST stacks for NMI, double fault and machine check; CPUID feature detection; PAT programmed so the framebuffer is mapped write-combining; NX enabled; TSC calibrated against the PIT; RAM above 4 GiB identity-mapped with 2 MiB pages; SSE2 framebuffer blits; `sti; hlt` idle. CPU faults now show a graphical panic screen with registers and the bytes at RIP instead of silently halting.
- **UEFI boot.** The same `fos.elf` boots on UEFI firmware through GRUB's x86_64-efi build, which `grub-mkrescue` places on the ISO next to the BIOS image. `./run.sh --uefi` launches QEMU with OVMF.

## Layout

```text
kernel.f             Fabric kernel entry (one new call: fos_boot_init)
boot/                Multiboot parsing, boot modules, payload loader, libc basics, fallback font
arch/x86_64/         cpu, platform, panic, paging, interrupts, stack switch
payload/             entry shim and linker script for the desktop payload
gfx/                 heap, PNG, TrueType, 2D renderer
ui/                  window manager, desktop shell, apps
include/             shared headers
assets/runtime/      files shipped to the ISO as boot modules
assets/icons/src/    Breeze SVG sources
third_party/         stb_truetype
tools/               build.py, make_payload.py, make_grub_cfg.py, prepare_assets.py, make_fallback_font.py
tests/host/          host-side UI harness with scripted input and screenshots
tests/qemu/          QEMU boot test kernel, BIOS and UEFI driver
```

## Why there is a desktop payload

The Fabric `--boot multiboot` stub puts its page tables at 0x11a000, so the kernel image's code must stay below 0x119000. The old build was already at 98 KB of that budget. The desktop, renderer, PNG and TrueType code is about 120 KB, so it is built as a separate position-independent blob, `desktop.bin`, and loaded as one more GRUB module. The kernel image keeps only the boot, CPU, paging, interrupt and panic code, which is smaller than the C it replaces. `tools/make_payload.py` packs the linked payload with its relocation table, and `boot/boot.c` relocates it into RAM.

## Build

Requirements: the Fabric compiler, `x86_64-elf-gcc` (or Clang with the `x86_64-elf` target), `x86_64-elf-ld` (or `ld.lld`), Python 3 (standard library only), `grub-mkrescue` with `xorriso`, `mtools` and the GRUB BIOS and x86_64-efi modules, and QEMU. OVMF is needed only for `--uefi`.

Linux:

```sh
export FABRIC_EXE=/path/to/fabric
./run.sh            # BIOS
./run.sh --uefi     # UEFI via OVMF
./run.sh --no-run   # build build/fos.iso only
```

Windows:

```powershell
.\run.ps1 -FabricExe "C:\path\to\Fabric\target\release\fabric.exe"
```

To test the incremental Fabric-owned memory/string/format/input/window-geometry runtime while keeping the current C renderer and app screens:

```powershell
.\run.ps1 -FabricRuntime -FabricExe "C:\path\to\Fabric\target\release\fabric.exe"
```

The migrated path is opt-in until the complete Fabric object link and QEMU boot have been verified. See `docs/FABRIC-MIGRATION.md` for exactly what moved and what remains C.

`run.ps1` builds a BIOS ISO with the GRUB for Windows install, as before. It now needs `python` on PATH, and its GRUB image includes the video modules.

To regenerate `assets/runtime` from sources: `python3 tools/prepare_assets.py` (needs `fonttools`, Pillow and `rsvg-convert` or Inkscape). The generated files are checked in, so a normal build does not need this.

## Status and limits

- **Resolution.** The Fabric multiboot header asks for 800x600x32 and GRUB honours the header over `gfxpayload`. The desktop adapts to any size the bootloader returns (verified at 1280x720 with the test kernel), so a larger default needs the header changed inside the Fabric compiler.
- **Fabric migration status.** The standard 0.6.0 build keeps the current kernel and desktop path. The opt-in `-FabricRuntime` path additionally compiles the FOS ABI, memory/string/formatting/input, window-management and widget-registry modules from the main Fabric workspace and links them into the kernel and payload. C graphics and app rendering remain in place; terminal state/command routing, Files selection and Settings action routing are Fabric-owned. The migrated path has passed C compilation with `-Werror`, but still needs a full Fabric link and QEMU boot on the Windows toolchain; see `docs/FABRIC-MIGRATION.md`.
- Applications still run in kernel privilege. There is no userspace, scheduler, filesystem, network stack or audio. See `docs/ROADMAP.md`.
