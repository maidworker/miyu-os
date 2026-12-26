# Validation record for 0.6.0-dev

This record predates the Fabric port of the desktop. See the last section of `FABRIC-MIGRATION.md` for what has been checked since.

## Verified

- Every kernel and payload C file compiles with `-Wall -Wextra -Werror` under Clang 18 (`--target=x86_64-elf`) and under GCC, and links with `ld.lld` and GNU `ld`. `tools/build.py` runs this exact sequence.
- Host harness (`tests/host`): builds the UI against a fake platform, replays scripted PS/2 input and writes PPM screenshots. Covers the terminal, launcher search, themes, Settings, Monitor, Task Manager, About and the context menu.
- QEMU boot test (`tests/qemu/build.sh`, `tests/qemu/drive.py`): a test Multiboot kernel that mimics the Fabric stub (same page-table addresses, stack and SSE setup) plus the real boot, CPU, paging, interrupt, panic and platform code and the real payload and assets.
  - BIOS and UEFI (OVMF) both reach the desktop from the same ISO.
  - 800x600 and 1280x720 framebuffers, driven by keyboard and mouse through the QEMU monitor.
  - `info`, `cpu` and `mem` report 31 modules, write-combining on, PAT and NX, a calibrated TSC, and 3 GiB of RAM above 4 GiB mapped with `-m 6G`.
  - The `panic` command shows the graphical panic screen.
  - A payload built with GCC and GNU `ld` boots the same as the Clang one, which exercises the relocation path.

The host harness is built with `FABRIC_EXE=/path/to/fabric tests/host/build.sh`, then run as `build/host/desktop assets/runtime <output-dir>`.

`tests/qemu/build.sh` also needs `FABRIC_EXE`, because it builds the payload with `tools/build.py`.

Run it with:

```sh
tests/qemu/build.sh
python3 tests/qemu/drive.py build/qemu-test/fos.iso /tmp/out bios 12 type:info key:ret shot:info
python3 tests/qemu/drive.py build/qemu-test/fos.iso /tmp/out uefi 25 shot:desktop
```

Set `MB_W` and `MB_H` for `build.sh` to change the test header's requested resolution, and `QMEM` for `drive.py` to change RAM.

## Not verified

- `kernel.f` with the Fabric compiler. The environment had no Fabric build. The edit is one extern declaration and one call (`boot_init`).
- The real Fabric-built `fos.elf`. The test kernel copies the stub's layout from the prebuilt 0.5 ELF, but the real stub could differ in a way not visible there.
- `run.ps1` on Windows, including the GRUB for Windows image with the added video modules.
- Real hardware. Only QEMU (TCG) was used, so PAT write-combining speed, PS/2 behaviour on USB-legacy machines and UEFI firmware quirks are untested.
- Dragging, resizing and snapping windows. They compile and run in the host harness but were not exercised by a script.


## Added storage path — validation pending

The current development tree adds `block.f`, `virtio_blk.f` and `persist.f`.
The block driver is written for the legacy virtio PCI I/O transport and the QEMU
launchers attach a persistent raw disk image. The VFS snapshot format is bounded
to 4 MiB and includes a version and checksum.

These additions have **not** been compiled or exercised in this environment:
Rust/Cargo, the x86-64 cross compiler, GRUB tooling and QEMU are unavailable here.
Before treating storage as verified, build the updated Fabric compiler, boot the
ISO with a fresh disk image, create files under `/home`, run `sync`, reboot with
the same image, and confirm the files are restored. Also test no-disk, full-disk,
flush-unsupported and interrupted-write cases.


## Scheduler and ring-3 process checks — host verified, QEMU pending

- GCC host compile with `-Wall -Wextra -Werror` passes for all kernel C translation units, including CPU, paging, process and interrupt code.
- GNU assembler compiles `interrupts.S`, `start.S` and `user.S`.
- `tests/user/test-loader-host.sh` validates static ELF and self-contained PIE mappings, queues multiple process images, and simulates round-robin timer preemption, PID lookup, exit and final kernel-continuation selection. This is a C-level host simulation; it does not execute real `iretq` transitions or hardware timer interrupts.
- `python3 tools/security/test_repo_sign.py` passes: valid Ed25519 catalog/package signatures verify and a modified catalog is rejected.
- `python3 tests/security/test_fail_closed.py` passes: the package manager does not search remote catalogs and tap/update paths cannot fetch unsigned content.
- The real Fabric compiler build, kernel link, QEMU ring-3 transition, timer-driven stack/CR3 switch, syscall exit, user-fault isolation, TLS handshake, X.509 validation and remote catalog verification have not been run in this environment. See `docs/SECURITY-STATUS.md` for incomplete features and security restrictions.
