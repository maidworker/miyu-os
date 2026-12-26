#!/usr/bin/env python3
import subprocess, sys, tempfile
from pathlib import Path

TOOL = Path(__file__).with_name('repo_sign.py')
with tempfile.TemporaryDirectory() as td:
    d = Path(td)
    priv, pub = d/'repo.key', d/'repo.pub'
    catalog, sig = d/'catalog.repo', d/'catalog.repo.sig'
    package, package_sig = d/'demo.pkg', d/'demo.pkg.sig'
    catalog.write_bytes(b'FOS-REPO/1\n@package demo\nversion: 1.0\n')
    subprocess.run([sys.executable, str(TOOL), 'keygen', '--private', str(priv), '--public', str(pub)], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([sys.executable, str(TOOL), 'sign-catalog', '--key', str(priv), '--input', str(catalog), '--signature', str(sig)], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([sys.executable, str(TOOL), 'verify-catalog', '--key', str(pub), '--input', str(catalog), '--signature', str(sig)], check=True, stdout=subprocess.DEVNULL)
    package.write_bytes(b'FOSPKG\x00demo payload')
    subprocess.run([sys.executable, str(TOOL), 'sign-package', '--key', str(priv), '--input', str(package), '--signature', str(package_sig)], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([sys.executable, str(TOOL), 'verify-package', '--key', str(pub), '--input', str(package), '--signature', str(package_sig)], check=True, stdout=subprocess.DEVNULL)
    catalog.write_bytes(catalog.read_bytes() + b'# tampered\n')
    result = subprocess.run([sys.executable, str(TOOL), 'verify-catalog', '--key', str(pub), '--input', str(catalog), '--signature', str(sig)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert result.returncode != 0, 'tampered catalog was accepted'
print('Ed25519 signing test: PASS (catalog and package accepted; tampered catalog rejected)')
