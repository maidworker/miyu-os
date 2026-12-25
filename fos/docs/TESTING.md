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
