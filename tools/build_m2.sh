#!/usr/bin/env bash
set -euo pipefail

export LD_LIBRARY_PATH="$HOME/j2-xnu-tools/lib:${LD_LIBRARY_PATH:-}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
M1="$ROOT/src/m1"
SCRATCH="$REPO_ROOT/tools"
SHIMS="$SCRATCH/xnu_dt_shims"
XNU_PE="$ROOT/src/xnu-4570.71.2/pexpert"

mkdir -p "$M2/build"
cd "$M2"

echo "=== 1. BUILD M2 TEST KERNEL STUB (Mach-O armv7) ==="
MCFLAGS="-target armv7-apple-darwin11 -marm -mcpu=cortex-a7 -msoft-float -mno-unaligned-access -mllvm -arm-load-store-opt=false -fno-stack-protector -fPIC -ffreestanding -fno-builtin -Os -Wall -Wextra -Werror"
clang $MCFLAGS -c stub/m2_stub_start.S -o build/m2_stub_start.o
clang $MCFLAGS -c stub/m2_stub_main.c -o build/m2_stub_main.o
clang $MCFLAGS -c ../m1/m1_console.c -o build/stub_console.o
clang $MCFLAGS -c ../m1/m1_fmt.c -o build/stub_fmt.o

~/j2-xnu-tools/bin/arm-apple-darwin11-ld -arch armv7 -static -e __start -pagezero_size 0x0 -segaddr __TEXT 0x80001000 \
  build/m2_stub_start.o build/m2_stub_main.o build/stub_console.o build/stub_fmt.o \
  -o build/m2-stub.macho

llvm-objdump -d --mcpu=cortex-a7 build/m2-stub.macho > build/m2-stub.disasm
echo "Stub size: $(wc -c < build/m2-stub.macho) bytes"
echo "Stub abs #0x8000xxxx movt/literal refs: $(cut -d: -f2- build/m2-stub.disasm | grep -v '<' | grep -cE '#0x8000|8000[0-9a-f]{4}' || true)"
echo "Stub ldrd/strd insns: $(cut -d: -f2- build/m2-stub.disasm | grep -cE '\bldrd|\bstrd' || true)"

echo "=== 2. HOST TESTS (Apple device_tree.c + m2_macho_load) ==="
gcc -Wall -Wextra -Wno-unused-parameter -O2 -I"$SHIMS" -I"$XNU_PE" -I. \
  m2_apple_dt.c m2_macho.c "$XNU_PE/gen/device_tree.c" test_m2_host.c \
  -o build/test_m2_host
./build/test_m2_host build/m2-stub.macho

echo "=== 3. BUILD M2 LOADER BINARY ==="
CFLAGS="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -I. -I../m1"
arm-none-eabi-gcc $CFLAGS -nostdlib -T ../m1/m1_linker.ld \
  m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c \
  -o build/m2.elf -lgcc
arm-none-eabi-objcopy -O binary build/m2.elf build/m2.bin
arm-none-eabi-objdump -d build/m2.elf > build/m2.disasm
arm-none-eabi-readelf -S -r build/m2.elf > build/m2.readelf

echo "m2.bin size: $(wc -c < build/m2.bin) bytes"
echo "m2.disasm lines: $(wc -l < build/m2.disasm)"
grep -E "There are no relocations|reloc" build/m2.readelf || true

echo "=== 4. AUDIT m2.disasm & m2-stub.disasm FOR THUMB / UNALIGNED ==="
python3 - << 'PY'
import pathlib, re
dis = pathlib.Path("build/m2.disasm").read_text().splitlines()
insns = [l for l in dis if re.match(r"^\s+[0-9a-f]+:\s+[0-9a-f]{8}\s+", l)]
halfs = [l for l in dis if re.match(r"^\s+[0-9a-f]+:\s+[0-9a-f]{4}\s+", l)]
print(f"m2.disasm ARM insns: {len(insns)}, halfword/Thumb: {len(halfs)}")
assert len(halfs) == 0, f"Thumb insns found: {halfs[:5]}"
PY

echo "=== 5. QEMU CORTEX-A7 END-TO-END M2 -> MACHO STUB TEST ==="
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -ffreestanding -fno-builtin -Os -Wall -Wextra -Werror \
  -I. -I../m1 -Wa,-I"$M2/build" -T "$SCRATCH/m2_qemu.ld" -nostdlib \
  "$SCRATCH/m2_qemu.S" "$SCRATCH/m2_qemu.c" m2_start.S m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c \
  -o build/m2-qemu.elf -lgcc
qemu-system-arm -M virt -cpu cortex-a7 -m 256 -nographic -monitor none -serial stdio -semihosting -kernel build/m2-qemu.elf

echo "=== 6. PACKAGE boot-m2a.img & COMPUTE CHECKSUMS ==="
python3 - << 'PY'
import pathlib, struct, hashlib

tpl = pathlib.Path("../m1/build/boot-m1.img").read_bytes()
kbin = pathlib.Path("build/m2.bin").read_bytes()
rbin = pathlib.Path("build/m2-stub.macho").read_bytes()

hdr = bytearray(tpl[:2048])
old_k_sz, k_addr, old_r_sz, r_addr, s_size, s_addr, tags, page_sz, dt_size = struct.unpack_from("<9I", hdr, 8)
def align_p(n): return (n + page_sz - 1) & ~(page_sz - 1)

old_k_end = page_sz + align_p(old_k_sz)
dt_blob = tpl[old_k_end + align_p(old_r_sz) : old_k_end + align_p(old_r_sz) + align_p(dt_size)]

struct.pack_into("<I", hdr, 8, len(kbin))
struct.pack_into("<I", hdr, 16, len(rbin))
k_pad = b"\x00" * (align_p(len(kbin)) - len(kbin))
r_pad = b"\x00" * (align_p(len(rbin)) - len(rbin))

out = bytes(hdr) + kbin + k_pad + rbin + r_pad + dt_blob
pathlib.Path("build/boot-m2a.img").write_bytes(out)

ref = pathlib.Path("../../backups/BOOT_m1b_readback.img").read_bytes()
comb = out + ref[len(out):]

print(f"m2.bin:        {len(kbin):7d} B  sha256={hashlib.sha256(kbin).hexdigest()}")
print(f"m2-stub.macho: {len(rbin):7d} B  sha256={hashlib.sha256(rbin).hexdigest()}")
print(f"boot-m2a.img:  {len(out):7d} B  sha256={hashlib.sha256(out).hexdigest()}")
print(f"expected_full (over BOOT_m1b_readback.img): {hashlib.sha256(comb).hexdigest()}")
PY
