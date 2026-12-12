#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
SCRATCH="$REPO_ROOT/tools"
cd "$M2"

arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -ffreestanding -fno-builtin -Os -Wall -Wextra -Werror \
  -I. -I../m1 -T "$SCRATCH/m2_qemu.ld" -nostdlib \
  "$SCRATCH/m3a_qemu.S" "$SCRATCH/m3b_qemu.c" m2_start.S m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c \
  -o build/m3b-qemu.elf -lgcc

set +e
timeout 2 qemu-system-arm -M virt -cpu cortex-a7 -m 256 -nographic -monitor none -serial stdio -d in_asm,int -D build/m3b_asm2.log -kernel build/m3b-qemu.elf
rc=$?
echo "qemu_rc=$rc"
echo "--- first 3 exceptions ---"
grep -n -B 12 -A 6 'Taking exception' build/m3b_asm2.log | head -n 65 || true
