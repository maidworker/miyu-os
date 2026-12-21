# Architecture notes

## Boot

The Fabric Multiboot stub enters long mode on an identity map of the first 4 GiB (2 MiB pages, tables at 0x11a000-0x120000, 64 KiB stack below 0x130000) and runs `kmain`. `kmain` calls `fos_boot_init` with the Multiboot info pointer right after `framebuffer_init`.

`boot/boot.c` parses the memory map, module list and framebuffer fields. It picks an arena of 24 to 48 MiB plus the modules' size, at or above 16 MiB and below 4 GiB, that overlaps none of the info structures, module images or reserved regions. It copies every module into the arena, relocates `desktop.bin` into it, and keeps the rest as the desktop heap, with a 1 MiB stack at the top.

`fos_desktop_run` (`arch/x86_64/platform.c`) then loads the new GDT and TSS (`cpu.c`), starts the IDT, PIC, PIT and PS/2 IRQs, calibrates the TSC, maps RAM above 4 GiB, maps the framebuffer write-combining, builds the `FosApi` table and switches to the arena stack to enter the payload. A boot failure shows a text panic instead of a blank screen.

## Kernel image and payload

The kernel image holds boot, CPU, paging, interrupt, panic and platform code. The desktop, renderer, PNG, TrueType and apps are in `desktop.bin`, a position-independent payload linked at 0x1000 with `--emit-relocs`. `tools/make_payload.py` extracts the `R_X86_64_64` relocations into a table. The payload only reaches the kernel through `FosApi` (`include/fos.h`); `payload/entry.c` turns it back into the `fos_*` functions the UI code calls, and the host harness implements those same functions directly.

## Memory

`paging.c` works on the active CR3 with a static pool of 192 table pages. `fos_vmm_map_large` installs 2 MiB mappings with PWT/PCD, used for high RAM and the framebuffer. The 4 KiB map, unmap and translate calls from 0.5 are unchanged. The PAT MSR is programmed so entry 1 (PWT only) is write-combining.

## Interrupts and exceptions

`interrupts.S` has the entry stubs and `interrupts.c` the IDT, PIC remap, PIT at 100 Hz and PS/2 queues. It is built with `-mgeneral-regs-only` so interrupts never disturb SSE state. NMI, double fault and machine check run on IST stacks. Every CPU exception calls `fos_panic`, which draws registers, CR2, CR3 and the bytes at RIP with the built-in 8x16 fallback font.

## Display

The UI draws to an ARGB back buffer. Only changed rectangles go to the framebuffer through `fos_display_blit`, which uses SSE2 for 32-bit BGR and converts for other channel layouts and 24-bit modes.
