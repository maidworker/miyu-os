from pathlib import Path

root = Path(__file__).resolve().parents[2]
pkg = (root.parent / 'Fabric/packages/fos/src/pkg.f').read_text()
entries = pkg.split('def pkg::entries', 1)[1].split('\ndef ', 1)[0]
update = pkg.split('def pkg::update', 1)[1].split('\ndef ', 1)[0]
tap = pkg.split('def pkg::tap(', 1)[1].split('\ndef ', 1)[0]
assert 'for $which in 1 to 2' in entries, 'remote catalog must not enter package search'
assert 'net::fetch' not in update and 'return 1' in update, 'catalog update must fail closed'
assert 'return 1' in tap and 'net::fetch' not in tap, 'remote tap must fail closed'
print('Remote package trust policy test: PASS (no unsigned remote catalog path)')
