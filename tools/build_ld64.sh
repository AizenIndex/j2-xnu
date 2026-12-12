#!/usr/bin/env bash
set -euo pipefail

ROOT="$(pwd)"
TOOLS="$ROOT/src/tools"
PREFIX="/tmp/cctools_prefix"
BUILD="/tmp/cctools_build"
JOBS="$(nproc || echo 4)"

mkdir -p "$PREFIX" "$BUILD/dispatch" "$BUILD/cctools"

echo "=== 1. BUILD apple-libdispatch (into $PREFIX) ==="
cd "$BUILD/dispatch"
cmake "$TOOLS/apple-libdispatch" \
  -DCMAKE_C_COMPILER=clang \
  -DCMAKE_CXX_COMPILER=clang++ \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DENABLE_DTRACE=OFF
make -j"$JOBS" install

echo "=== 2. CONFIGURE & BUILD cctools-port (into $PREFIX) ==="
rm -rf /tmp/cctools_src
cp -a "$TOOLS/cctools-port/cctools" /tmp/cctools_src
cd "$BUILD/cctools"
CC=clang CXX=clang++ /tmp/cctools_src/configure \
  --target=arm-apple-darwin11 \
  --prefix="$PREFIX" \
  --with-libdispatch="$PREFIX" \
  --with-libblocksruntime="$PREFIX" \
  --disable-tapi-support \
  --disable-xar-support
make -j"$JOBS" install

echo "=== 3. SPIKE TEST: LINK FREESTANDING armv7 MACH-O EXECUTABLE WITH ld64 ==="
mkdir -p /tmp/xnu_spike
cat << 'EOF' > /tmp/xnu_spike/stub.c
__attribute__((noreturn))
void _start(void *boot_args) {
    (void)boot_args;
    volatile unsigned int *fb = (volatile unsigned int *)0x57e05000u;
    *fb = 0xFF00FF00u;
    for (;;) {
        __asm__ volatile("wfe");
    }
}
EOF

clang --target=armv7-apple-ios10.0 -ffreestanding -nostdlib -O2 -c /tmp/xnu_spike/stub.c -o /tmp/xnu_spike/stub.o
file /tmp/xnu_spike/stub.o

"$PREFIX/bin/arm-apple-darwin11-ld" \
  -arch armv7 \
  -static \
  -e __start \
  -segaddr __TEXT 0x80000000 \
  -o /tmp/xnu_spike/stub.macho \
  /tmp/xnu_spike/stub.o

file /tmp/xnu_spike/stub.macho
"$PREFIX/bin/arm-apple-darwin11-otool" -hv -l /tmp/xnu_spike/stub.macho
llvm-objdump -d /tmp/xnu_spike/stub.macho
ls -la "$PREFIX/bin"
