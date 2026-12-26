#!/usr/bin/env python3
"""Host tests for deterministic native FOS package archives and repo indexes."""
import json
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / "tools" / "pkgtool.py"

with tempfile.TemporaryDirectory() as td:
    base = Path(td)
    stage = base / "stage"
    (stage / "usr/bin").mkdir(parents=True)
    (stage / "usr/share/demo").mkdir(parents=True)
    binary = stage / "usr/bin/demo"
    binary.write_bytes(b"\x7fELF-demo-fixture")
    binary.chmod(0o755)
    (stage / "usr/share/demo/readme.txt").write_text("FOS native package fixture\n")
    packages = base / "repo"
    packages.mkdir()
    package = packages / "demo-1.0-x86_64.fpk"
    cmd = [sys.executable, str(TOOL), "build", "--name", "demo", "--version", "1.0", "--stage", str(stage), "--output", str(package)]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)
    first = package.read_bytes()
    subprocess.run([sys.executable, str(TOOL), "verify", str(package)], check=True, stdout=subprocess.DEVNULL)
    package.unlink()
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)
    assert package.read_bytes() == first, "package build must be deterministic"
    index = base / "catalog.json"
    subprocess.run([sys.executable, str(TOOL), "index", str(packages), "--output", str(index)], check=True, stdout=subprocess.DEVNULL)
    catalog = json.loads(index.read_text())
    assert catalog["format"] == "FOS-REPO/1" and catalog["packages"][0]["name"] == "demo"
    # Corrupt a payload while retaining the manifest: verification must fail.
    corrupt = base / "corrupt.fpk"
    with zipfile.ZipFile(package) as src, zipfile.ZipFile(corrupt, "w") as dst:
        for info in src.infolist():
            data = src.read(info.filename)
            if info.filename == "root/usr/bin/demo":
                data += b"tampered"
            dst.writestr(info, data)
    result = subprocess.run([sys.executable, str(TOOL), "verify", str(corrupt)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert result.returncode != 0, "tampered package payload was accepted"
    # Unsafe paths must be rejected even if an archive is otherwise well formed.
    badstage = base / "badstage"
    (badstage / "usr/bin").mkdir(parents=True)
    (badstage / "usr/bin/../escape").write_text("no") if False else None
    outside = base / "escape"
    outside.write_text("no")
    badlink = badstage / "usr/bin/escape"
    badlink.parent.mkdir(parents=True, exist_ok=True)
    badlink.symlink_to(outside)
    result = subprocess.run([sys.executable, str(TOOL), "build", "--name", "bad", "--version", "1", "--stage", str(badstage), "--output", str(base / "bad.fpk")], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert result.returncode != 0, "symlink package member was accepted"
print("FOS native package tests: PASS (deterministic build, manifest, repo index, tamper and symlink rejection)")
