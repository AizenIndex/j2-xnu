#!/usr/bin/env bash
set -euo pipefail
BDIR="${J2_SRC_DEPS:-$HOME/j2-xnu-src}/llvm-builtins"
SDK_LIB="${J2_TOOLS:-$HOME/j2-xnu-tools}/fake-sdk/usr/local/lib/kernel"
mkdir -p "$BDIR" /tmp/build_cckext "$SDK_LIB"

BASE="https://raw.githubusercontent.com/llvm/llvm-project/llvmorg-18.1.3/compiler-rt/lib/builtins"
FILES=(
  int_lib.h int_types.h int_endianness.h int_util.h int_math.h int_to_fp.h int_to_fp_impl.inc
  int_div_impl.inc fp_lib.h fp_fixint_impl.inc fp_fixuint_impl.inc
  divdi3.c moddi3.c udivdi3.c umoddi3.c udivmoddi4.c
  fixunsdfdi.c floatdidf.c floatundidf.c
)
for f in "${FILES[@]}"; do
  if [ ! -s "$BDIR/$f" ]; then
    echo "Fetching $f..."
    curl -4 -fsSL --max-time 10 "$BASE/$f" -o "$BDIR/$f"
  fi
done

cat > /tmp/build_cckext/kext_compat.c << 'EOF'
#include <stdint.h>
int __cxa_atexit(void (*func)(void *), void *arg, void *dso_handle) {
    (void)func; (void)arg; (void)dso_handle;
    return 0;
}
uint64_t __llvm_profile_get_size_for_buffer_internal(
    const char *a, const char *b, const char *c, const char *d, const char *e, const char *f) {
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f;
    return 0;
}
int __llvm_profile_write_buffer_internal(
    char *buf, const char *a, const char *b, const char *c, const char *d, const char *e, const char *f) {
    (void)buf; (void)a; (void)b; (void)c; (void)d; (void)e; (void)f;
    return -1;
}
EOF

SRCS=(divdi3.c moddi3.c udivdi3.c umoddi3.c udivmoddi4.c fixunsdfdi.c floatdidf.c floatundidf.c)
OBJS=()
CFLAGS=(-target armv7s-apple-ios10.3 -mcpu=cortex-a7 -marm -mfpu=neon-vfpv4 -mfloat-abi=softfp -mno-implicit-float -mkernel -Os -fno-builtin -Wno-error -ffile-prefix-map="$BDIR=llvm-builtins" -I"$BDIR" -isystem /usr/lib/llvm-18/lib/clang/18/include)
for s in "${SRCS[@]}"; do
  clang "${CFLAGS[@]}" -c "$BDIR/$s" -o "/tmp/build_cckext/${s%.c}.o"
  OBJS+=("/tmp/build_cckext/${s%.c}.o")
done
clang "${CFLAGS[@]}" -c /tmp/build_cckext/kext_compat.c -o /tmp/build_cckext/kext_compat.o
OBJS+=(/tmp/build_cckext/kext_compat.o)

export LD_LIBRARY_PATH="${J2_TOOLS:-$HOME/j2-xnu-tools}/lib:${LD_LIBRARY_PATH:-}"
rm -f "$SDK_LIB/libcc_kext.a"
llvm-ar rcs "$SDK_LIB/libcc_kext.a" "${OBJS[@]}"
ls -lh "$SDK_LIB/libcc_kext.a"
