#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT/src/m2"
SCRATCH="$REPO_ROOT/tools"
python3 - << 'PY'
import pathlib
m = bytearray(pathlib.Path("build/m3b2.macho").read_bytes())
m[0x190000] ^= 0xFF
pathlib.Path("build/m3b2_corrupt.macho").write_bytes(bytes(m))
PY
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"build/m3b-m3b2-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"build/m3b2_corrupt.macho\"" \
  -T "$SCRATCH/m3a_reloc_qemu.ld" "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b2-corrupt-qemu.elf
rm -f build/m3b2_neg_bc.bin build/m3b2_neg_fb.bin
(
  sleep 1.2
  echo "pmemsave 0x58200000 0x40 build/m3b2_neg_bc.bin"
  echo "pmemsave 0x57E05000 0x200000 build/m3b2_neg_fb.bin"
  echo "quit"
) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b2-corrupt-qemu.elf >/dev/null 2>&1 || true
python3 - << 'PY'
import pathlib, struct
bc = pathlib.Path("build/m3b2_neg_bc.bin").read_bytes()
words = struct.unpack_from("<16I", bc, 0)
fb = pathlib.Path("build/m3b2_neg_fb.bin").read_bytes()
def px(x, y): return struct.unpack_from("<I", fb, y*2160 + x*4)[0]
b1 = sum(1 for y in range(100, 160) for x in range(0, 540, 10) if px(x,y) == 0xFF8000FF)
b2 = sum(1 for y in range(200, 260) for x in range(0, 540, 10) if px(x,y) == 0xFFFF4500)
fail_bg = sum(1 for y in range(0, 960, 4) for x in range(0, 540, 10) if px(x,y) == 0xFF7A0808)
print("m3b2 neg_bc:", " ".join(f"{w:08x}" for w in words[:8]))
print(f"m3b2 neg_fb: bar1={b1}/3240, bar2={b2}/3240, fail_bg={fail_bg}")
assert words[0] == 0x4A324243 and words[1] == 2 and b1 == 0 and b2 == 0 and fail_bg > 0
PY
