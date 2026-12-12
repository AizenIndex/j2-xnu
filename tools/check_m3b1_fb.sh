#!/usr/bin/env bash
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT/src/m2"
rm -f build/test_fb*.bin
(
  sleep 1.0
  echo "pmemsave 0x57E05000 0x100000 build/test_fb1.bin"
  sleep 2.0
  echo "pmemsave 0x57E05000 0x100000 build/test_fb2.bin"
  echo "quit"
) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b1-reloc-qemu.elf >/dev/null 2>&1
python3 - << 'PY'
import pathlib, struct
for fn in ["build/test_fb1.bin", "build/test_fb2.bin"]:
    b = pathlib.Path(fn).read_bytes()
    cols = set(struct.unpack_from("<I", b, i)[0] for i in range(0, len(b), 4))
    y100 = struct.unpack_from("<I", b, 100 * 2160)[0]
    print(fn, "y100=", hex(y100), "colors=", [hex(c) for c in sorted(cols)])
PY
