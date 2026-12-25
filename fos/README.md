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
kernel.f             Fabric kernel entry
boot/                Multiboot parsing, boot modules, payload loader, string shims, fallback font
arch/x86_64/         cpu, platform, panic, paging, interrupts, stack switch
payload/             linker script for the desktop payload
gfx/                 heap and TrueType (C)
ui/                  kfmt, used by the panic screen
include/             shared headers
assets/runtime/      files shipped to the ISO as boot modules
assets/icons/src/    Breeze SVG sources
third_party/         stb_truetype
tools/               build.py, make_payload.py, make_grub_cfg.py, prepare_assets.py, make_fallback_font.py, count_sources.py
tests/host/          host-side UI harness with scripted input and screenshots
tests/qemu/          QEMU boot test kernel, BIOS and UEFI driver
```

The desktop, window manager, apps, 2D renderer and PNG decoder are Fabric modules in `packages/fos/src` of the Fabric workspace.

## Why there is a desktop payload

The Fabric `--boot multiboot` stub puts its page tables at 0x11a000, so the kernel image's code must stay below 0x119000. The old build was already at 98 KB of that budget. The desktop, renderer, PNG and TrueType code is about 570 KB, so it is built as a separate position-independent blob, `desktop.bin`, and loaded as one more GRUB module. The kernel image keeps only the boot, CPU, paging, interrupt and panic code, which is smaller than the C it replaces. `tools/make_payload.py` packs the linked payload with its relocation table, and `boot/boot.c` relocates it into RAM.

## Build

Requirements: the Fabric compiler built from the workspace that ships with this version, that workspace itself, `x86_64-elf-gcc` (or Clang with the `x86_64-elf` target), `x86_64-elf-ld` (or `ld.lld`), Python 3 (standard library only), `grub-mkrescue` with `xorriso`, `mtools` and the GRUB BIOS and x86_64-efi modules, and QEMU. OVMF is needed only for `--uefi`.

`FABRIC_ROOT` defaults to the `Fabric` folder beside this one.

Linux:

```sh
cargo build --release --manifest-path ../Fabric/Cargo.toml
export FABRIC_EXE=$PWD/../Fabric/target/release/fabric
./run.sh            # BIOS
./run.sh --uefi     # UEFI via OVMF
./run.sh --no-run   # build build/fos.iso only
```

Windows:

```powershell
.\run.ps1 -FabricRoot "C:\path\to\Fabric"
```

`run.ps1` builds the compiler, then a BIOS ISO with the GRUB for Windows install. It needs `python` on PATH.

To regenerate `assets/runtime` from sources: `python3 tools/prepare_assets.py` (needs `fonttools`, Pillow and `rsvg-convert` or Inkscape). The generated files are checked in, so a normal build does not need this.

## Status and limits

- **Resolution.** The Fabric multiboot header asks for 800x600x32 and GRUB honours the header over `gfxpayload`. The desktop adapts to any size the bootloader returns (verified at 1280x720 with the test kernel), so a larger default needs the header changed inside the Fabric compiler.
- **Source ownership.** `python3 tools/count_sources.py --fabric-root ../Fabric` reports 84.6% Fabric, 15.4% C. The C that remains is boot, CPU, paging, interrupts, the platform and panic code, the heap, the TrueType wrapper and `kfmt`. There is no second, all-C build of the desktop any more.
- **Speed.** Under QEMU without hardware acceleration a redraw averages about 76 ms, against 35 ms for the C renderer. Fabric numbers are all f64, and emulated floating point is slow.
- Applications still run in kernel privilege. There is no userspace or scheduler.
- Fabric includes PCI discovery, legacy virtio-net, Ethernet, ARP, IPv4, UDP, DHCP, DNS A lookups, and a synchronous single-connection TCP/HTTP client. Run FOS under the provided QEMU scripts for a user-mode network and use `fetch http://host/path` in Terminal. Fetch currently supports cleartext HTTP only; HTTPS/TLS, IPv6, general-purpose sockets, TCP retransmission/congestion control, and multi-connection concurrency are not implemented.
- The Terminal exposes a basic `sudo` privilege session, a `brew` package catalog, and a preinstalled Firefox package marker. A complete browser binary and browser UI are not yet shipped.
