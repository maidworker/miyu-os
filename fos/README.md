# FOS — Fabric Operating System 0.7.0-dev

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
- **Source ownership.** `python3 tools/count_sources.py --fabric-root ../Fabric` reports 87.2% Fabric, 12.8% C in this build profile. The remaining C is boot, CPU, paging, process/interrupt entry, platform and panic code, the heap, the TrueType wrapper and `kfmt`. There is no second, all-C build of the desktop any more.
- **Speed.** Under QEMU without hardware acceleration a redraw averages about 76 ms, against 35 ms for the C renderer. Fabric numbers are all f64, and emulated floating point is slow.
- Ring-3 execution now has a 16-slot, PIT-preempted round-robin process set with per-process interrupt frames, address spaces, kernel stacks and x87/SSE/AVX context (XSAVE when supported). `spawn` queues static ELF64 or self-contained PIE images; `run` starts the queued set. Wait/reap syscalls, blocking, signals, shared libraries and Linux ABI compatibility are still absent; see `docs/SECURITY-STATUS.md`.
- Networking covers PCI discovery, legacy virtio-net, Ethernet, ARP, IPv4, ICMP echo, UDP, DHCP, DNS A lookups and a single-connection TCP/HTTP client. HTTPS is not enabled and remote package catalogs fail closed. IPv6, sockets, congestion control and concurrent connections are not implemented. Network commands block the desktop until they finish.
- The ELF loader supports trusted static ELF64 `ET_EXEC` files and self-contained `ET_DYN` PIE images using `R_X86_64_RELATIVE` relocations. It does not support dynamically linked executables, Linux application compatibility, Homebrew bottles or Flatpak bundles. `brew` and `flatpak` manage FOS packages made of shell scripts and data files.
- `sudo` guards against mistakes. It is not a security boundary.

## Terminal

`help` lists the commands and `man NAME` explains one. The shell supports pipes, `>`, `>>`, `<`, `;`, `&&`, `||`, quoting, variables, `*` and `?`, scripts, history and Tab completion. Files are held in RAM and are lost at power off. `/home/fos` and `/tmp` are writable without `sudo`; boot modules appear read-only under `/boot`.

## Packages

The built-in catalog is `assets/runtime/packages/catalog.repo`. Remote catalog taps are currently disabled because the kernel does not yet verify Ed25519 signatures or provide TLS. Do not attempt to bypass this policy. Each built-in entry has this form:

```text
@package name
version: 1.0
kind: formula
desc: One line
depends: other names
--- /usr/bin/name
echo "script body"
```

`kind: flatpak` entries also take `id:` and `exec:`. Files may only be installed under `/usr` or `/opt`. `brew tap URL` currently fails closed. Host-side Ed25519 signing and verification helpers are in `tools/security/repo_sign.py`; they do not replace target-side signature verification.


## Persistent block storage (new)

The runtime now includes a legacy PCI virtio-blk driver and a small block-device API.
The QEMU launcher creates `build/fos-data.img` (128 MiB) on first run and attaches it
as a virtio block device. The image is retained between launches.

The VFS snapshot layer restores and saves `/home`, `/usr`, `/opt` and `/var/lib/pkg`.
Use `sync` in the terminal to write a snapshot. The snapshot is written to sectors
after a small header sector and validated with a version and checksum during boot.
`/boot`, `/tmp`, `/run` and other volatile state are intentionally excluded.

This is an early single-request, synchronous storage path, not a general-purpose
filesystem. It currently targets the legacy virtio PCI I/O transport used by QEMU;
it does not provide AHCI/NVMe, FAT32, concurrent block requests, journaling, or
crash-consistent multi-generation snapshots. Run `sync` before powering off.
The `sync` command reports failure if no compatible disk is present or the snapshot
cannot be written.

## Ring-3 process prototype

The kernel now has ring-3 selectors, a DPL3 `int 0x80` gate, private lower-half page-table trees, a bounded page-frame pool, and a loader for static ELF64 `ET_EXEC` and self-contained PIE images. `spawn /path/to/program` queues an image; `run /path/to/program` queues that image and starts the round-robin process set. The PIT preempts user processes at 100 Hz, with per-process CR3, kernel stack, saved interrupt frame and x87/SSE/AVX state. `exit`, `exit_group`, `getpid`, `gettid`, identity queries, monotonic `clock_gettime`, `write` to debugcon and `sched_yield` are implemented. User copies validate mappings and permissions. This remains an early process foundation, not a Linux-compatible runtime: wait/reap, blocking, signals, VFS descriptors, dynamic linking, TLS and POSIX threads remain outstanding. QEMU execution is still required before relying on the privilege-transition and scheduler paths.

## HTTPS and package signing

`tools/security/repo_sign.py` signs/verifies exact catalog and package bytes using Ed25519. The target currently disables remote catalog taps and updates. BearSSL is not yet linked; `tls.f` deliberately reports HTTPS unavailable instead of silently downgrading to HTTP. RDRAND is exposed through `fos_entropy_get`, but no complete DRBG/virtio-rng path exists yet.

## Native platform direction

FOS is intended to be an independent OS with its own kernel, userland, services,
filesystem hierarchy, and signed package repositories. It must not borrow a host Linux
root filesystem, libraries, chroot, container, or kernel. Linux application support, if
added, will be implemented as an ABI inside FOS itself. See
[`docs/NATIVE-PLATFORM-CONTRACT.md`](docs/NATIVE-PLATFORM-CONTRACT.md) for the boundary
and the initial FPKG/1 package build format.

The first `.fpk` builder, verifier, and repository index generator are host-side
publishing tools. The running FOS package manager does **not** yet install `.fpk`
archives or verify Ed25519 signatures on-target; the existing script/data catalog remains
a prototype. Firefox is not supported.
