#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
cd "$M2"

# Check if qemu-system-arm -M virt,virtualization=on boots in NS SVC or HYP!
(
  sleep 2.0
  echo "pmemsave 0x57E05000 0x200000 /tmp/fb_on2.bin"
  echo "info registers"
  echo "quit"
) | timeout 10 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b3-reloc-qemu.elf -d int -D /tmp/q_virt_on2.log >/tmp/q_mon_on.txt 2>&1 || true

(
  sleep 2.0
  echo "pmemsave 0x57E05000 0x200000 /tmp/fb_off2.bin"
  echo "info registers"
  echo "quit"
) | timeout 10 qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b3-reloc-qemu.elf >/tmp/q_mon_off.txt 2>&1 || true

python3 - << 'PY'
import pathlib, struct

def check_fb(name, fbp):
    p = pathlib.Path(fbp)
    if not p.exists():
        print(f"{name}: missing {fbp}")
        return
    fb = p.read_bytes()
    bars = [
        ("Violet",    100, 160, 0xFF8000FF),
        ("Coral",     200, 260, 0xFFFF4500),
        ("Mint",      390, 410, 0xFF00FF88),
        ("Orchid",    435, 450, 0xFFCC66FF),
        ("Crimson",   460, 465, 0xFFFF0033),
        ("Chartreuse",465, 470, 0xFFCCFF00),
        ("SkyBlue",   470, 475, 0xFF0099FF),
    ]
    res = []
    for bn, y0, y1, col in bars:
        hit = sum(1 for y in range(y0, y1) for px in struct.unpack_from("<540I", fb, y*2160) if px == col)
        tot = (y1 - y0) * 540
        res.append(f"{bn}={hit}/{tot}")
    print(f"{name} FB:", ", ".join(res))

check_fb("virt=off (no -d int)", "/tmp/fb_off2.bin")
check_fb("virt=on (-d int)",     "/tmp/fb_on2.bin")

txt_on = pathlib.Path("/tmp/q_virt_on2.log").read_text(errors="replace").splitlines()
excs_on = [l for l in txt_on if "Taking exception" in l]
print(f"virt=on log lines={len(txt_on)}, exceptions={len(excs_on)}")
for e in excs_on[:20]:
    print("  ON:", e)
for line in pathlib.Path("/tmp/q_mon_on.txt").read_text(errors="replace").splitlines()[-15:]:
    print("  MON_ON:", line)
for line in pathlib.Path("/tmp/q_mon_off.txt").read_text(errors="replace").splitlines()[-15:]:
    print("  MON_OFF:", line)
PY
