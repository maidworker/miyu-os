# Changelog

## 0.7.0-dev
- Add a generic 512-byte block API and a legacy PCI virtio-blk driver with a bounded synchronous request path.
- Add versioned, checksummed VFS snapshots for `/home`, `/usr`, `/opt` and `/var/lib/pkg`; restore at VFS initialization and expose `sync` in the shell.
- Attach a persistent 128 MiB `fos-data.img` to the BIOS/UEFI QEMU launchers; the image survives VM restarts.
- Add a shell with pipes, redirection, variables, globbing, scripts and Tab completion, a RAM filesystem, and common file, text, system and network commands.
- Add `brew` and `flatpak` package management with a built-in catalog, dependencies, upgrades and a remote catalog. Remove the placeholder Firefox package.
- Add ICMP echo, an ARP table, DNS retries and reply checks, and TCP retransmission of SYN and data with a 32 KiB receive window.
- Fix the framebuffer colour channel offsets read from the Multiboot header.
- Fix globals after the first string global booting as zero in freestanding Fabric builds.
- Fix transmitted network frames being shifted and truncated, and the receive ring index.
- Fix TCP dropping data, and accepting FIN ahead of it, when the receive buffer was busy.
- Raise the boot module limit to 128.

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

## Unreleased — security and ring-3 foundation

- Added Ed25519 host tooling for catalog and package signing, with tamper-rejection tests.
- Disabled remote package catalog taps and updates until target-side Ed25519 verification and TLS are available (fail closed).
- Added an explicit TLS policy module; HTTPS remains unavailable rather than falling back to HTTP.
- Added RDRAND entropy retrieval when supported by CPUID.
- Added ring-3 GDT selectors, TSS RSP0 updates, a DPL3 `int 0x80` gate, user/supervisor page mappings, cloned process address spaces, a bounded page-frame pool, and a static ELF64 loader.
- Added `run` for trusted static ELF64 executables, with `exit` and `getpid` syscalls.
- Added an ELF ring-3 exit test fixture. Preemptive scheduling, safe user copy, complete
  failure-path rollback, and QEMU execution verification remain outstanding.

## Userland memory lifecycle update

- Added a reusable physical-page free list for the reserved process page pool, while
  retaining an explicit contiguous-page allocator for kernel stacks.
- Added private lower-half page-table teardown. User leaf frames and cloned page-table
  pages are returned to their respective allocators; shared upper-half kernel mappings
  are not reclaimed.
- The synchronous ELF runner now switches back to the kernel address space and reclaims
  the exited process address space and kernel stack on normal termination.
- This does not add preemptive scheduling, multiple concurrent processes, dynamic linking,
  POSIX threads, or Firefox compatibility. Loader failure-path rollback remains future work.


## Unreleased — preemptive process scheduling

- Added a PIT-driven round-robin scheduler for up to 16 ring-3 processes.
- Added per-process saved interrupt frames and CR3/TSS stack switching.
- Preserved x87/SSE state with FXSAVE/FXRSTOR and enabled x87/SSE/AVX XSAVE state when supported.
- Added process queueing through the kernel API and Fabric `spawn` command; `run` starts queued processes.
- Wired timer preemption, `sched_yield`, process exit, and user-mode faults into scheduling.
- Reclaims exited address spaces and kernel stacks after returning to the kernel continuation.
- Updated the userland API version check to match the kernel API version (2).
- Added host coverage that queues multiple independent ELF process images.
