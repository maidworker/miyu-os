# FOS implementation roadmap

Status reflects the source in this release, not a claim that a feature is production-ready.

| Area | Status in 0.6.0-dev | Next engineering work |
|---|---|---|
| 1. Project and bootable kernel | GRUB ISO for BIOS and UEFI, Multiboot v1, boot modules, own GDT/TSS/IST, graphical panic screen | Reserve the boot arena in the Fabric allocator, ACPI discovery, native UEFI boot without GRUB |
| 2. Physical and virtual memory | Physical bitmap allocator in Fabric; new 4-level page mapping API with 4 KiB map/unmap/translate and 2 MiB page splitting | Connect VMM page-table allocations to the physical allocator; reserve kernel/modules/framebuffer ranges; add heap, page faults, guard pages, NX/W^X |
| 3. Interrupts, timers, keyboard/mouse | New IDT exception/IRQ stubs, PIC remap, PIT at 100 Hz, IRQ queues for PS/2 keyboard and mouse | Add APIC/IOAPIC, HPET/APIC timer, robust PS/2 controller negotiation, USB HID, event abstraction and scheduler tick |
| 4. Framebuffer and compositor | Back buffer, damage rectangles, antialiased shapes, alpha, TrueType text, PAT write-combining framebuffer, SSE2 blits | Runtime mode switching, larger default resolution (needs Fabric header support), GPU driver later |
| 5. Native Fabric window manager | Partial: Fabric now owns drag clamping, resize geometry, resize-edge hit testing and app-window lookup in the opt-in `-FabricRuntime` build; C still owns focus/z-order orchestration, widgets and rendering | Move focus, z-order, input routing, panel/launcher policy and the remaining desktop state into Fabric modules; keep raster and hardware interfaces behind narrow APIs |
| 6. Desktop, taskbar, launcher, apps | Existing C renderer and app screens are retained; PS/2 packet decoding and Set-1 scancode translation can run in Fabric in the opt-in migrated build | Move panel/launcher policy, app registry and application state into Fabric while preserving the current visual behavior |
| 7. Filesystem, processes, applications | RAM VFS plus early virtio-blk and snapshot persistence; ring-3 static ELF and self-contained PIE loader, RELATIVE relocations, user-checked syscall copies, and a small syscall subset | Preemptive scheduler, multi-process lifecycle, VFS file descriptors, full Linux syscall ABI, dynamic linker/shared libraries, page reclamation and signals |
| 8. Networking, permissions, advanced OS | Fabric has early PCI/virtio-net and Ethernet/ARP/IPv4/UDP/TCP foundations; no Linux socket ABI or user-facing network service | Complete NIC lifecycle, sockets, users/groups, capabilities, ACLs, service manager, audio stack and USB HID |

## Immediate next milestone

The storage milestone now has a synchronous legacy virtio-blk path and explicit VFS snapshot command. Next, connect the physical allocator to the page-table allocator and reserve every boot-owned memory range. Then add a kernel heap and a scheduler with a real timer-driven context switch. These are prerequisites for safely moving applications out of the kernel and making the desktop a collection of isolated processes rather than one monolithic loop.


## Security / userspace implementation update

- [x] Add host-side Ed25519 catalog/package signing and verification utility with tamper test.
- [x] Disable remote catalog taps and updates until target-side trust verification and TLS are available.
- [ ] Vendor and link BearSSL; implement TLS 1.2, X.509 chain/hostname/time validation and certificate store.
- [x] Expose RDRAND bytes when CPUID and instruction retries succeed.
- [ ] Add virtio-rng, entropy conditioning and a tested DRBG integration.
- [x] Add ring-3 GDT selectors, TSS RSP0, DPL3 `int 0x80`, private lower page-table trees, ELF64 static executable loader and exit/getpid syscalls.
- [ ] Add preemptive multi-process scheduler, safe copyin/copyout, syscall I/O, wait/reap and page reclamation.
- [ ] Add dynamic ELF/PIE support and QEMU tests for privilege and memory isolation.

See `docs/SECURITY-STATUS.md` and `docs/USERSPACE-ROADMAP.md` for exact limitations and the staged Linux-userland plan. Completed checkboxes above describe implementation present in source; they do not imply QEMU or hardware verification.
