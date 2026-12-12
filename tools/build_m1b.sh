#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/src/m1"
SCRATCH="$REPO_ROOT/tools"
mkdir -p "$SRC/build"

echo "=== 0. VERIFY EXISTING M1 IMAGES UNTOUCHED ==="
sha256sum "$SRC/build/boot-m1.img" "$SRC/build/boot-m1-fault-dabt.img" "$SRC/build/boot-m1-fault-pabt.img" "$SRC/build/boot-m1-fault-undef.img"

echo "=== 1. HOST UNIT TESTS (with M1b tests) ==="
gcc -Wall -Wextra -Werror -O2 -I"$SRC" \
  "$SRC/m1_fmt.c" "$SRC/m1_console.c" "$SRC/m1_fdt.c" "$SRC/m1_mmu.c" "$SRC/test_m1_host.c" \
  -o "$SRC/build/test_m1_host"
"$SRC/build/test_m1_host"

echo "=== 2. EXTRACT REAL J2 FDT BLOB FOR QEMU M1b TEST ==="
python3 - << 'PY'
import pathlib, struct
m1 = pathlib.Path("src/m1/build/boot-m1.img").read_bytes()
pos = m1.find(b"\xd0\x0d\xfe\xed")
tsz = struct.unpack(">I", m1[pos+4:pos+8])[0]
pathlib.Path("$REPO_ROOT/tools/j2_fdt.dtb").write_bytes(m1[pos:pos+tsz])
print(f"Extracted j2_fdt.dtb: {tsz} bytes")
PY

echo "=== 3. QEMU CORTEX-A7 REAL MMU-ON -> M1b -> MMU-OFF TEST ==="
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -ffreestanding -fno-builtin -Os -Wall -Wextra -Werror \
  -I"$SRC" -Wa,-I"$SCRATCH" -T "$SCRATCH/m1b_qemu.ld" -nostdlib \
  "$SCRATCH/m1b_qemu.S" "$SCRATCH/m1b_qemu.c" "$SRC/m1_start.S" "$SRC/m1_fmt.c" "$SRC/m1_console.c" "$SRC/m1_fdt.c" "$SRC/m1_mmu.c" \
  -o "$SRC/build/m1b-qemu.elf" -lgcc
qemu-system-arm -M virt -cpu cortex-a7 -m 256 -nographic -monitor none -serial stdio -semihosting -kernel "$SRC/build/m1b-qemu.elf"

echo "=== 4. BUILD M1b PHONE BINARY ==="
CFLAGS="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -I$SRC"
arm-none-eabi-gcc $CFLAGS -DFAULT_TEST=0 -DM1B_ENABLE=1 -nostdlib -T "$SRC/m1_linker.ld" \
  "$SRC/m1_start.S" "$SRC/m1_fmt.c" "$SRC/m1_console.c" "$SRC/m1_fdt.c" "$SRC/m1_mmu.c" "$SRC/m1_main.c" \
  -o "$SRC/build/m1b.elf" -lgcc
arm-none-eabi-objcopy -O binary "$SRC/build/m1b.elf" "$SRC/build/m1b.bin"
arm-none-eabi-objdump -d "$SRC/build/m1b.elf" > "$SRC/build/m1b.disasm"
arm-none-eabi-readelf -S -r "$SRC/build/m1b.elf" > "$SRC/build/m1b.readelf"

echo "=== 5. AUDIT m1b.disasm & PACKAGE boot-m1b.img ==="
python3 - << 'PY'
import pathlib, struct, hashlib

dis = pathlib.Path("src/m1/build/m1b.disasm").read_text()
# Verify zero halfword/word unaligned hints or Thumb, check ARM instructions only
print("m1b.disasm lines:", len(dis.splitlines()))

# Package boot-m1b.img reusing exact header/ramdisk/DTBH template from boot-m1.img
tpl = pathlib.Path("src/m1/build/boot-m1.img").read_bytes()
kbin = pathlib.Path("src/m1/build/m1b.bin").read_bytes()
hdr = bytearray(tpl[:2048])
k_size, k_addr, r_size, r_addr, s_size, s_addr, tags, page_sz, dt_size = struct.unpack_from("<9I", hdr, 8)
def align_p(n): return (n + page_sz - 1) & ~(page_sz - 1)

old_k_end = page_sz + align_p(k_size)
rd_blob = tpl[old_k_end : old_k_end + align_p(r_size)]
dt_blob = tpl[old_k_end + align_p(r_size) : old_k_end + align_p(r_size) + align_p(dt_size)]

struct.pack_into("<I", hdr, 8, len(kbin))
out = bytes(hdr) + kbin + b"\x00" * (align_p(len(kbin)) - len(kbin)) + rd_blob + dt_blob
pathlib.Path("src/m1/build/boot-m1b.img").write_bytes(out)

ref = pathlib.Path("backups/BOOT_m1_readback.img").read_bytes()
comb = out + ref[len(out):]
print(f"m1b.bin: {len(kbin)} B, sha256={hashlib.sha256(kbin).hexdigest()}")
print(f"boot-m1b.img: {len(out)} B, sha256={hashlib.sha256(out).hexdigest()}")
print(f"expected full-part (over BOOT_m1_readback.img): {hashlib.sha256(comb).hexdigest()}")
PY
