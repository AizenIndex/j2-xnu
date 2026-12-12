#!/usr/bin/env bash
set -euo pipefail

export LD_LIBRARY_PATH="$HOME/j2-xnu-tools/lib:${LD_LIBRARY_PATH:-}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
XNU_WIN="$ROOT/src/xnu-4570.71.2"
XNU_WSL="$HOME/xnu-build/src"
SCRATCH="$REPO_ROOT/tools"

FILES=(
  "osfmk/arm/start.s"
  "osfmk/arm/locore.s"
  "osfmk/arm/arm_init.c"
  "osfmk/arm/machine_routines.c"
  "osfmk/kern/debug.c"
)

if [ "${EXPORT_PATCHES:-0}" = "1" ]; then
  echo "=== 0. EXPORT UPDATED PATCH 0017 (LF) ==="
  UPSTREAM_REF=$(git -C "$ROOT" rev-list --max-parents=0 HEAD | head -n1)
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- "${FILES[@]}") > "$ROOT/patches/0017-arm-start-m3b-fb-canaries.patch"
fi

if [ ! -d "$XNU_WSL" ]; then
  "$ROOT/src/tools/sync_xnu_wsl.sh"
fi

echo "=== 1. BUILD XNU M3B_CANARY=3 (m3b3) ==="
for f in "${FILES[@]}"; do
  { echo "#define M3B_CANARY 3"; tr -d '\r' < "$XNU_WIN/$f"; } > "$XNU_WSL/$f"
done
mkdir -p "$M2/build"
rm -f "$HOME/xnu-build/obj/mach.development.exynos3475" "$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475/osfmk/DEVELOPMENT/"{start.o,locore.o,arm_init.o,machine_routines.o,debug.o}
cd "$XNU_WSL"
set +e
"$ROOT/src/tools/xnu-build.sh" all >"$M2/build/xnu_m3b3.log" 2>&1
set -e
if [ ! -f "$HOME/xnu-build/obj/mach.development.exynos3475" ]; then
  tail -n 60 "$M2/build/xnu_m3b3.log"
  exit 1
fi
llvm-objdump -d "$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475/osfmk/DEVELOPMENT/start.o" > "$M2/build/m3b3_start.disasm"
ldrd_cnt=$(cut -d: -f2- "$M2/build/m3b3_start.disasm" | grep -cE '\bldrd|\bstrd' || true)
echo "start.o (m3b3) ldrd/strd count: $ldrd_cnt"
[ "$ldrd_cnt" -eq 0 ] || exit 1

cd "$M2"
cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/m3b3.macho"

echo "=== 2. GENERATE m3b3_expected.h + BUILD LOADER WITH M3A_USE_EXPECTED ==="
python3 - "build/m3b3.macho" "build/m3b3_expected.h" << 'PY'
import pathlib, struct, sys, zlib
macho = pathlib.Path(sys.argv[1]).read_bytes()
ncmds = struct.unpack_from("<I", macho, 16)[0]
off = 28; segs = []; entry_va = 0
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<2I", macho, off)
    if cmd == 1:
        segname, vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<16s4I", macho, off + 8)
        name = segname.split(b"\x00", 1)[0].decode()
        if filesize > 0:
            crc = zlib.crc32(macho[fileoff : fileoff + filesize]) & 0xFFFFFFFF
            segs.append((name, vmaddr, vmsize, filesize, crc))
    elif cmd == 5:
        entry_va = struct.unpack_from("<17I", macho, off + 16)[15]
    off += cmdsize
lines = [
    "#ifndef M3A_EXPECTED_H", "#define M3A_EXPECTED_H", "#ifndef __ASSEMBLER__",
    "#include <stdint.h>",
    f"#define M3A_EXP_FILE_SIZE {len(macho)}u",
    f"#define M3A_EXP_ENTRY_VA  {entry_va:#010x}u",
    f"#define M3A_EXP_SEG_COUNT {len(segs)}u",
    "typedef struct { char name[16]; uint32_t vmaddr; uint32_t vmsize; uint32_t filesize; uint32_t crc32; } m3a_exp_seg_t;",
    "static const m3a_exp_seg_t m3a_expected_segs[M3A_EXP_SEG_COUNT] = {",
]
for n, vm, vs, fs, crc in segs:
    lines.append(f'    {{ "{n}", {vm:#010x}u, {vs:#010x}u, {fs:#010x}u, {crc:#010x}u }},')
lines += ["};", "#endif", "#endif"]
pathlib.Path(sys.argv[2]).write_text("\n".join(lines) + "\n")
print(f"Generated {sys.argv[2]}: entry={entry_va:#010x}, segs={len(segs)}")
PY

CFLAGS="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -DM3A_JUMP=1 -DM3A_USE_EXPECTED=1 -DM3B_SERIAL_ZERO=1 -I. -I../m1 -include build/m3b3_expected.h"
SRCS="m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c"
arm-none-eabi-gcc $CFLAGS -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b3-loader.elf -lgcc
arm-none-eabi-gcc $CFLAGS -nostdlib -Wl,-q -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b3-loader.check.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3b-m3b3-loader.elf build/m3b-m3b3-loader.bin

python3 - << 'PY'
import re, subprocess, sys
sec_out = subprocess.check_output(["arm-none-eabi-readelf", "-S", "-W", "build/m3b-m3b3-loader.elf"]).decode()
for line in sec_out.splitlines():
    m = re.search(r"\[\s*\d+\]\s+(\S+)\s+\S+\s+[0-9a-f]+\s+[0-9a-f]+\s+([0-9a-f]+)", line)
    if m and m.group(1).startswith(".data") and int(m.group(2), 16) != 0:
        sys.exit(f"FAIL: non-empty {m.group(1)}")
qrel = subprocess.check_output(["arm-none-eabi-readelf", "-r", "-W", "build/m3b-m3b3-loader.check.elf"]).decode()
cur_sec = None
for line in qrel.splitlines():
    m = re.match(r"Relocation section '([^']+)'", line)
    if m: cur_sec = m.group(1); continue
    if "R_ARM_ABS32" in line and cur_sec != ".rel.got":
        sys.exit(f"FAIL: R_ARM_ABS32 in {cur_sec}: {line}")
print("AUDIT PASS: m3b-m3b3-loader.elf has ZERO .data and ZERO R_ARM_ABS32 outside .got")
PY
echo "m3b-m3b3-loader.bin: $(wc -c < build/m3b-m3b3-loader.bin) B, sha256=$(sha256sum build/m3b-m3b3-loader.bin | awk '{print $1}')"

arm-none-eabi-gcc $CFLAGS -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b3-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3b-m3b3-loader-qemu44.elf build/m3b-m3b3-loader-qemu44.bin

echo "=== 3. RELOCATED QEMU NORMAL + EXCEPTION BAR TEST (m3b3) ==="
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b3-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b3.macho\"" \
  -T "$SCRATCH/m3a_reloc_qemu.ld" "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b3-reloc-qemu.elf

rm -f build/m3b3_fb.bin build/m3b3_wdt.bin build/m3b3_bc.bin
(
  for _t in 0.4 0.3 0.3 0.3 0.3 0.4 0.5; do
    sleep $_t
    echo "pmemsave 0x581C0000 0x100 build/m3b3_wdt.bin"
    echo "pmemsave 0x58200000 0x40 build/m3b3_bc.bin"
    echo "pmemsave 0x57E05000 0x200000 build/m3b3_fb.bin"
  done
  echo "quit"
) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b3-reloc-qemu.elf >/dev/null 2>&1 || true

python3 - << 'PY'
import pathlib, struct
wdt = pathlib.Path("build/m3b3_wdt.bin").read_bytes()
wtcon, wtdat, wtcnt, wtclrint = struct.unpack_from("<4I", wdt, 0)
print(f"  m3b3 WDT readback: WTCON={wtcon:#010x}, WTCLRINT={wtclrint}")
assert wtcon == 0x8000 and wtclrint == 1
bc = pathlib.Path("build/m3b3_bc.bin").read_bytes()
magic, lstage, bcnt, saved_wtcon = struct.unpack_from("<4I", bc, 0)
print(f"  m3b3 BC readback: magic={magic:#010x}, stage={lstage}, count={bcnt}, saved_wtcon={saved_wtcon:#010x}")
assert magic == 0x4A324243 and lstage == 5 and bcnt == 1 and saved_wtcon == 0x8025

fb = pathlib.Path("build/m3b3_fb.bin").read_bytes()
def count_bar(y0, y1, color):
    tot = (y1 - y0) * 540
    hit = 0
    for y in range(y0, y1):
        row = struct.unpack_from("<540I", fb, y * 2160)
        hit += sum(1 for p in row if p == color)
    return hit, tot

bars = [
    ("Canary 1 Violet (MMU OFF)",        100, 160, 0xFF8000FF),
    ("Canary 2 Coral (MMU ON)",          200, 260, 0xFFFF4500),
    ("Canary (a) Royal Blue (VFP/pre-arm_init)", 270, 290, 0xFF0055FF),
    ("Canary (b) Gold Yellow (arm_init entry)",  300, 320, 0xFFFFD700),
    ("Canary (c) Hot Pink (PE_init_platform)",   330, 350, 0xFFFF0099),
    ("Canary (d) Turquoise (arm_vm_init)",       360, 380, 0xFF00CC99),
    ("Canary (e) Bright Mint (kernel_bootstrap)",390, 410, 0xFF00FF88),
    ("Exc Debugger/Panic Orchid",                435, 450, 0xFFCC66FF),
    ("Exc fleh_undef Crimson",                   460, 465, 0xFFFF0033),
    ("Exc fleh_dataabt Sky Blue",                470, 475, 0xFF0099FF),
]
for name, y0, y1, col in bars:
    h, t = count_bar(y0, y1, col)
    print(f"  {name:42s}: {h:5d}/{t:5d} px ({100.0*h/t:5.1f}%)")
    assert h > t // 2, f"Missing {name}!"
PY

echo "=== 4. NEGATIVE CORRUPT-SEGMENT TEST (m3b3) ==="
python3 - << 'PY'
import pathlib
m = bytearray(pathlib.Path("build/m3b3.macho").read_bytes())
m[0x190000] ^= 0xFF
pathlib.Path("build/m3b3_corrupt.macho").write_bytes(bytes(m))
PY
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b3-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b3_corrupt.macho\"" \
  -T "$SCRATCH/m3a_reloc_qemu.ld" "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b3-corrupt-qemu.elf
rm -f build/m3b3_neg_bc.bin build/m3b3_neg_fb.bin
(
  sleep 1.2
  echo "pmemsave 0x58200000 0x40 build/m3b3_neg_bc.bin"
  echo "pmemsave 0x57E05000 0x200000 build/m3b3_neg_fb.bin"
  echo "quit"
) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b3-corrupt-qemu.elf >/dev/null 2>&1 || true
python3 - << 'PY'
import pathlib, struct
bc = pathlib.Path("build/m3b3_neg_bc.bin").read_bytes()
w = struct.unpack_from("<16I", bc, 0)
fb = pathlib.Path("build/m3b3_neg_fb.bin").read_bytes()
def px(x,y): return struct.unpack_from("<I", fb, y*2160 + x*4)[0]
b1 = sum(1 for y in range(100,160) for x in range(0,540,10) if px(x,y)==0xFF8000FF)
fail_bg = sum(1 for y in range(0,960,4) for x in range(0,540,10) if px(x,y)==0xFF7A0808)
print("  m3b3 neg_bc:", " ".join(f"{x:08x}" for x in w[:8]))
print(f"  m3b3 neg_fb: bar1={b1}/3240, fail_bg={fail_bg}")
assert w[0] == 0x4A324243 and w[1] == 2 and b1 == 0 and fail_bg > 0
PY

echo "=== 5. PACKAGE boot-m3b3.img (NOT STAGED IN TWRP) ==="
python3 - << 'PY'
import pathlib, struct, hashlib
import os
tpl_p = pathlib.Path(os.environ.get("BOOT_TEMPLATE", "../m1/build/boot-m1.img"))
if not tpl_p.exists():
    print(f"SKIP packaging: missing {tpl_p} (set BOOT_TEMPLATE or build M1 first)")
    raise SystemExit(0)
tpl = tpl_p.read_bytes()
kbin = pathlib.Path("build/m3b-m3b3-loader.bin").read_bytes()
rbin = pathlib.Path("build/m3b3.macho").read_bytes()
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
pathlib.Path("build/boot-m3b3.img").write_bytes(out)
print(f"  boot-m3b3.img: {len(out)} B, sha256={hashlib.sha256(out).hexdigest()}")
ref_p = pathlib.Path("../../backups/BOOT_m3b2_readback.img")
if ref_p.exists():
    ref = ref_p.read_bytes()
    comb = out + ref[len(out):]
    print(f"  expected_full (over BOOT_m3b2_readback.img): {hashlib.sha256(comb).hexdigest()}")
PY
