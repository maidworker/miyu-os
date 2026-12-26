#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${FABRIC_EXE:?set FABRIC_EXE to the Fabric compiler}"
: "${FABRIC_ROOT:=$(cd .. && pwd)/Fabric}"
CC=${CC:-gcc}
OUT=${OUT:-build/host}
mkdir -p "$OUT"
"$FABRIC_EXE" build --freestanding "$FABRIC_ROOT/packages/fos/src/runtime.f" --no-entry --emit obj -o "$OUT/runtime.o"
"$CC" -no-pie -O2 -w -DFOS_HOST -Iinclude -Ithird_party tests/host/host.c gfx/heap.c gfx/font.c boot/fallback_font.c "$OUT/runtime.o" "$OUT/runtime.rt.o" -lm -o "$OUT/desktop"
echo "host harness: $OUT/desktop assets/runtime <output-dir> [width height]"
