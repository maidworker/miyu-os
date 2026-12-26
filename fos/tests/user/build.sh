#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/build/tests/user"
mkdir -p "$OUT"
AS=${ELF_AS:-as}
LD=${ELF_LD:-ld}
"$AS" --64 "$ROOT/tests/user/exit.S" -o "$OUT/exit.o"
"$LD" -m elf_x86_64 -nostdlib -static -T "$ROOT/tests/user/link.ld" "$OUT/exit.o" -o "$OUT/exit.elf"
readelf -h "$OUT/exit.elf" | grep -q 'EXEC (Executable file)'
readelf -l "$OUT/exit.elf" | grep -q 'LOAD'
echo "Built ring-3 smoke ELF: $OUT/exit.elf (expected exit status 42)"
