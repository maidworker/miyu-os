# Fabric migration: first runtime slice

The `-FabricRuntime` build path moves a first set of FOS runtime responsibilities into the main Fabric workspace while preserving the existing desktop renderer and visual layout.

## Fabric-owned code in this slice

| Fabric module | Responsibility moved from C |
|---|---|
| `packages/fos/src/mem.f` | Fabric-owned byte-copy, move, fill and compare primitives, exposed through the native x86-64 pointer ABI |
| `packages/fos/src/str.f` | `strlen`, `strcmp` and `strncmp` implementations |
| `packages/fos/src/fmt.f` | `fmt_size` and `fmt_kib` formatting |
| `packages/fos/src/wm.f` | Window drag clamping, resize geometry, resize-edge hit testing and app-window lookup |
| `packages/fos/src/input.f` | Set-1 scancode translation and PS/2 three-byte mouse packet decoding |
| `packages/fos/src/apps.f` | Terminal line-buffer output, terminal editing/history/scroll state, command tokenization and command/application lookup, Files selection, Settings scrolling and settings-action routing |

`packages/fos/src/runtime.f` is the package entry assembled from those source modules and `lib.f`. The FOS build script composes the same modules with `kernel.f` for the kernel build and compiles a separate freestanding object for the desktop payload.

## C that remains

- `gfx/` stays C: pixel rasterization, PNG decoding, TrueType glue and the existing heap.
- `ui/desktop.c` remains the shell/rendering coordinator. It owns drawing, damage tracking, app callbacks, panel/launcher behavior and event dispatch. Widget registration/hit testing, window-stack/focus state and window lifecycle geometry now call Fabric in the migrated build.
- `ui/apps.c` remains the C rendering and hardware-facing adapter for app screens. In the Fabric-runtime profile, terminal output-buffer management, terminal editing/history/scroll state, command parsing and dispatch lookup, app-name lookup, Files selection, Settings scrolling and Settings action routing are implemented in `apps.f`. C retains terminal command effects that require kernel/hardware services, all app drawing, font/image previews and graphics calls.
- `ui/format.c` retains `kfmt`, because the current C callers use its variadic interface. The size-formatting helpers move to Fabric in the migrated build.
- `boot/libc.c` is excluded from the migrated build. The Fabric freestanding runtime already supplies the standard low-level memory builtins in `src/kernel/rt.asm`; the weak C copies in `boot/libc.c` were redundant. Fabric now supplies the string routines that were still implemented there. The separate `mem.f` module provides explicit Fabric memory operations for FOS code.
- `boot/fabric_libc.c` is the narrow string ABI adapter; `boot/fabric_ui.c` bridges formatting, input, widget-registry and window-manager calls. Both forward native pointer arguments directly into Fabric exports. They do not implement the migrated algorithms.

Exported freestanding Fabric functions now accept and return `raw::Block` as native 64-bit pointers. The compiler emits pointer parameters and pointer results as x86-64 integer-register ABI values; no pointer is converted through `double`. Numeric values such as lengths, coordinates and flags remain `double` in this initial runtime slice. `raw::Block` is intentionally opaque: Fabric can dereference it only through the checked/unsafe raw-memory operations.

## Build and test

The established build remains the default. To exercise the migration path on Windows:

```powershell
.\run.ps1 -FabricRuntime -FabricExe "$HOME\OneDrive\Desktop\Fabric\target\release\fabric.exe"
```

The migrated path excludes `boot/libc.c`, builds the string adapter into the kernel and the UI adapter into the payload, compiles `str.f` into the kernel and the ABI/memory/string/format/window/input/application modules into the desktop payload, and keeps the same C graphics and application renderer. The native pointer ABI and migration sources have regression coverage in the Fabric test suite. The complete compiler test suite, FOS link and QEMU boot still need to be run on the Windows toolchain.

The normal `run.ps1` command without `-FabricRuntime` remains the known-good fallback until the migrated build has been boot-tested.

## Measured ownership baseline

Run `python tools/count_sources.py --fabric-root <path-to-Fabric>` from the FOS directory. The counter includes compiled FOS `.c` implementation files and the kernel plus `packages/fos/src` Fabric modules. It excludes blank/comment-only lines, tests, third-party code, generated output, the non-migrated `boot/libc.c`, and the duplicate aggregate `runtime.f`. Assembly is tracked separately and is not included in the C/Fabric percentage.

Using the same active Fabric-runtime counting profile on both archives, the starting snapshot measures 3,638 C implementation lines and 1,521 Fabric implementation lines (29.5% Fabric / 70.5% C). After this update, it measures 3,647 C lines and 1,791 Fabric lines (32.9% Fabric / 67.1% C), an improvement of 3.4 percentage points. Approximately 2,288 additional C implementation lines must move to Fabric under a pure line-transfer model. The earlier all-branch count of 3,728 C lines is retained only as the original baseline recorded in the first migration notes. The largest remaining targets are `ui/desktop.c` (about 1,060 active C lines), `ui/apps.c` (547 active C lines, mostly drawing and hardware-facing presentation), `gfx/png.c` (330 lines) and `gfx/gfx.c` (258 lines). The renderer, PNG decoder and TrueType integration remain C by design for now. This is not yet the 75/25 target.


## December 21 desktop-state migration update

The Fabric runtime now also owns the following desktop/window-manager operations:

- Window-stack removal, raising, focus-next selection and fallback focus selection.
- Window hit testing in z-order, including the existing four-pixel non-maximized border allowance.
- Window creation: free-slot selection, open-window count, initial placement, size clamping and C-compatible record initialization.
- Window close/minimize state changes and maximize/restore geometry.
- Widget registration, per-owner widget-list replacement, hover-state comparison and reverse-order widget hit testing.

The C desktop remains responsible for rendering, damage tracking, input orchestration, popup drawing, application callbacks and the overall desktop loop. `boot/fabric_ui.c` is an ABI adapter only; the migrated algorithms are implemented in the Fabric modules. The ABI layouts are guarded by C static assertions for 16-byte `Rect`, 56-byte `Window` and 24-byte widget records, with matching `FosDesktopWindow` and `FosWidgetRecord` declarations in Fabric.

`packages/fos/src/runtime.f` is regenerated from `lib.f`, `mem.f`, `str.f`, `fmt.f`, `wm.f` and `input.f`. The build's Fabric module list now includes `lib.f` as well.

The source counter supports `--profile fabric-runtime` (default) and `--profile legacy`. The Fabric-runtime profile counts only the active `FOS_FABRIC_RUNTIME` conditional branch in C files, rather than counting both sides of the same compile-time choice. This is the relevant ownership measurement for the migrated build.

Validation in this update: the modified C desktop and ABI adapter compile with Clang using `-Wall -Wextra -Werror` in both the Fabric-runtime and legacy desktop configurations; runtime aggregate synchronization and source counting pass. The Fabric compiler, full mixed-language link and QEMU boot were not available in this environment, so the new Fabric functions still require compilation and boot verification on the Windows toolchain before this migration can be considered production-ready.


## December 21 application-logic migration update

The Fabric runtime now owns additional application behavior in `packages/fos/src/apps.f`:

- Terminal output-line splitting, bounded line-buffer insertion and oldest-line eviction.
- Terminal editing, insertion/deletion, cursor movement, command history and scroll state.
- Terminal command tokenization and command classification, including theme/accent argument lookup and application-name lookup.
- Files application selection and keyboard navigation.
- Settings scrolling and widget-ID-to-action routing; Fabric updates the panel/clock/date state while C invokes the required rendering or platform side effects.

`ui/apps.c` remains responsible for drawing, font/image previews and the actual system operations behind terminal commands. The normal non-Fabric build retains its original C implementations as a fallback. The runtime bundle and compiler regression test now include `apps.f`.

The updated active-profile source counter reports 3,603 C lines and 2,075 Fabric lines: 36.5% Fabric ownership. This is a measured improvement, not the 75/25 target. Clang `-Werror` syntax checks pass for both the Fabric-runtime and legacy `ui/apps.c` branches. The Fabric compiler, complete mixed-language link and QEMU boot still need verification on the Windows toolchain.

## December 23 desktop, renderer and PNG port

This replaces the "not yet 75/25" status and the two-profile description above.

- `ui/desktop.c`, `ui/apps.c`, `gfx/gfx.c`, `gfx/png.c`, `payload/entry.c` and `boot/fabric_ui.c` are deleted. Their behaviour is in `desktop.f`, `views.f`, `gfx.f`, `png.f`, `core.f` and `platform.f`.
- The Fabric build is now the only build. `--fabric-runtime` and `-FabricRuntime` are accepted and ignored.
- The compiler gained `@abi` annotations for `@extern`, `@export` and `@indirect`, `@indirect` calls through function pointers, compiled `raw::address` and bit operations, and the `raw::blend32` and `raw::mask32` pixel operations.
- Fixed: arrow-up in the terminal only ever recalled the newest command, because `fos::app_terminal_key` did not store the history position.
- Measured with `tools/count_sources.py`: 1,293 C lines and 7,091 Fabric lines, 84.6% Fabric (38.7% before). Fabric has no one-line blocks, so the ports are longer than the C they replace.
- Verified on Linux with Clang and `ld.lld`: 50 host-harness screenshots match the previous C build except for heap-usage and glyph-count numbers, and the ISO boots in QEMU under BIOS and UEFI (OVMF). Under BIOS, dragging, the Files, Settings and Monitor apps and `poweroff` were exercised.
- Not verified: `run.ps1` on Windows and real hardware.

