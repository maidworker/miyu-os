# FOS userland and Linux-compatibility roadmap

This document distinguishes mechanisms present in source from a complete Linux ABI.
A syscall number being recognized is not proof that its Linux semantics are implemented.

## Implemented in this revision

- A fixed-capacity 16-process round-robin scheduler driven by the existing 100 Hz PIT.
- Each process has a PID, private lower-half page-table tree, user stack, kernel stack,
  saved ring-3 interrupt frame, exit status and saved floating-point state.
- Timer interrupts preempt user processes. Context switches update CR3 and TSS RSP0,
  and preserve x87/SSE state with FXSAVE/FXRSTOR or x87/SSE/AVX state with XSAVE/XRSTOR
  when supported. AVX-512 state is not enabled.
- The Fabric `spawn /path/to/elf` command queues an image. `run /path/to/elf` queues
  its image and starts the queued process set. Processes are scheduled until the set exits.
- `exit`, `exit_group`, `getpid`, `gettid`, root identity queries, monotonic
  `clock_gettime`, `write` to debugcon for fd 1/2, and `sched_yield` are dispatched.
- User-mode exceptions terminate the faulting process rather than panicking the kernel.
- After the final process exits, the scheduler returns to its kernel continuation and
  reclaims exited user frames, private lower-half page tables and process kernel stacks.
- The ELF64 loader accepts static `ET_EXEC` and self-contained `ET_DYN` PIE images.
  PIE uses a fixed load bias and supports `R_X86_64_RELATIVE` relocations only.
- User-page translation checks user/supervisor permissions at each paging level;
  syscall copyin/copyout uses the checked translation path.
- Host tests validate static ELF and PIE mapping, queue multiple processes, and simulate
  round-robin preemption, PID lookup, process exit and the final kernel continuation.

## Still outstanding — do not advertise as supported

### Scheduler and process model

- The scheduler has a fixed 16-slot table and fixed round-robin policy. Priorities,
  blocking/wakeup, wait/reap syscalls, signals, process groups, fork/clone semantics,
  and a general asynchronous process-control API are not implemented.
- `spawn` queues a process; `run` starts the queued set and waits until all processes exit.
  A long-running process therefore retains exited siblings' resources until the entire set
  ends. Immediate per-process reap is outstanding.
- ELF load failures can still leak allocations. Transactional rollback for partially
  constructed address spaces is outstanding.
- Host simulation does not validate the real interrupt/iret context-switch path. The
  scheduler has not yet been exercised in QEMU.

### Linux syscall and libc ABI

- File descriptors backed by VFS objects, terminal `read`, `openat`, `read`, `writev`,
  `pread64`, `lseek`, `fstat`, `newfstatat`, `getdents64`, `mmap`, `munmap`, `mprotect`,
  `brk`, `futex`, `clone`, `execve`, `wait4`, signals, `poll`/`epoll`, sockets, `ioctl`,
  `arch_prctl`, and syscall conformance tests.
- `write` currently targets debugcon only; it is not a terminal or VFS write path.
- `read` is not implemented. Identity syscalls model one root user only.
- A complete libc ABI, including startup, process environment, errno, file descriptors,
  threading integration and the broad syscall surface, is not present.

### Dynamic linking and shared libraries

- A real ELF interpreter (`PT_INTERP`), dependency resolution, SONAME search, symbol
  lookup, symbol versioning, PLT/GOT binding, TLS modules, constructors, unload/refcounts,
  and `dlopen`/`dlsym`/`dlclose`.
- Current PIE support is only for self-contained `ET_DYN` images using RELATIVE relocations.
  It is not a dynamic linker and cannot load shared libraries.

### POSIX threads

- `clone`-based threads, per-thread stacks and TLS, futexes, pthread mutex/condition/rwlock/
  once semantics, cancellation, and thread teardown.
- Preserving processor floating-point state between processes does not provide POSIX
  thread semantics or a userspace pthread runtime.

### Graphics, display, audio, input, and networking

- The existing desktop has a framebuffer compositor/window manager and PS/2 keyboard
  and mouse paths. A stable display-server protocol, client isolation and accelerated GPU
  driver stack remain outstanding.
- Networking protocols and early virtio networking exist in Fabric, but sockets, kernel
  network-device lifecycle, packet queues and Linux socket syscall compatibility are not
  complete.
- There is no usable audio device stack yet: AC'97/HDA/virtio-snd, mixer, PCM buffers,
  timing and an audio service remain to be implemented.
- USB HID, hotplug, input event devices and a unified input service remain outstanding.

### GTK and Firefox runtime

- GTK requires a sufficiently complete libc, pthreads, dynamic linking, file and display
  APIs, fontconfig, FreeType, Cairo/Pango, GLib/GObject and a display backend.
- Firefox additionally requires a much larger syscall surface, threads/TLS, shared
  libraries, sandbox primitives, graphics, audio, networking, certificates and a mature
  POSIX runtime.
- Neither GTK nor Firefox can run on the current kernel. No GTK or Firefox compatibility
  claim should be made until the actual runtime and end-to-end browser test pass.

## Recommended implementation order

1. Add blocking/wakeup, wait/reap, robust ELF load rollback and a dynamic process table.
2. Finish safe user memory access and a VFS-backed file descriptor/syscall layer.
3. Add `mmap`/`munmap`/`mprotect`/`brk`, `clone`, `futex`, TLS and POSIX threads.
4. Implement the ELF interpreter and shared-library loader; then port and test libc.
5. Expose display/input/audio/network services to user processes.
6. Port GLib and GTK, then evaluate Firefox only after its runtime prerequisites pass.
