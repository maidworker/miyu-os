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
- `run /path/to/program` enters ring 3. The syscall subset includes `read` (not implemented; `-ENOSYS`), `write` to debugcon for fd 1/2, `exit`, `getpid`, `gettid`, root identity queries, monotonic `clock_gettime`, `exit_group`, and a single-task `sched_yield` no-op. Other calls return `-ENOSYS`.
- User exceptions are converted into process termination instead of panicking the kernel.
- `tests/user/exit.S` is a minimal test program intended to exit with status 42; `tests/user/test-loader-host.sh` validates the ELF parser and expected mapping permissions with host stubs.

Not implemented yet; therefore this is **not a complete process subsystem**:

- There is no preemptive or multi-process scheduler. `sched_yield` is a no-op; a user program that never exits can monopolize the machine.
- There is no VFS-backed file descriptor layer, terminal `read`, signal delivery, process wait/reap, page reclamation, dynamic interpreter, dependency resolution, shared-library loading, symbol binding, or TLS module support. User copyin/copyout now validates user mappings and permissions, but broader syscall coverage and adversarial tests remain outstanding.
- The process loader is for trusted static ELF64 or self-contained PIE images only. It is not safe for general untrusted binaries.
- User page allocation is bounded and monotonic; failed loads and exited processes do not return frames to the pool.
- The page-table pool is fixed-size. Exhaustion causes process creation to fail.

The ring-3 path must be QEMU-tested before being treated as production-ready. Build success alone does not validate privilege transitions or isolation.
