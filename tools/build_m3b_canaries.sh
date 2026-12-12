#!/usr/bin/env bash
set -euo pipefail

export LD_LIBRARY_PATH="$HOME/j2-xnu-tools/lib:${LD_LIBRARY_PATH:-}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
XNU_WIN="$ROOT/src/xnu-4570.71.2"
XNU_WSL="$HOME/xnu-build/src"
SCRATCH="$REPO_ROOT/tools"

if [ "${EXPORT_PATCHES:-0}" = "1" ]; then
  echo "=== 0. EXPORT UPDATED PATCH 0017 (LF) ==="
  UPSTREAM_REF=$(git -C "$ROOT" rev-list --max-parents=0 HEAD | head -n1)
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- osfmk/arm/start.s) > "$ROOT/patches/0017-arm-start-m3b-fb-canaries.patch"
fi

if [ ! -d "$XNU_WSL" ]; then
  "$ROOT/src/tools/sync_xnu_wsl.sh"
fi

echo "=== 1. COMMON CFLAGS & AUDIT HELPER ==="
cd "$M2"
CFLAGS_BASE="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -DM3A_JUMP=1 -DM3A_USE_EXPECTED=1 -DM3B_SERIAL_ZERO=1 -I. -I../m1"
SRCS="m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c"

audit_loader() {
  local elf="$1"
  local check_elf="$2"
  python3 - "$elf" "$check_elf" << 'PY'
import re, subprocess, sys
elf, check_elf = sys.argv[1], sys.argv[2]
sec_out = subprocess.check_output(["arm-none-eabi-readelf", "-S", "-W", elf]).decode()
for line in sec_out.splitlines():
    m = re.search(r"\[\s*\d+\]\s+(\S+)\s+\S+\s+[0-9a-f]+\s+[0-9a-f]+\s+([0-9a-f]+)", line)
    if m and m.group(1).startswith(".data") and int(m.group(2), 16) != 0:
        sys.exit(f"FAIL: {elf} has non-empty {m.group(1)}")
qrel = subprocess.check_output(["arm-none-eabi-readelf", "-r", "-W", check_elf]).decode()
cur_sec = None
for line in qrel.splitlines():
    m = re.match(r"Relocation section '([^']+)'", line)
    if m: cur_sec = m.group(1); continue
    if "R_ARM_ABS32" in line and cur_sec != ".rel.got":
        sys.exit(f"FAIL: R_ARM_ABS32 in {cur_sec}: {line}")
print(f"AUDIT PASS: {elf} has ZERO .data and ZERO R_ARM_ABS32 outside .got")
PY
}

build_and_test_canary() {
  local level="$1"
  local tag="$2"
  echo "=== BUILD XNU M3B_CANARY=$level ($tag) ==="
  { echo "#define M3B_CANARY $level"; tr -d '\r' < "$XNU_WIN/osfmk/arm/start.s"; } > "$XNU_WSL/osfmk/arm/start.s"
  rm -f "$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475/osfmk/DEVELOPMENT/start.o"
  cd "$XNU_WSL"
  set +e
  "$ROOT/src/tools/xnu-build.sh" all >/tmp/xnu_${tag}.log 2>&1
  set -e
  if [ ! -f "$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475/osfmk/DEVELOPMENT/start.o" ]; then
    tail -n 40 /tmp/xnu_${tag}.log
    exit 1
  fi
  llvm-objdump -d "$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475/osfmk/DEVELOPMENT/start.o" > "$M2/build/${tag}_start.disasm"
  local ldrd_cnt
  ldrd_cnt=$(cut -d: -f2- "$M2/build/${tag}_start.disasm" | grep -cE '\bldrd|\bstrd' || true)
  echo "start.o ($tag) ldrd/strd count: $ldrd_cnt"
  if [ "$ldrd_cnt" -ne 0 ]; then
    echo "ERROR: ldrd/strd found in start.o!"
    exit 1
  fi
  cd "$M2"
  cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/${tag}.macho"

  echo "=== GENERATE ${tag}_expected.h + BUILD LOADER WITH M3A_USE_EXPECTED ($tag) ==="
  python3 - "build/${tag}.macho" "build/${tag}_expected.h" << 'PY'
import pathlib, struct, sys, zlib
macho = pathlib.Path(sys.argv[1]).read_bytes()
ncmds = struct.unpack_from("<I", macho, 16)[0]
off = 28
segs = []
entry_va = 0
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
    "#ifndef M3A_EXPECTED_H",
    "#define M3A_EXPECTED_H",
    "#ifndef __ASSEMBLER__",
    "#include <stdint.h>",
    f"#define M3A_EXP_FILE_SIZE {len(macho)}u",
    f"#define M3A_EXP_ENTRY_VA  {entry_va:#010x}u",
    f"#define M3A_EXP_SEG_COUNT {len(segs)}u",
    "typedef struct { char name[16]; uint32_t vmaddr; uint32_t vmsize; uint32_t filesize; uint32_t crc32; } m3a_exp_seg_t;",
    "static const m3a_exp_seg_t m3a_expected_segs[M3A_EXP_SEG_COUNT] = {",
]
for name, vm, vs, fs, crc in segs:
    lines.append(f'    {{ "{name}", {vm:#010x}u, {vs:#010x}u, {fs:#010x}u, {crc:#010x}u }},')
lines += ["};", "#endif", "#endif"]
pathlib.Path(sys.argv[2]).write_text("\n".join(lines) + "\n")
print(f"Generated {sys.argv[2]}: entry={entry_va:#010x}, segs={len(segs)}")
PY
  local CFLAGS="$CFLAGS_BASE -include build/${tag}_expected.h"
  arm-none-eabi-gcc $CFLAGS -nostdlib -T ../m1/m1_linker.ld $SRCS -o "build/m3b-${tag}-loader.elf" -lgcc
  arm-none-eabi-gcc $CFLAGS -nostdlib -Wl,-q -T ../m1/m1_linker.ld $SRCS -o "build/m3b-${tag}-loader.check.elf" -lgcc
  arm-none-eabi-objcopy -O binary "build/m3b-${tag}-loader.elf" "build/m3b-${tag}-loader.bin"
  audit_loader "build/m3b-${tag}-loader.elf" "build/m3b-${tag}-loader.check.elf"
  echo "m3b-${tag}-loader.bin: $(wc -c < build/m3b-${tag}-loader.bin) B, sha256=$(sha256sum build/m3b-${tag}-loader.bin | awk '{print $1}')"

  arm-none-eabi-gcc $CFLAGS -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld $SRCS -o "build/m3b-${tag}-loader-qemu44.elf" -lgcc
  arm-none-eabi-objcopy -O binary "build/m3b-${tag}-loader-qemu44.elf" "build/m3b-${tag}-loader-qemu44.bin"

  echo "=== RELOCATED QEMU (0x20008000 -> JUMP -> XNU _start) FB & WDT TEST ($tag) ==="
  arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
    -Wa,-I"$M2/build" \
    -DRELOC_V_EQ_P=1 \
    -DRELOC_LOADER_BIN="\"$M2/build/m3b-${tag}-loader-qemu44.bin\"" \
    -DXNU_IMG_BIN="\"$M2/build/${tag}.macho\"" \
    -T "$SCRATCH/m3a_reloc_qemu.ld" "$SCRATCH/m3a_reloc_qemu.S" -o "build/${tag}-reloc-qemu.elf"

  rm -f "build/${tag}_fb.bin" "build/${tag}_wdt.bin" "build/${tag}_bc.bin"
  (
    for _t in 0.4 0.3 0.3 0.3 0.3 0.4 0.5; do
      sleep $_t
      echo "pmemsave 0x581C0000 0x100 build/${tag}_wdt.bin"
      echo "pmemsave 0x58200000 0x40 build/${tag}_bc.bin"
      echo "pmemsave 0x57E05000 0x200000 build/${tag}_fb.bin"
    done
    echo "quit"
  ) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel "build/${tag}-reloc-qemu.elf" >/dev/null 2>&1 || true

  python3 - << PY
import pathlib, struct
wdt = pathlib.Path("build/${tag}_wdt.bin").read_bytes()
wtcon, wtdat, wtcnt, wtclrint = struct.unpack_from("<4I", wdt, 0)
print(f"  ${tag} WDT readback: WTCON={wtcon:#010x} (exp 0x8000), WTDAT={wtdat:#06x}, WTCNT={wtcnt:#06x}, WTCLRINT={wtclrint}")
assert wtcon == 0x8000 and wtclrint == 1, "WDT was NOT disabled cleanly!"

bc = pathlib.Path("build/${tag}_bc.bin").read_bytes()
magic, lstage, bcnt, saved_wtcon, c1, c2 = struct.unpack_from("<6I", bc, 0)
print(f"  ${tag} BC readback (0x58200000): magic={magic:#010x}, stage={lstage}, count={bcnt}, saved_wtcon={saved_wtcon:#010x}")
assert magic == 0x4A324243 and lstage == 5 and bcnt == 1 and saved_wtcon == 0x8025, "Loader breadcrumbs mismatch!"

fb = pathlib.Path("build/${tag}_fb.bin").read_bytes()
def px(x, y):
    return struct.unpack_from("<I", fb, y * 2160 + x * 4)[0]

# Sample clean pixels (first column / uncorrupted pixels; gPanicBase records may overlap other columns once IOKit panics later)
bg_px = px(10, 50)
jump_txt = sum(1 for y in range(8, 24) for x in range(8, 40) if px(x, y) != 0xFF000000)
status_bg_cnt = sum(1 for x in range(0, 540, 10) if px(x, 822) == 0xFF101820)
status_txt = sum(1 for y in range(828, 950) for x in range(8, 520) if px(x, y) != 0xFF101820)
bar1_cnt = sum(1 for y in range(100, 160) for x in range(0, 540, 10) if px(x, y) == 0xFF8000FF)
bar2_cnt = sum(1 for y in range(200, 260) for x in range(0, 540, 10) if px(x, y) == 0xFFFF4500)
bar1_tot = 60 * 54
print(f"  ${tag} FB check: bg(10,50)={bg_px:#010x}, jump_txt={jump_txt}, status_bg={status_bg_cnt}/54, status_txt={status_txt}, bar1_violet={bar1_cnt}/{bar1_tot}, bar2_coral={bar2_cnt}/{bar1_tot}")
assert jump_txt > 20, "JUMP label missing at (8,8)!"
assert status_bg_cnt > 27 and status_txt > 100, "Bottom status block missing!"
assert bar1_cnt > bar1_tot // 2, "Canary 1 Violet full-width bar missing!"
if ${level} >= 2:
    assert bar2_cnt > bar1_tot // 2, "Canary 2 Coral full-width bar missing!"
else:
    assert bar2_cnt == 0, "Unexpected Coral bar in M3b.1!"
PY

  echo "=== PACKAGE boot-${tag}.img (NOT STAGED IN TWRP) ==="
  python3 - << PY
import pathlib, struct, hashlib
tpl = pathlib.Path("../m1/build/boot-m1.img").read_bytes()
kbin = pathlib.Path("build/m3b-${tag}-loader.bin").read_bytes()
rbin = pathlib.Path("build/${tag}.macho").read_bytes()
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
pathlib.Path("build/boot-${tag}.img").write_bytes(out)
# Expected full hash if flashed after fixed M3a (BOOT_m3a_fixed_readback.img tail is identical after 8,849,408)
print(f"  boot-${tag}.img: {len(out)} B, sha256={hashlib.sha256(out).hexdigest()}")
ref_p = pathlib.Path("../../backups/BOOT_m3a_fixed_readback.img")
if ref_p.exists():
    ref = ref_p.read_bytes()
    comb = out + ref[len(out):]
    print(f"  expected_full (over BOOT_m3a_fixed_readback.img): {hashlib.sha256(comb).hexdigest()}")
PY
}

build_and_test_canary 1 "m3b1"
build_and_test_canary 2 "m3b2"
