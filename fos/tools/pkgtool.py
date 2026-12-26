#!/usr/bin/env python3
"""Build, verify, and index native FOS packages (.fpk).

The package builder runs on a development machine; package contents are for FOS,
not for the host. Archives are deterministic ZIP containers with a canonical JSON
manifest and a root/ tree. Repository signatures are handled by repo_sign.py.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
import re
import stat
import sys
import zipfile
from pathlib import Path, PurePosixPath

FORMAT = "FOSPKG/1"
REPO_FORMAT = "FOS-REPO/1"
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9+_.-]{0,63}$")
VERSION_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9+_.:~%-]{0,127}$")
ALLOWED_ROOTS = {"usr", "opt", "etc"}
EPOCH = (1980, 1, 1, 0, 0, 0)


def fail(message: str) -> "NoReturn":
    raise ValueError(message)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def validate_relpath(value: str) -> str:
    if not isinstance(value, str) or not value or "\\" in value or "\x00" in value:
        fail(f"invalid package path: {value!r}")
    p = PurePosixPath(value)
    if p.is_absolute() or any(part in ("", ".", "..") for part in p.parts):
        fail(f"unsafe package path: {value!r}")
    if not p.parts or p.parts[0] not in ALLOWED_ROOTS:
        fail(f"package path must be below /usr, /opt, or /etc: {value!r}")
    return p.as_posix()


def canonical_json(value: object) -> bytes:
    return (json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True) + "\n").encode("ascii")


def zip_write(zf: zipfile.ZipFile, name: str, data: bytes, mode: int = 0o644) -> None:
    info = zipfile.ZipInfo(name, EPOCH)
    info.create_system = 3
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = (stat.S_IFREG | mode) << 16
    info.flag_bits |= 0x800
    zf.writestr(info, data)


def build(args: argparse.Namespace) -> None:
    if not NAME_RE.fullmatch(args.name):
        fail("invalid package name")
    if not VERSION_RE.fullmatch(args.version):
        fail("invalid package version")
    if not args.arch or not re.fullmatch(r"[a-z0-9_-]{2,32}", args.arch):
        fail("invalid architecture")
    stage = args.stage.resolve(strict=True)
    if not stage.is_dir():
        fail("stage path is not a directory")
    records: list[dict[str, object]] = []
    payload: list[tuple[str, bytes, int]] = []
    seen: set[str] = set()
    for path in sorted(stage.rglob("*")):
        st = path.lstat()
        if stat.S_ISDIR(st.st_mode):
            continue
        rel = path.relative_to(stage).as_posix()
        rel = validate_relpath(rel)
        if rel in seen:
            fail(f"duplicate package path: {rel}")
        seen.add(rel)
        if not stat.S_ISREG(st.st_mode):
            fail(f"only regular files are accepted: {rel}")
        data = path.read_bytes()
        mode = stat.S_IMODE(st.st_mode) & 0o755
        if mode & 0o111:
            mode = (mode & 0o755) | 0o111
        else:
            mode = 0o644
        records.append({"path": "/" + rel, "size": len(data), "sha256": sha256(data), "mode": mode})
        payload.append(("root/" + rel, data, mode))
    if not records:
        fail("refusing to build an empty package")
    depends = sorted(set(args.depends or []))
    for dep in depends:
        if not NAME_RE.fullmatch(dep) or dep == args.name:
            fail(f"invalid dependency: {dep}")
    manifest = {
        "format": FORMAT,
        "name": args.name,
        "version": args.version,
        "architecture": args.arch,
        "description": args.description,
        "depends": depends,
        "files": records,
    }
    out = args.output
    out.parent.mkdir(parents=True, exist_ok=True)
    if out.exists() and not args.force:
        fail(f"output already exists: {out} (use --force to replace)")
    temp = out.with_suffix(out.suffix + ".tmp")
    try:
        with zipfile.ZipFile(temp, "w", allowZip64=True) as zf:
            zip_write(zf, "+FOS/manifest.json", canonical_json(manifest))
            for name, data, mode in payload:
                zip_write(zf, name, data, mode)
        verify_archive(temp)
        os.replace(temp, out)
    finally:
        if temp.exists():
            temp.unlink()
    print(f"built {out} ({len(records)} files, {out.stat().st_size} bytes)")


def verify_archive(path: Path) -> dict[str, object]:
    try:
        with zipfile.ZipFile(path, "r") as zf:
            names = zf.namelist()
            if len(names) != len(set(names)):
                fail("archive contains duplicate members")
            if names.count("+FOS/manifest.json") != 1:
                fail("archive must contain exactly one +FOS/manifest.json")
            manifest_raw = zf.read("+FOS/manifest.json")
            manifest = json.loads(manifest_raw.decode("utf-8"))
            if manifest.get("format") != FORMAT:
                fail("unsupported package format")
            if not NAME_RE.fullmatch(manifest.get("name", "")) or not VERSION_RE.fullmatch(manifest.get("version", "")):
                fail("invalid package identity")
            files = manifest.get("files")
            if not isinstance(files, list) or not files:
                fail("manifest has no file list")
            expected = {"+FOS/manifest.json"}
            for record in files:
                if not isinstance(record, dict):
                    fail("invalid file record")
                rel = validate_relpath(record.get("path", "").lstrip("/"))
                member = "root/" + rel
                if member in expected:
                    fail(f"duplicate manifest path: {rel}")
                expected.add(member)
                info = zf.getinfo(member)
                mode = (info.external_attr >> 16) & 0xFFFF
                if stat.S_ISLNK(mode) or not stat.S_ISREG(mode):
                    fail(f"non-regular archive member: {member}")
                data = zf.read(member)
                if len(data) != record.get("size") or sha256(data) != record.get("sha256"):
                    fail(f"payload digest/size mismatch: {rel}")
                if record.get("mode") not in (0o644, 0o755):
                    fail(f"unsupported file mode: {rel}")
            if set(names) != expected:
                fail("archive has unlisted or missing members")
            return manifest
    except (zipfile.BadZipFile, KeyError, UnicodeError, json.JSONDecodeError) as exc:
        fail(f"invalid package archive: {exc}")


def verify(args: argparse.Namespace) -> None:
    manifest = verify_archive(args.package)
    print(f"VERIFIED {manifest['name']} {manifest['version']} ({manifest['architecture']})")


def index(args: argparse.Namespace) -> None:
    packages = []
    seen: set[tuple[str, str, str]] = set()
    for path in sorted(args.directory.glob("*.fpk")):
        manifest = verify_archive(path)
        identity = (str(manifest["name"]), str(manifest["version"]), str(manifest["architecture"]))
        if identity in seen:
            fail(f"duplicate package identity: {identity}")
        seen.add(identity)
        raw = path.read_bytes()
        packages.append({
            "name": manifest["name"], "version": manifest["version"],
            "architecture": manifest["architecture"], "description": manifest.get("description", ""),
            "depends": manifest.get("depends", []), "file": path.name,
            "size": len(raw), "sha256": sha256(raw),
        })
    if not packages:
        fail("repository contains no .fpk packages")
    doc = {"format": REPO_FORMAT, "packages": packages}
    args.output.write_bytes(canonical_json(doc))
    print(f"indexed {len(packages)} packages -> {args.output}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("build", help="build a native FOS .fpk package")
    p.add_argument("--name", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--arch", default="x86_64")
    p.add_argument("--description", default="")
    p.add_argument("--depends", action="append", default=[])
    p.add_argument("--stage", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    p.add_argument("--force", action="store_true")
    p.set_defaults(func=build)
    p = sub.add_parser("verify", help="verify archive structure and every payload digest")
    p.add_argument("package", type=Path)
    p.set_defaults(func=verify)
    p = sub.add_parser("index", help="create a deterministic repository index from .fpk files")
    p.add_argument("directory", type=Path)
    p.add_argument("--output", type=Path, required=True)
    p.set_defaults(func=index)
    args = parser.parse_args()
    try:
        args.func(args)
        return 0
    except (OSError, ValueError, TypeError) as exc:
        print(f"pkgtool: {exc}", file=sys.stderr)
        return 1

if __name__ == "__main__":
    raise SystemExit(main())
