#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"

echo "=== 0d. BACKUP REPO ==="
cd "$ROOT/.."
OUT="$ROOT/backups/j2-ios-port-snapshot-$(date +%Y%m%d-%H%M%S).tar.gz"
tar -czf "$OUT" --exclude="*/backups/*" --exclude="*/.git/*" "$(basename "$ROOT")" 
ls -lh "$OUT"
stat -c "BACKUP_PATH=%n BACKUP_BYTES=%s" "$OUT"

echo "=== 0c. QEMU virtualization=off vs virtualization=on (m3b3-reloc-qemu.elf) ==="
cd "$M2"
rm -f /tmp/q_virt_off.log /tmp/q_virt_on.log /tmp/fb_off.bin /tmp/fb_on.bin

(
  sleep 1.2
  echo "pmemsave 0x57E05000 0x200000 /tmp/fb_off.bin"
  echo "quit"
) | timeout 8 qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b3-reloc-qemu.elf -d int -D /tmp/q_virt_off.log >/dev/null 2>&1 || true

(
  sleep 1.2
  echo "pmemsave 0x57E05000 0x200000 /tmp/fb_on.bin"
  echo "quit"
) | timeout 8 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b3-reloc-qemu.elf -d int -D /tmp/q_virt_on.log >/dev/null 2>&1 || true

python3 - << 'PY'
import pathlib, re, struct

def inspect(name, logp, fbp):
    txt = pathlib.Path(logp).read_text(errors="replace")
    lines = txt.splitlines()
    excs = [l for l in lines if "Taking exception" in l or "Undef" in l or "Data Abort" in l or "Prefetch Abort" in l]
    print(f"--- {name}: log_lines={len(lines)}, exc_events={len(excs)} ---")
    for e in excs[:20]:
        print("  ", e)
    fb = pathlib.Path(fbp).read_bytes()
    bars = [
        ("Violet", 100, 160, 0xFF8000FF),
        ("Mint",   390, 410, 0xFF00FF88),
        ("Orchid", 435, 450, 0xFFCC66FF),
        ("Crimson",460, 465, 0xFFFF0033),
        ("SkyBlue",470, 475, 0xFF0099FF),
    ]
    res = []
    for bn, y0, y1, col in bars:
        hit = sum(1 for y in range(y0, y1) for p in struct.unpack_from("<540I", fb, y*2160) if p == col)
        tot = (y1 - y0) * 540
        res.append(f"{bn}={hit}/{tot}")
    print("  FB:", ", ".join(res))

inspect("virt=off", "/tmp/q_virt_off.log", "/tmp/fb_off.bin")
inspect("virt=on",  "/tmp/q_virt_on.log",  "/tmp/fb_on.bin")
PY
