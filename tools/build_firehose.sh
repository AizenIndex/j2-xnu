#!/usr/bin/env bash
set -euo pipefail
SDK="$HOME/j2-xnu-tools/fake-sdk"
INC="$SDK/usr/local/include/kernel/os"
LIB="$SDK/usr/local/lib/kernel"
mkdir -p "$INC" "$LIB" /tmp/build_firehose/inc/internal /tmp/build_firehose/inc/arm

LD="${J2_SRC_DEPS:-$HOME/j2-xnu-src}/libdispatch-913.60.2"
ln -sf "$LD/src/shims/atomic.h" /tmp/build_firehose/inc/internal/atomic.h
cat > /tmp/build_firehose/inc/arm/atomic.h <<EOF
#pragma once
#include "${XNU_WSL_ROOT:-$HOME/xnu-build}/obj/EXPORT_HDRS/osfmk/arm/atomic.h"
#undef os_atomic_rmw_loop
#undef os_atomic_rmw_loop_give_up
#undef __DISPATCH_SHIMS_ATOMIC__
#include "${J2_SRC_DEPS:-$HOME/j2-xnu-src}/libdispatch-913.60.2/src/shims/atomic.h"
EOF

python3 - "$LD/os/firehose_buffer_private.h" "$INC/firehose_buffer_private.h" <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
txt = open(src).read()
txt = txt.replace("#if OS_FIREHOSE_SPI", "#ifndef OS_FIREHOSE_SPI\n#define OS_FIREHOSE_SPI 1\n#endif\n#if OS_FIREHOSE_SPI", 1)
open(dst, "w").write(txt)
PY

E="${XNU_WSL_ROOT:-$HOME/xnu-build}/obj/EXPORT_HDRS"
XNU="${XNU_WSL_ROOT:-$HOME/xnu-build}/src"

clang -target armv7s-apple-ios10.3 -mcpu=cortex-a7 -marm \
  -DKERNEL=1 -DKERNEL_PRIVATE=1 -DXNU_KERNEL_PRIVATE=1 -DPRIVATE=1 \
  -D__DARWIN_64_BIT_INO_T=1 -DDISPATCH_USE_DTRACE=0 -DARM_BOARD_CONFIG_EXYNOS3475=1 \
  -DOS_ATOMIC_CONFIG_MEMORY_ORDER_DEPENDENCY=1 \
  -DOS_ATOMIC_CONFIG_STARVATION_FREE_ONLY=0 \
  -D__DARWIN_KERNEL=1 \
  -DOS_FIREHOSE_SPI=1 -DOS_VOUCHER_ACTIVITY_SPI_TYPES=1 \
  -Wall -Wno-error -Wno-macro-redefined -O2 -fno-builtin -nostdinc \
  -ffile-prefix-map="$LD=libdispatch" -ffile-prefix-map="$E=export_hdrs" \
  -I/tmp/build_firehose/inc -I"$LD" -I"$LD/src" -I"$LD/src/firehose" \
  -I"$E/bsd" -I"$E/osfmk" -I"$E/libkern" \
  -I"$E/pexpert" -I"$E/iokit" -I"$E/security" -I"$E/san" -I"$E" \
  -I"$XNU/libkern/firehose" -I"$E/libkern/os" \
  -I"$XNU/EXTERNAL_HEADERS" -I"$SDK/usr/local/include/kernel" \
  -c "$LD/src/firehose/firehose_buffer.c" \
  -o /tmp/build_firehose/firehose_buffer.o

llvm-ar rcs "$LIB/libfirehose_kernel.a" /tmp/build_firehose/firehose_buffer.o
ls -lh "$LIB/libfirehose_kernel.a"
${J2_TOOLS:-$HOME/j2-xnu-tools}/bin/arm-apple-darwin11-nm -g "$LIB/libfirehose_kernel.a"
