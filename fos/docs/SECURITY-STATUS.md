# FOS security implementation status

This document distinguishes implemented mechanisms from work that is not yet safe to enable.

## Repository and package trust

- `tools/security/repo_sign.py` generates Ed25519 keypairs and signs/verifies the exact bytes of catalog and package artifacts. Detached signature envelopes include artifact type, byte count and SHA-256 digest; verification checks all metadata and then verifies Ed25519.
- `tools/security/test_repo_sign.py` tests valid catalog and package signatures and proves a modified catalog is rejected.
- Usage: `python3 tools/security/repo_sign.py keygen --private repo.key --public repo.pub`, then `sign-catalog`/`verify-catalog` or `sign-package`/`verify-package`. Keep `repo.key` offline; only the public key belongs in a future kernel trust store.
- The FOS package manager currently accepts only the built-in boot catalog. Remote taps and updates fail closed. This is deliberate: the kernel does not yet contain an Ed25519 verifier, and accepting a host-side signature without verifying it in the target would be a security bug.
- Do not put the repository private key in the source tree or ISO. Keep it offline and use a separate public key for the eventual kernel trust anchor.

## HTTPS / BearSSL

- `tls.f` is a policy boundary that reports HTTPS unavailable. The HTTP client remains HTTP-only and is not used for remote package catalogs.
- BearSSL source is not yet vendored or linked. `third_party/bearssl/README.md` records the required pinned source, entropy, X.509, hostname and negative-test work. This is not a TLS implementation.
- `fos_entropy_get()` exposes RDRAND output when CPUID reports RDRAND and hardware retries succeed. It has no virtio-rng fallback or conditioning/health-test layer yet; do not treat it as a complete DRBG.

## Ring-3 execution foundation

Implemented in this revision:

- Ring-3 code/data descriptors (selectors 0x33/0x2b) and a TSS `RSP0` setter.
- A DPL3 `int 0x80` interrupt gate and a syscall dispatcher.
- User/supervisor page-table bits are propagated through all paging levels; NX is retained in leaf mappings.
- A separate address-space root is created by cloning the lower-half page-table hierarchy. Upper-half kernel mappings are shared; lower-half page-table structures are private.
- A bounded 8 MiB page-frame pool is carved out of the boot arena and excluded from the Fabric heap.
- An ELF64 loader maps static `ET_EXEC` and self-contained `ET_DYN` PIE images with per-segment write/execute permissions. PIE uses a fixed load bias and supports `R_X86_64_RELATIVE` relocations only; `DT_NEEDED` and PLT relocations are rejected. A user stack and kernel stack are created.
- `spawn /path/to/program` queues an ELF image; `run /path/to/program` queues that image and starts the runnable set. The scheduler supports up to 16 processes with PIT-driven 100 Hz round-robin preemption, per-process saved interrupt frames, address-space roots, kernel stacks, PIDs and exit codes.
- Context switching updates CR3 and TSS RSP0. x87/SSE state uses FXSAVE/FXRSTOR; XSAVE/XRSTOR preserves x87/SSE/AVX state when supported (AVX-512 state is not enabled).
- The syscall subset includes `write` to debugcon for fd 1/2, `exit`, `exit_group`, `getpid`, `gettid`, root identity queries, monotonic `clock_gettime`, and `sched_yield`. `read` is not implemented and returns `-ENOSYS`; other unsupported calls return `-ENOSYS`.
- User exceptions are converted into process termination instead of panicking the kernel. Exited address spaces and kernel stacks are reclaimed after the queued process set has returned to the kernel continuation.
- `tests/user/test-loader-host.sh` validates static ELF and PIE mapping permissions, queues multiple process images, and host-simulates round-robin preemption and process exit. It does not execute real `iretq` transitions or validate hardware interrupt stack switching.

Not implemented yet; therefore this is **not a complete process subsystem**:

- The scheduler is fixed round-robin with a static 16-process table. There are no priorities, blocking/wakeup, wait/reap syscalls, signals, process groups, fork/clone semantics or asynchronous process-control API. `spawn` queues an image; `run` starts the queued set and waits until all tasks exit.
- Reclamation is deferred until the entire queued set exits. A long-running process keeps exited siblings’ resources allocated; per-process reap is outstanding. Failed ELF loads can still leak partially allocated mappings/frames because transactional rollback is not complete.
- There is no VFS-backed file descriptor layer or terminal `read`. Dynamic interpreter support, dependency resolution, shared-library loading, symbol binding, TLS modules, `mmap`, `futex` and POSIX threads are absent.
- User copyin/copyout validates user mappings and permissions, but broader syscall coverage and adversarial tests remain outstanding. The loader is for trusted static ELF64 or self-contained PIE images only; it is not safe for arbitrary untrusted binaries.
- The physical page pool and page-table pool are fixed-size. Exhaustion causes process creation to fail.
- Host simulation does not prove the real interrupt/iret context-switch path. The updated kernel has not yet been built with the Fabric compiler or exercised in QEMU.

The ring-3 path must be QEMU-tested before being treated as production-ready. Build success alone does not validate privilege transitions or isolation.
