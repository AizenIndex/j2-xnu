#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/src/m1"
SCRATCH="$REPO_ROOT/tools"
mkdir -p "$SRC/build"

echo "=== 1. HOST UNIT TESTS ==="
gcc -Wall -Wextra -Werror -O2 -I"$SRC" \
  "$SRC/m1_fmt.c" "$SRC/m1_console.c" "$SRC/m1_fdt.c" "$SRC/m1_mmu.c" "$SRC/test_m1_host.c" \
  -o "$SRC/build/test_m1_host"
"$SRC/build/test_m1_host"

echo "=== 2. QEMU CORTEX-A7 CONSOLE + VBAR PANIC TEST ==="
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -ffreestanding -fno-builtin -Os -Wall -Wextra -Werror \
  -I"$SRC" -T "$SCRATCH/m1_qemu.ld" -nostdlib \
  "$SCRATCH/m1_qemu_start.S" "$SCRATCH/m1_qemu.c" "$SRC/m1_fmt.c" "$SRC/m1_console.c" \
  -o "$SRC/build/m1-qemu.elf" -lgcc
qemu-system-arm -M virt -cpu cortex-a7 -nographic -monitor none -serial stdio -semihosting -kernel "$SRC/build/m1-qemu.elf"

echo "=== 3. BUILD M1 PHONE BINARIES ==="
CFLAGS="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -I$SRC"

build_variant() {
  local name="$1"
  local ftest="$2"
  arm-none-eabi-gcc $CFLAGS -DFAULT_TEST=$ftest -nostdlib -T "$SRC/m1_linker.ld" \
    "$SRC/m1_start.S" "$SRC/m1_fmt.c" "$SRC/m1_console.c" "$SRC/m1_fdt.c" "$SRC/m1_mmu.c" "$SRC/m1_main.c" \
    -o "$SRC/build/$name.elf" -lgcc
  arm-none-eabi-objcopy -O binary "$SRC/build/$name.elf" "$SRC/build/$name.bin"
  arm-none-eabi-objdump -d "$SRC/build/$name.elf" > "$SRC/build/$name.disasm"
  arm-none-eabi-readelf -S -r "$SRC/build/$name.elf" > "$SRC/build/$name.readelf"
  ls -la "$SRC/build/$name.bin"
}

build_variant "m1" 0
build_variant "m1-fault-undef" 1
build_variant "m1-fault-dabt" 2
build_variant "m1-fault-pabt" 3

echo "M1 BUILD + TESTS COMPLETE"
