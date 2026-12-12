#!/usr/bin/env bash
set -euo pipefail
export LD_LIBRARY_PATH="$HOME/j2-xnu-tools/lib:${LD_LIBRARY_PATH:-}"
mkdir -p "$REPO_ROOT/src/m2/build"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT/src/m2"

MCFLAGS="-target armv7-apple-darwin11 -marm -mcpu=cortex-a7 -msoft-float -mno-unaligned-access -fno-stack-protector -fPIC -ffreestanding -fno-builtin -Os -Wall -Wextra -Werror"
clang $MCFLAGS -c stub/m2_stub_start.S -o build/m2_stub_start.o
clang $MCFLAGS -c stub/m2_stub_main.c -o build/m2_stub_main.o
clang $MCFLAGS -c ../m1/m1_console.c -o build/stub_console.o
clang $MCFLAGS -c ../m1/m1_fmt.c -o build/stub_fmt.o

~/j2-xnu-tools/bin/arm-apple-darwin11-ld -arch armv7 -static -e __start -pagezero_size 0x0 -segaddr __TEXT 0x80001000 \
  build/m2_stub_start.o build/m2_stub_main.o build/stub_console.o build/stub_fmt.o \
  -o build/m2-stub.macho

~/j2-xnu-tools/bin/arm-apple-darwin11-otool -l build/m2-stub.macho
echo "=== CHECK NON-ZERO ABS __TEXT 0x8000 REFS ==="
~/j2-xnu-tools/bin/arm-apple-darwin11-otool -tVj build/m2-stub.macho | grep -iE "8000[0-9a-f]{4}|#0x8000|movt" | head -n 40 || true
~/j2-xnu-tools/bin/arm-apple-darwin11-otool -d build/m2-stub.macho
