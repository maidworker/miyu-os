#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/build/tests/user"
mkdir -p "$OUT"
AS=${ELF_AS:-as}
LD=${ELF_LD:-ld}
CC=${HOST_CC:-cc}
"$AS" --64 "$ROOT/tests/user/exit.S" -o "$OUT/exit.o"
"$LD" -m elf_x86_64 -nostdlib -static -T "$ROOT/tests/user/link.ld" "$OUT/exit.o" -o "$OUT/exit.elf"
python3 "$ROOT/tests/user/make_pie_test.py" "$OUT/pie.elf"
"$CC" -std=c11 -Wall -Wextra -Werror -DFOS_HOST -I"$ROOT/include" \
    "$ROOT/tests/user/loader_host_test.c" "$ROOT/arch/x86_64/process.c" -o "$OUT/loader-host-test"
"$OUT/loader-host-test" "$OUT/exit.elf"
"$OUT/loader-host-test" "$OUT/pie.elf" pie
echo "ELF loader host tests: PASS (static ET_EXEC and self-contained PIE + RELATIVE relocation)"
