# FOS native platform contract

FOS is an independent operating system. Its kernel, userland, package database,
services, drivers, and application runtime must execute on FOS and must not depend
on a host Linux installation.

## Non-negotiable boundaries

- **No host root filesystem.** FOS boots its own kernel and mounts its own filesystems.
  It does not use a host `/usr`, `/lib`, `/etc`, chroot, container, or Linux VM as its
  runtime environment.
- **No host libraries at runtime.** A FOS executable resolves libraries from FOS-owned
  filesystem paths. Development tools may run on another OS to cross-compile FOS
  packages; those tools are not part of the target runtime.
- **Native kernel ownership.** Scheduling, virtual memory, process isolation, file
  descriptors, networking, input, display, audio, permissions, and device drivers are
  implemented by the FOS kernel and FOS services.
- **Native package ownership.** FOS packages install into a FOS root filesystem and are
  recorded in a FOS package database. Package installation must validate signatures,
  dependencies, file ownership, conflicts, and transaction recovery.
- **Compatibility is an ABI, not an imported OS.** If FOS later supports Linux ELF
  applications, the Linux syscall and userspace ABI is implemented by FOS itself.
  No Linux kernel, distribution rootfs, chroot, or container is involved.
- **No compatibility theater.** A command, library, package, or application is not
  advertised as supported until it passes an executable test on FOS.

## Runtime filesystem contract

The intended root filesystem is FOS-owned and follows familiar Unix conventions:

- `/boot`: bootloader inputs and kernel artifacts.
- `/etc`: machine configuration.
- `/usr/bin`, `/usr/lib`, `/usr/share`: installed applications, libraries, and data.
- `/var/lib/pkg`: package database and transaction state.
- `/var/cache/pkg`: downloaded package archives.
- `/var/log`: system and service logs.
- `/home`: user-owned files.
- `/tmp` and `/run`: volatile temporary and runtime state.
- `/dev`, `/proc`, `/sys`: kernel-provided device and system interfaces.

This is the target layout, not a claim that every filesystem or pseudo-filesystem is
implemented today. The current RAM VFS and snapshot-backed persistent storage are
still prototypes.

## Native package format: FPKG/1

The first host-side package tooling is `tools/pkgtool.py`. It builds deterministic
`.fpk` ZIP containers containing `+FOS/manifest.json` and a `root/` payload tree.
The manifest records package name, version, architecture, dependencies, and each
installed file's absolute target path, byte length, SHA-256 digest, and mode.

Package payload paths are restricted to `/usr`, `/opt`, and `/etc`; traversal paths,
symlinks, special files, duplicate archive members, unlisted payloads, and digest
mismatches are rejected. `tools/security/repo_sign.py` signs the exact package and
repository-index bytes with Ed25519.

Build and verify a package:

```sh
python3 tools/pkgtool.py build \
  --name demo --version 1.0 --arch x86_64 \
  --stage path/to/stage --output repo/demo-1.0-x86_64.fpk
python3 tools/pkgtool.py verify repo/demo-1.0-x86_64.fpk
python3 tools/pkgtool.py index repo --output repo/catalog.json
python3 tools/security/repo_sign.py sign-package \
  --key repo-private.pem --input repo/demo-1.0-x86_64.fpk \
  --signature repo/demo-1.0-x86_64.fpk.sig
python3 tools/security/repo_sign.py sign-catalog \
  --key repo-private.pem --input repo/catalog.json \
  --signature repo/catalog.json.sig
```

**Important implementation boundary:** FPKG/1 is currently a package build and
repository-publishing format. The running FOS package manager still consumes its older
text catalog and script/data entries; it does not yet install `.fpk` archives, verify
repository signatures on-target, maintain a file-ownership database, or perform atomic
upgrade/rollback transactions. Those target-side capabilities are required before this
format can be called FOS's production package manager.

## Execution and compatibility policy

FOS-native executables are the primary application format. The next runtime milestones
are a real multi-process scheduler, a VFS-backed descriptor/syscall layer, virtual-memory
mapping APIs, threads/TLS/futexes, and a dynamic linker. Only after these are working
should FOS add libc and a Linux-compatible ABI. GTK and Firefox are acceptance targets,
not package-catalog claims.

A Firefox release gate requires a real QEMU or hardware run in which FOS boots alone,
installs the application and its FOS-owned dependencies from a signed FOS repository,
launches Firefox as an isolated user process, loads its shared libraries, displays a
window, accepts keyboard/mouse input, resolves DNS, establishes TLS, and renders a live
HTTPS page. No host Linux userspace may participate in that test.
