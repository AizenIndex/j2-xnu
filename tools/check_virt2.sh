#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
SCRATCH="$REPO_ROOT/tools"

cat > /tmp/hyp_drop.S << 'EOF'
    .syntax unified
    .arch armv7-a
    .arch_extension virt
    .arm
    .section .text.qhyp, "ax", %progbits
    .globl _hyp_entry
_hyp_entry:
    mrs     r0, cpsr
    and     r1, r0, #0x1f
    cmp     r1, #0x1a       /* HYP? */
    bne     _qemu_reloc_start
    bic     r0, r0, #0x1f
    orr     r0, r0, #0x13   /* SVC */
    orr     r0, r0, #0x1c0  /* AIF masked */
    msr     spsr_cxsf, r0
    ldr     r0, =_qemu_reloc_start
    msr     elr_hyp, r0
    eret
EOF
sed 's/ENTRY(_qemu_reloc_start)/ENTRY(_hyp_entry)/' "$SCRATCH/m3a_reloc_qemu.ld" > /tmp/m3b3_hyp.ld
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-I"$M2/build" -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b3-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b3.macho\"" \
  -T /tmp/m3b3_hyp.ld /tmp/hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o /tmp/m3b3-hyp-qemu.elf

echo "=== 1. Run virt=off (PFR1[15:12]=0) ==="
rm -f /tmp/q_voff.log /tmp/fb_voff.bin
(
  sleep 2.0
  echo 'pmemsave 0x57E05000 0x200000 "/tmp/fb_voff.bin"'
  echo "info registers"
  echo "quit"
) | timeout 10 qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel /tmp/m3b3-hyp-qemu.elf -d int -D /tmp/q_voff.log >/tmp/mon_voff.txt 2>&1 || true

echo "=== 2. Run virt=on (PFR1[15:12]=1, HYP->SVC trampoline) ==="
rm -f /tmp/q_von.log /tmp/fb_von.bin
(
  sleep 2.0
  echo 'pmemsave 0x57E05000 0x200000 "/tmp/fb_von.bin"'
  echo "info registers"
  echo "quit"
) | timeout 10 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel /tmp/m3b3-hyp-qemu.elf -d int -D /tmp/q_von.log >/tmp/mon_von.txt 2>&1 || true

python3 - << 'PY'
import pathlib, struct

def report(label, logp, fbp, monp):
    lines = pathlib.Path(logp).read_text(errors="replace").splitlines()
    excs = [(i, l) for i, l in enumerate(lines) if "Taking exception" in l]
    undefs = sum(1 for _, l in excs if "Undefined" in l)
    dabts = sum(1 for _, l in excs if "Data Abort" in l)
    pabts = sum(1 for _, l in excs if "Prefetch Abort" in l)
    print(f"--- {label}: total_excs={len(excs)} (Undef={undefs}, DAbt={dabts}, PAbt={pabts}) ---")
    for idx, (ln, _) in enumerate(excs[:10]):
        ctx = " | ".join(lines[max(0,ln-1):min(len(lines),ln+5)])
        print(f"  [{idx}] {ctx}")
    if len(excs) > 10:
        for idx in range(len(excs)):
            if "Data Abort" in excs[idx][1]:
                ln = excs[idx][0]
                ctx = " | ".join(lines[max(0,ln-1):min(len(lines),ln+5)])
                print(f"  [first DAbt #{idx}] {ctx}")
                break
    fbp = pathlib.Path(fbp)
    if fbp.exists():
        fb = fbp.read_bytes()
        bars = []
        for bn, y0, y1, col in [
            ("Violet",100,160,0xFF8000FF), ("Coral",200,260,0xFFFF4500),
            ("Mint",390,410,0xFF00FF88), ("Orchid",435,450,0xFFCC66FF),
            ("Crimson",460,465,0xFFFF0033), ("Chartreuse",465,470,0xFFCCFF00),
            ("SkyBlue",470,475,0xFF0099FF)
        ]:
            hit = sum(1 for y in range(y0, y1) for px in struct.unpack_from("<540I", fb, y*2160) if px == col)
            bars.append(f"{bn}={hit}/{(y1-y0)*540}")
        print("  FB:", ", ".join(bars))
    else:
        print("  FB missing:", fbp)
    for l in pathlib.Path(monp).read_text(errors="replace").splitlines():
        if l.startswith(("R00=", "R12=", "PSR=")):
            print("  MON:", l)

report("virt=off (PFR1[15:12]=0)", "/tmp/q_voff.log", "/tmp/fb_voff.bin", "/tmp/mon_voff.txt")
report("virt=on  (PFR1[15:12]=1)", "/tmp/q_von.log",  "/tmp/fb_von.bin",  "/tmp/mon_von.txt")
PY
