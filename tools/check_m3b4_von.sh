#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
SCRATCH="$REPO_ROOT/tools"
cd "$M2"

echo "=== 1. Check virt=off log + fb text pixels ==="
python3 - << 'PY'
import pathlib, struct
lines = pathlib.Path("/tmp/q_m3b4_norm.log").read_text(errors="replace").splitlines()
excs = [l for l in lines if "Taking exception" in l or "DFAR" in l]
print("virt=off exc/dfar first 12 lines:")
for l in excs[:12]:
    print(" ", l)
fb = pathlib.Path("build/m3b4_fb.bin").read_bytes()
fg = sum(1 for y in range(560, 960) for p in struct.unpack_from("<540I", fb, y*2160) if p != 0)
print(f"virt=off console y=560..959 fg_px={fg}")
PY

echo "=== 2. Run m3b4 with virt=on + HYP->NS SVC trampoline ==="
cat > /tmp/hyp_drop4.S << 'EOF'
    .syntax unified
    .arch armv7-a
    .arch_extension virt
    .arm
    .section .text.qhyp, "ax", %progbits
    .globl _hyp_entry
_hyp_entry:
    mrs     r0, cpsr
    and     r1, r0, #0x1f
    cmp     r1, #0x1a
    bne     _qemu_reloc_start
    bic     r0, r0, #0x1f
    orr     r0, r0, #0x13
    orr     r0, r0, #0x1c0
    msr     spsr_cxsf, r0
    ldr     r0, =_qemu_reloc_start
    msr     elr_hyp, r0
    eret
EOF
sed 's/ENTRY(_qemu_reloc_start)/ENTRY(_hyp_entry)/' "$SCRATCH/m3a_reloc_qemu.ld" > /tmp/m3b4_hyp.ld
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b4-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b4.macho\"" \
  -T /tmp/m3b4_hyp.ld /tmp/hyp_drop4.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b4-hyp-qemu.elf

rm -f build/m3b4_fb_von.bin /tmp/q_m3b4_von.log
(
  sleep 2.2
  echo 'pmemsave 0x57E05000 0x200000 "build/m3b4_fb_von.bin"'
  echo "quit"
) | timeout 12 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b4-hyp-qemu.elf -d int -D /tmp/q_m3b4_von.log >/dev/null 2>&1 || true

python3 - << 'PY'
import pathlib, struct
lines = pathlib.Path("/tmp/q_m3b4_von.log").read_text(errors="replace").splitlines()
excs = [l for l in lines if "Taking exception" in l or "DFAR" in l]
print(f"virt=on exc lines ({len(excs)}):")
for l in excs:
    print(" ", l)
fb = pathlib.Path("build/m3b4_fb_von.bin").read_bytes()
for bn, y0, y1, col in [
    ("Violet",100,160,0xFF8000FF), ("Coral",200,260,0xFFFF4500),
    ("Mint",390,410,0xFF00FF88), ("Orchid",435,450,0xFFCC66FF),
    ("Crimson",460,465,0xFFFF0033), ("Chartreuse",465,470,0xFFAAFF00),
    ("SkyBlue",470,475,0xFF0099FF)
]:
    h = sum(1 for y in range(y0, y1) for p in struct.unpack_from("<540I", fb, y*2160) if p == col)
    print(f"  {bn:12s}: {h}/{(y1-y0)*540}")
fg = sum(1 for y in range(560, 960) for p in struct.unpack_from("<540I", fb, y*2160) if p != 0)
print(f"virt=on console y=560..959 fg_px={fg}")
PY
