#!/usr/bin/env bash
set -euo pipefail

export LD_LIBRARY_PATH="$HOME/j2-xnu-tools/lib:${LD_LIBRARY_PATH:-}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
SCRATCH="$REPO_ROOT/tools"
cd "$M2"

echo "=== 1c. VERIFY 5 EXPECTED CRCs IN boot-m3b1.img LOADER VS KERNEL IN IMAGE ==="
python3 - << 'PY'
import pathlib, struct, zlib
b = pathlib.Path("build/boot-m3b1.img").read_bytes()
k_sz, k_addr, r_sz, r_addr, s_sz, s_addr, tags, page_sz, dt_sz = struct.unpack_from("<9I", b, 8)
def align_p(n): return (n + page_sz - 1) & ~(page_sz - 1)
ldr = b[page_sz : page_sz + k_sz]
r_off = page_sz + align_p(k_sz)
macho = b[r_off : r_off + r_sz]
ncmds = struct.unpack_from("<I", macho, 16)[0]
off = 28
segs = []
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<2I", macho, off)
    if cmd == 1:
        segname, vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<16s4I", macho, off + 8)
        name = segname.split(b"\x00", 1)[0].decode()
        if filesize > 0:
            crc = zlib.crc32(macho[fileoff : fileoff + filesize]) & 0xFFFFFFFF
            segs.append((name, vmaddr, vmsize, filesize, crc))
    off += cmdsize
for name, vm, vs, fs, crc in segs:
    # Search for (name padded 16, vm, vs, fs, crc) in loader bytes inside boot-m3b1.img
    pat = struct.pack("<16s4I", name.encode(), vm, vs, fs, crc)
    pos = ldr.find(pat)
    assert pos != -1, f"Missing expected entry for {name} in loader!"
    print(f"  {name:10s} vm={vm:#010x} fs={fs:#08x} crc32={crc:#010x} -> FOUND in loader at +{pos:#x}")
PY

echo "=== 1e. NEGATIVE QEMU TEST (1 CORRUPTED BYTE IN __TEXT -> MUST NOT JUMP) ==="
python3 - << 'PY'
import pathlib
m = bytearray(pathlib.Path("build/m3b1.macho").read_bytes())
m[0x190000] ^= 0xFF
pathlib.Path("build/m3b1_corrupt.macho").write_bytes(bytes(m))
PY
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-I"$M2/build" -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b1-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b1_corrupt.macho\"" \
  -T "$SCRATCH/m3a_reloc_qemu.ld" "$SCRATCH/m3a_reloc_qemu.S" -o "build/m3b1-corrupt-qemu.elf"
rm -f build/neg_bc.bin build/neg_fb.bin
(
  sleep 1.2
  echo "pmemsave 0x58200000 0x40 build/neg_bc.bin"
  echo "pmemsave 0x57E05000 0x200000 build/neg_fb.bin"
  echo "quit"
) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b1-corrupt-qemu.elf >/dev/null 2>&1 || true

python3 - << 'PY'
import pathlib, struct
bc = pathlib.Path("build/neg_bc.bin").read_bytes()
words = struct.unpack_from("<16I", bc, 0)
print("  neg_bc (0x26E00000..3F):", " ".join(f"{w:08x}" for w in words))
assert words[0] == 0x4A324243 and words[1] == 2 and words[1] < 0x7F, f"Unexpected stage: {words[1]}"
fb = pathlib.Path("build/neg_fb.bin").read_bytes()
def px(x, y): return struct.unpack_from("<I", fb, y * 2160 + x * 4)[0]
bar1_cnt = sum(1 for y in range(100, 160) for x in range(0, 540, 10) if px(x, y) == 0xFF8000FF)
panic_bg_cnt = sum(1 for y in range(0, 960, 4) for x in range(0, 540, 10) if px(x, y) == 0xFF7A0808)
print(f"  neg_fb: bar1_violet={bar1_cnt}/3240 (exp 0), fail_bg_pixels={panic_bg_cnt} (>0 = FAIL banner)")
assert bar1_cnt == 0 and panic_bg_cnt > 0, "Corrupt image jumped or did not print FAIL!"
PY

run_bc_case() {
  local tag="$1"
  local macho="$2"
  local loader="$3"
  local extra_def="$4"
  arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
    -Wa,-I"$M2/build" -DRELOC_V_EQ_P=1 $extra_def \
    -DRELOC_LOADER_BIN="\"$loader\"" \
    -DXNU_IMG_BIN="\"$macho\"" \
    -T "$SCRATCH/m3a_reloc_qemu.ld" "$SCRATCH/m3a_reloc_qemu.S" -o "build/f_${tag}.elf"
  rm -f "build/f_${tag}_bc.bin" "build/f_${tag}_fb.bin"
  (
    sleep 1.2
    echo "pmemsave 0x58200000 0x40 build/f_${tag}_bc.bin"
    echo "pmemsave 0x57E05000 0x200000 build/f_${tag}_fb.bin"
    echo "quit"
  ) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel "build/f_${tag}.elf" >/dev/null 2>&1 || true
  python3 - "$tag" << 'PY'
import pathlib, struct, sys
tag = sys.argv[1]
bc = pathlib.Path(f"build/f_{tag}_bc.bin").read_bytes()
words = struct.unpack_from("<16I", bc, 0)
fb = pathlib.Path(f"build/f_{tag}_fb.bin").read_bytes()
def px(x, y): return struct.unpack_from("<I", fb, y * 2160 + x * 4)[0]
bar1 = sum(1 for y in range(100, 160) for x in range(0, 540, 10) if px(x, y) == 0xFF8000FF)
print(f"  [{tag}] bar1_violet={bar1}/3240")
print(f"    +0x00..1C: " + " ".join(f"{w:08x}" for w in words[:8]))
print(f"    +0x20..3C: " + " ".join(f"{w:08x}" for w in words[8:]))
PY
}

echo "=== 1f. FOUR RELOCATED-QEMU RECORD TESTS ==="
run_bc_case "1_zero" "build/m3b1.macho" "$M2/build/m3b-m3b1-loader-qemu44.bin" ""
run_bc_case "2_seed5" "build/m3b1.macho" "$M2/build/m3b-m3b1-loader-qemu44.bin" "-DBC_INIT_MAGIC=0x4A324243 -DBC_INIT_COUNT=5"
run_bc_case "3_garbage" "build/m3b1.macho" "$M2/build/m3b-m3b1-loader-qemu44.bin" "-DBC_INIT_MAGIC=0xDEADBEEF -DBC_INIT_COUNT=9"

# Control image without canary 1: extract m3a.macho from boot-m3a.img, build matching loader with M3A_JUMP=1 + M3A_USE_EXPECTED
python3 - << 'PY'
import pathlib, struct, zlib
b = pathlib.Path("build/boot-m3a.img").read_bytes()
k_sz, _, r_sz, _, _, _, _, page_sz, _ = struct.unpack_from("<9I", b, 8)
r_off = page_sz + ((k_sz + page_sz - 1) & ~(page_sz - 1))
macho = b[r_off : r_off + r_sz]
pathlib.Path("build/ctrl_nocanary.macho").write_bytes(macho)
ncmds = struct.unpack_from("<I", macho, 16)[0]
off = 28; segs = []; ent = 0
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<2I", macho, off)
    if cmd == 1:
        segname, vm, vs, fo, fs = struct.unpack_from("<16s4I", macho, off + 8)
        name = segname.split(b"\x00", 1)[0].decode()
        if fs > 0: segs.append((name, vm, vs, fs, zlib.crc32(macho[fo:fo+fs]) & 0xFFFFFFFF))
    elif cmd == 5:
        ent = struct.unpack_from("<17I", macho, off + 16)[15]
    off += cmdsize
lines = ["#ifndef M3A_EXPECTED_H", "#define M3A_EXPECTED_H", "#ifndef __ASSEMBLER__", "#include <stdint.h>",
         f"#define M3A_EXP_FILE_SIZE {len(macho)}u", f"#define M3A_EXP_ENTRY_VA {ent:#010x}u", f"#define M3A_EXP_SEG_COUNT {len(segs)}u",
         "typedef struct { char name[16]; uint32_t vmaddr; uint32_t vmsize; uint32_t filesize; uint32_t crc32; } m3a_exp_seg_t;",
         "static const m3a_exp_seg_t m3a_expected_segs[M3A_EXP_SEG_COUNT] = {"]
for n, vm, vs, fs, crc in segs:
    lines.append(f'    {{ "{n}", {vm:#010x}u, {vs:#010x}u, {fs:#010x}u, {crc:#010x}u }},')
lines += ["};", "#endif", "#endif"]
pathlib.Path("build/ctrl_expected.h").write_text("\n".join(lines) + "\n")
PY
CFLAGS_CTRL="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -DM3A_JUMP=1 -DM3A_USE_EXPECTED=1 -DM3B_SERIAL_ZERO=1 -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -I. -I../m1 -include build/ctrl_expected.h"
SRCS="m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c"
arm-none-eabi-gcc $CFLAGS_CTRL -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/ctrl-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/ctrl-loader-qemu44.elf build/ctrl-loader-qemu44.bin
run_bc_case "4_ctrl_nocanary" "build/ctrl_nocanary.macho" "$M2/build/ctrl-loader-qemu44.bin" ""
