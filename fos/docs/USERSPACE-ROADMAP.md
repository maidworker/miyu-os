# FOS userland and Linux-compatibility roadmap

This document is deliberately conservative: a Linux syscall number being recognized is
not the same as implementing the Linux ABI, and a kernel facility is not complete until
it has isolation, lifecycle handling, and runtime tests.

## Implemented in this revision

- The ELF64 loader accepts static `ET_EXEC` images and self-contained `ET_DYN` PIE images.
- PIE load bias is `0x40000000`; the loader applies `R_X86_64_RELATIVE` relocations.
- The loader rejects `DT_NEEDED`, PLT relocations, malformed relocation tables, invalid
  segment bounds, and unsupported ELF layouts rather than silently running a broken image.
- Added user-page translation that checks the user/supervisor bit at every paging level
  and optionally checks write permission. Kernel syscall copies use this path.
- Added a small x86-64 syscall subset: `write` to file descriptors 1 and 2 via QEMU's
  debug console port, `getpid`, `gettid`, root identity queries, `clock_gettime` for
  monotonic clocks, `exit`, `exit_group`, and a single-task `sched_yield` no-op.
- Added host tests for static ELF loading, PIE loading, and a real relative relocation.

## Still outstanding — do not advertise as supported

### Scheduler and process model
- Preemptive multi-process scheduling, per-task saved interrupt frames, run queues,
  priorities, blocking/wakeup, wait/reap, signals, and process groups/fork/exec semantics.
- The current loader runs one user process synchronously. It is not a process scheduler.
- A reusable physical-page free list and private address-space teardown now reclaim user
  leaf frames, cloned lower-half page tables, and the process kernel stack after a normally
  exited synchronous process. Shared upper-half kernel mappings are not freed.
- ELF load failures can still leak allocations; rollback for partially constructed address
  spaces is outstanding.
- The current `sched_yield` implementation is only a compatibility no-op because there
  is only one runnable task.

### Linux syscall and libc ABI
- File descriptors backed by VFS objects, `openat`, `read`, `writev`, `pread64`,
  `lseek`, `fstat`, `newfstatat`, `getdents64`, `mmap`, `munmap`, `mprotect`, `brk`,
  `futex`, `clone`, `execve`, `wait4`, signals, `poll`/`epoll`, sockets, `ioctl`,
  `arch_prctl`, robust copyout coverage, and syscall conformance tests.
- `write` currently targets debugcon only; it is not a terminal or VFS write path.
- `read` is not implemented. The identity syscalls model a single root user only.

### Dynamic linking and shared libraries
- A real ELF interpreter (`PT_INTERP`), dependency resolution, SONAME search, symbol
  lookup, symbol versioning, PLT/GOT lazy/eager binding, TLS modules, constructors,
  unload/refcounts, and `dlopen`/`dlsym`/`dlclose`.
- Current PIE support is only for self-contained `ET_DYN` images using RELATIVE relocations.
  It is not a dynamic linker and cannot load shared libraries.

### POSIX threads
- `clone`-based threads, per-thread stacks and TLS, scheduler integration, `futex`,
  pthread mutex/condition/rwlock/once semantics, cancellation, and thread teardown.
- Kernel atomics alone do not provide POSIX thread compatibility.

### Graphics, display, audio, input, and networking
- The existing desktop has a framebuffer compositor/window manager and PS/2 keyboard
  and mouse input paths. A stable display-server protocol, client isolation, and
  accelerated GPU driver stack remain outstanding.
- Networking protocols and early virtio networking exist in Fabric, but sockets,
  kernel network device lifecycle, packet queues, and Linux socket syscall compatibility
  are not complete.
- There is no usable audio device stack yet: AC'97/HDA/virtio-snd, mixer, PCM buffers,
  timing, and an audio service remain to be implemented.
- USB HID, hotplug, input event devices, and a unified input service remain outstanding.

### GTK and Firefox runtime
- GTK requires a sufficiently complete libc, pthreads, dynamic linking, file and display
  APIs, fontconfig, FreeType, Cairo/Pango, GLib/GObject, and a display backend.
- Firefox additionally requires a substantially larger syscall surface, threads/TLS,
  shared libraries, sandbox primitives, graphics acceleration/software rendering,
  audio, networking, certificates, and a mature POSIX runtime.
- Neither GTK nor Firefox can run on the current kernel. Porting them before the ABI
  foundation is complete would produce a large collection of nonfunctional stubs.

## Recommended implementation order

1. Make the process/address-space model reclaimable; add preemptive scheduling and wait/reap.
2. Finish safe user memory access and a VFS-backed file descriptor/syscall layer.
3. Add `mmap`/`munmap`/`mprotect`/`brk`, `clone`, `futex`, TLS, and POSIX threads.
4. Implement the ELF interpreter and shared-library loader; then port a small libc.
5. Expose display/input/audio/network services to user processes.
6. Port GLib and GTK, then evaluate Firefox only after its runtime prerequisites pass.
