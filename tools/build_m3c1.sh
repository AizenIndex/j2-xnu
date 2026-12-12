#!/usr/bin/env bash
set -euo pipefail

export LD_LIBRARY_PATH="$HOME/j2-xnu-tools/lib:${LD_LIBRARY_PATH:-}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
M2="$ROOT/src/m2"
XNU_WIN="$ROOT/src/xnu-4570.71.2"
XNU_WSL="$HOME/xnu-build/src"
SCRATCH="$REPO_ROOT/tools"

CANARY_FILES=(
  "osfmk/arm/start.s"
  "osfmk/arm/locore.s"
  "osfmk/arm/arm_init.c"
  "osfmk/arm/machine_routines.c"
  "osfmk/kern/debug.c"
)
CONSOLE_FILES=(
  "osfmk/arm/model_dep.c"
  "pexpert/arm/pe_init.c"
  "pexpert/arm/pe_kprintf.c"
  "osfmk/console/video_scroll.c"
  "osfmk/console/video_console.c"
)
IOKIT_FILES=(
  "iokit/KernelConfigTables.cpp"
  "iokit/Kernel/IOPlatformExpert.cpp"
)

if [ "${EXPORT_PATCHES:-0}" = "1" ]; then
  echo "=== 0. EXPORT PATCHES 0017, 0018, 0020, 0021 (LF) ==="
  UPSTREAM_REF=$(git -C "$ROOT" rev-list --max-parents=0 HEAD | head -n1)
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- "${CANARY_FILES[@]}") > "$ROOT/patches/0017-arm-start-m3b-fb-canaries.patch"
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- "${CONSOLE_FILES[@]:0:4}") > "$ROOT/patches/0018-m3b4-console-and-savepanic-guard.patch"
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- "osfmk/console/video_console.c") > "$ROOT/patches/0020-vcattach-preserve-early-kprintf.patch"
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- "${IOKIT_FILES[@]}") > "$ROOT/patches/0021-m3c1-j2pe-platform-expert.patch"
fi

if [ ! -d "$XNU_WSL" ]; then
  "$ROOT/src/tools/sync_xnu_wsl.sh"
fi

echo "=== 1. BUILD XNU M3B_CANARY=4 + M3c.1 J2PE (m3c1) ==="
for f in "${CANARY_FILES[@]}" "${CONSOLE_FILES[@]}"; do
  { echo "#define M3B_CANARY 4"; tr -d '\r' < "$XNU_WIN/$f"; } > "$XNU_WSL/$f"
done
for f in "${IOKIT_FILES[@]}"; do
  tr -d '\r' < "$XNU_WIN/$f" > "$XNU_WSL/$f"
done

OBJ_DEV="$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475"
mkdir -p "$M2/build" "$ROOT/build"
rm -f "$HOME/xnu-build/obj/mach.development.exynos3475" \
  "$OBJ_DEV/osfmk/DEVELOPMENT/"{start.o,locore.o,arm_init.o,machine_routines.o,debug.o,model_dep.o,video_scroll.o,video_console.o} \
  "$OBJ_DEV/pexpert/DEVELOPMENT/"{pe_init.o,pe_kprintf.o} \
  "$OBJ_DEV/iokit/DEVELOPMENT/"{KernelConfigTables.o,IOPlatformExpert.o}

cd "$XNU_WSL"
set +e
"$ROOT/src/tools/xnu-build.sh" all >"$M2/build/xnu_m3c1.log" 2>&1
set -e
if [ ! -f "$HOME/xnu-build/obj/mach.development.exynos3475" ]; then
  tail -n 60 "$M2/build/xnu_m3c1.log"
  exit 1
fi

llvm-objdump -d "$OBJ_DEV/osfmk/DEVELOPMENT/start.o" > "$M2/build/m3c1_start.disasm"
ldrd_cnt=$(cut -d: -f2- "$M2/build/m3c1_start.disasm" | grep -cE '\bldrd|\bstrd' || true)
echo "start.o (m3c1) ldrd/strd count: $ldrd_cnt"
[ "$ldrd_cnt" -eq 0 ] || exit 1

cd "$M2"
cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/m3c1.macho"
echo "m3c1.macho size=$(stat -c%s build/m3c1.macho) sha256=$(sha256sum build/m3c1.macho | awk '{print $1}')"

gen_expected() {
  python3 - "$1" "$2" << 'PY'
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
print(f"Generated {sys.argv[2]}: size={len(macho)}, entry={entry_va:#010x}, segs={len(segs)}")
for n, vm, vs, fs, crc in segs:
    print(f"  {n:12s} vm={vm:#010x} sz={fs:#x} crc={crc:#010x}")
PY
}

echo "=== 2. GENERATE m3c1_expected.h + BUILD LOADER ==="
gen_expected "build/m3c1.macho" "build/m3c1_expected.h"

CFLAGS_BASE=(-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror "-ffile-prefix-map=$ROOT=j2" -DM3A_JUMP=1 -DM3A_USE_EXPECTED=1 -DM3B_SERIAL_ZERO=1 -DM3B4_SPLIT_VIDEO=1 -I. -I../m1)
SRCS=(m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c)

arm-none-eabi-gcc "${CFLAGS_BASE[@]}" -include build/m3c1_expected.h -nostdlib -T ../m1/m1_linker.ld "${SRCS[@]}" -o build/m3c1-loader.elf -lgcc
arm-none-eabi-gcc "${CFLAGS_BASE[@]}" -include build/m3c1_expected.h -nostdlib -Wl,-q -T ../m1/m1_linker.ld "${SRCS[@]}" -o build/m3c1-loader.check.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3c1-loader.elf build/m3c1-loader.bin

python3 - << 'PY'
import re, subprocess, sys, pathlib
sec_out = subprocess.check_output(["arm-none-eabi-readelf", "-S", "-W", "build/m3c1-loader.elf"]).decode()
for line in sec_out.splitlines():
    m = re.search(r"\[\s*\d+\]\s+(\S+)\s+\S+\s+[0-9a-f]+\s+[0-9a-f]+\s+([0-9a-f]+)", line)
    if m and m.group(1).startswith(".data") and int(m.group(2), 16) != 0:
        sys.exit(f"FAIL: non-empty {m.group(1)}")
qrel = subprocess.check_output(["arm-none-eabi-readelf", "-r", "-W", "build/m3c1-loader.check.elf"]).decode()
cur_sec = None
for line in qrel.splitlines():
    m = re.match(r"Relocation section '([^']+)'", line)
    if m: cur_sec = m.group(1); continue
    if "R_ARM_ABS32" in line and cur_sec != ".rel.got":
        sys.exit(f"FAIL: R_ARM_ABS32 in {cur_sec}: {line}")
sz = pathlib.Path("build/m3c1-loader.bin").stat().st_size
max_k_area = 19 * 2048  # 0x9800 = 38,912 B -> 0xA000 ramdisk offset
if sz > max_k_area:
    sys.exit(f"FAIL: Loader {sz} B exceeds {max_k_area} B (19x2048); ramdisk offset would shift past 0xA000!")
headroom = max_k_area - sz
print(f"AUDIT PASS: m3c1-loader.bin {sz} B (<= {max_k_area}, headroom {headroom} B before 0xA000), ZERO .data, ZERO R_ARM_ABS32 outside .got")
PY
echo "m3c1-loader.bin sha256=$(sha256sum build/m3c1-loader.bin | awk '{print $1}')"

arm-none-eabi-gcc "${CFLAGS_BASE[@]}" -include build/m3c1_expected.h -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld "${SRCS[@]}" -o build/m3c1-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3c1-loader-qemu44.elf build/m3c1-loader-qemu44.bin

cat > build/m3c1_hyp_drop.S << 'EOF'
    .syntax unified
    .arch armv7-a
    .arch_extension virt
    .arm
    .section .text.qhyp, "ax", %progbits
    .globl _hyp_entry
_hyp_entry:
    mrs     r0, cpsr
    and     r1, r0, #0x1f
    cmp     r1, #0x1a
    bne     _qemu_reloc_start
    bic     r0, r0, #0x1f
    orr     r0, r0, #0x13
    orr     r0, r0, #0x1c0
    msr     spsr_cxsf, r0
    ldr     r0, =_qemu_reloc_start
    msr     elr_hyp, r0
    eret
EOF
sed 's/ENTRY(_qemu_reloc_start)/ENTRY(_hyp_entry)/' "$SCRATCH/m3a_reloc_qemu.ld" > build/m3c1_hyp.ld

arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild \
  -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3c1-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3c1.macho\"" \
  -T build/m3c1_hyp.ld build/m3c1_hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3c1-reloc-qemu.elf

echo "=== 3. QEMU M3c.1 POSITIVE TEST (virt=on -> J2PE matches & starts, no N41AP panic) ==="
rm -f build/m3c1_fb.bin build/q_m3c1_norm.log
(
  sleep 3.0
  echo 'pmemsave 0x57E05000 0x200000 "build/m3c1_fb.bin"'
  echo "quit"
) | timeout 12 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3c1-reloc-qemu.elf -d int -D build/q_m3c1_norm.log >/dev/null 2>&1 || true

python3 - << 'PY'
import pathlib, struct, re
fb = pathlib.Path("build/m3c1_fb.bin").read_bytes()
bars = [
    ("Violet", 110, 0xFF8000FF), ("Coral", 210, 0xFFFF4500),
    ("Royal Blue", 275, 0xFF0055FF), ("Gold Yellow", 305, 0xFFFFD700),
    ("Hot Pink", 335, 0xFFFF0099), ("Turquoise", 365, 0xFF00CC99),
    ("Bright Mint", 395, 0xFF00FF88),
]
for name, y0, exp in bars:
    px = struct.unpack_from("<I", fb, y0 * 2160 + 270 * 4)[0]
    assert px == exp, f"{name} bar mismatch: {px:#010x} != {exp:#010x}"
for name, y0 in [("Orchid", 440), ("Crimson", 461), ("Chartreuse", 466), ("Sky Blue", 471)]:
    px = struct.unpack_from("<I", fb, y0 * 2160 + 270 * 4)[0]
    assert px == 0xFF000000, f"Unexpected {name} band at y={y0}: {px:#010x}"

iso = pathlib.Path("../xnu-4570.71.2/osfmk/console/iso_font.c").read_text()
vals = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]{2}", iso.split("{", 1)[1])]
glyphs = {c: tuple(vals[c*16:(c+1)*16]) for c in range(32, 127)}
inv = {}
for k, g in glyphs.items():
    inv[g] = chr(k)
    inv[tuple(int(f"{b:08b}"[::-1], 2) for b in g)] = chr(k)
rows = []
for row in range(25):
    y0 = 560 + row * 16
    line = []
    for col in range(67):
        x0 = col * 8
        pat = []
        for dy in range(16):
            bits = 0
            for dx in range(8):
                px = struct.unpack_from("<I", fb, (y0 + dy) * 2160 + (x0 + dx) * 4)[0]
                if (px & 0x00FFFFFF) > 0x00808080:
                    bits |= (1 << (7 - dx))
            pat.append(bits)
        t = tuple(pat)
        line.append(" " if t == (0,)*16 else ("_" if t == (0xFF,)*16 else inv.get(t, "?")))
    rows.append("".join(line).rstrip())

txt = "\n".join(rows)
print("  QEMU M3c.1 Console Tail:")
for r in rows[-7:]:
    if r: print("   ", r)

qlog = pathlib.Path("build/q_m3c1_norm.log").read_text(errors="replace")
u_cnt = qlog.count("Undefined Instruction")
d_cnt = qlog.count("Data Abort")
p_cnt = qlog.count("Prefetch Abort")
print(f"  QEMU exceptions: Undef={u_cnt}, PrefAbt={p_cnt}, DataAbt={d_cnt}")
assert u_cnt == 0 and p_cnt == 0 and d_cnt == 0
assert "Setting scheduler priority decay band limit 18" in txt, "Missing early kprintf preservation!"
assert "J2PE: probe matched" in txt
assert "J2PE: start begin" in txt
assert "J2PE: start end" in txt
assert "Unable to find driver" not in txt and "N41AP" not in txt
print("  M3c.1 POSITIVE QEMU TEST PASS!")
PY

echo "=== 4. NEGATIVE TEST: BREAK J2PE MATCH -> N41AP PANIC MUST RETURN ==="
python3 - "$XNU_WIN/iokit/KernelConfigTables.cpp" "$XNU_WSL/iokit/KernelConfigTables.cpp" << 'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text().replace("\r", "")
assert "ARM,Exynos3475" in src
pathlib.Path(sys.argv[2]).write_text(src.replace("ARM,Exynos3475", "ARM,NoSuchPlatform"))
PY
rm -f "$HOME/xnu-build/obj/mach.development.exynos3475" "$OBJ_DEV/iokit/DEVELOPMENT/KernelConfigTables.o"
cd "$XNU_WSL"
set +e
"$ROOT/src/tools/xnu-build.sh" all >"$M2/build/xnu_m3c1_neg_match.log" 2>&1
set -e
if [ ! -f "$HOME/xnu-build/obj/mach.development.exynos3475" ]; then
  tail -n 60 "$M2/build/xnu_m3c1_neg_match.log"
  exit 1
fi
cd "$M2"
cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/m3c1_neg_match.macho"
gen_expected "build/m3c1_neg_match.macho" "build/m3c1_neg_match_expected.h"
arm-none-eabi-gcc "${CFLAGS_BASE[@]}" -include build/m3c1_neg_match_expected.h -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld "${SRCS[@]}" -o build/m3c1-neg-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3c1-neg-loader-qemu44.elf build/m3c1-neg-loader-qemu44.bin
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild \
  -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3c1-neg-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3c1_neg_match.macho\"" \
  -T build/m3c1_hyp.ld build/m3c1_hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3c1-neg-qemu.elf

# Restore clean KernelConfigTables.cpp in WSL build dir!
tr -d '\r' < "$XNU_WIN/iokit/KernelConfigTables.cpp" > "$XNU_WSL/iokit/KernelConfigTables.cpp"

rm -f build/m3c1_neg_fb.bin build/q_m3c1_neg.log
(
  sleep 2.0
  echo 'pmemsave 0x57E05000 0x200000 "build/m3c1_neg_fb.bin"'
  echo "quit"
) | timeout 10 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3c1-neg-qemu.elf -d int -D build/q_m3c1_neg.log >/dev/null 2>&1 || true

python3 - << 'PY'
import pathlib, struct, re
fb = pathlib.Path("build/m3c1_neg_fb.bin").read_bytes()
orchid  = struct.unpack_from("<I", fb, 440 * 2160 + 270 * 4)[0]
crimson = struct.unpack_from("<I", fb, 461 * 2160 + 270 * 4)[0]
assert orchid == 0xFFCC66FF and crimson == 0xFFFF0033, f"Expected Orchid+Crimson, got {orchid:#010x}/{crimson:#010x}"

iso = pathlib.Path("../xnu-4570.71.2/osfmk/console/iso_font.c").read_text()
vals = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]{2}", iso.split("{", 1)[1])]
glyphs = {c: tuple(vals[c*16:(c+1)*16]) for c in range(32, 127)}
inv = {}
for k, g in glyphs.items():
    inv[g] = chr(k)
    inv[tuple(int(f"{b:08b}"[::-1], 2) for b in g)] = chr(k)
rows = []
for row in range(25):
    y0 = 560 + row * 16
    line = []
    for col in range(67):
        x0 = col * 8
        pat = []
        for dy in range(16):
            bits = 0
            for dx in range(8):
                px = struct.unpack_from("<I", fb, (y0 + dy) * 2160 + (x0 + dx) * 4)[0]
                if (px & 0x00FFFFFF) > 0x00808080:
                    bits |= (1 << (7 - dx))
            pat.append(bits)
        t = tuple(pat)
        line.append(" " if t == (0,)*16 else ("_" if t == (0xFF,)*16 else inv.get(t, "?")))
    rows.append("".join(line).rstrip())
txt = "\n".join(rows)
qlog = pathlib.Path("build/q_m3c1_neg.log").read_text(errors="replace")
print("  Negative test console tail:")
for r in rows[-8:]:
    if r: print("   ", r)
assert qlog.count("Undefined Instruction") >= 1
assert "J2PE:" not in txt
assert "Unable to find driver for this pla" in txt and "N41AP" in txt
print(f"  Negative test PASS: Orchid+Crimson lit, Undef={qlog.count('Undefined Instruction')}, N41AP panic returned!")
PY

echo "=== 5. PACKAGE boot-m3c1.img (NOT FLASHED, GATE ONLY) ==="
python3 - << 'PY'
import os, pathlib, struct, hashlib, sys
cand = [os.environ.get("BOOT_TEMPLATE", ""), "../m1/build/boot-m1.img", "../../backups/BOOT_m3b3_readback.img"]
tpl_p = next((pathlib.Path(c) for c in cand if c and pathlib.Path(c).exists()), None)
if tpl_p is None:
    print("SKIP packaging: no BOOT_TEMPLATE found")
    raise SystemExit(0)
tpl = tpl_p.read_bytes()
kbin = pathlib.Path("build/m3c1-loader.bin").read_bytes()
rbin = pathlib.Path("build/m3c1.macho").read_bytes()
hdr = bytearray(tpl[:2048])
old_k_sz, k_addr, old_r_sz, r_addr, s_size, s_addr, tags, page_sz, dt_size = struct.unpack_from("<9I", hdr, 8)
def align_p(n): return (n + page_sz - 1) & ~(page_sz - 1)
new_r_off = page_sz + align_p(len(kbin))
if new_r_off != 0xA000:
    sys.exit(f"FAIL: ramdisk offset would change to {new_r_off:#x} (expected 0xA000; loader={len(kbin)} B, page_sz={page_sz})")
old_k_end = page_sz + align_p(old_k_sz)
dt_blob = tpl[old_k_end + align_p(old_r_sz) : old_k_end + align_p(old_r_sz) + align_p(dt_size)]
struct.pack_into("<I", hdr, 8, len(kbin))
struct.pack_into("<I", hdr, 16, len(rbin))
k_pad = b"\x00" * (align_p(len(kbin)) - len(kbin))
r_pad = b"\x00" * (align_p(len(rbin)) - len(rbin))
out = bytes(hdr) + kbin + k_pad + rbin + r_pad + dt_blob
sha = hashlib.sha256(out).hexdigest()
pathlib.Path("build/boot-m3c1.img").write_bytes(out)
pathlib.Path("../../build/boot-m3c1.img").write_bytes(out)
print(f"  template: {tpl_p}")
print(f"  boot-m3c1.img: {len(out)} B, sha256={sha}")
ref_p = pathlib.Path("../../backups/BOOT_m3b3_readback.img")
if ref_p.exists():
    ref = ref_p.read_bytes()
    comb = out + ref[len(out):]
    print(f"  expected_full (over mmcblk0p10 tail): {hashlib.sha256(comb).hexdigest()}")
PY
