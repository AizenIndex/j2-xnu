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
  "iokit/Kernel/IOPMrootDomain.cpp"
  "iokit/Kernel/IOLib.cpp"
  "iokit/Kernel/IOService.cpp"
)
TRACE_C_FILES=(
  "osfmk/prng/random.c"
  "osfmk/arm/rtclock.c"
)

if [ "${EXPORT_PATCHES:-0}" = "1" ]; then
  echo "=== 0. EXPORT INCREMENTAL TRACE PATCH 0022 (LF) ==="
  (cd "$XNU_WIN" && git diff HEAD --relative -- \
    "iokit/Kernel/IOPlatformExpert.cpp" \
    "iokit/Kernel/IOPMrootDomain.cpp" \
    "iokit/Kernel/IOLib.cpp" \
    "iokit/Kernel/IOService.cpp" \
    "osfmk/prng/random.c" \
    "osfmk/arm/rtclock.c") > "$ROOT/patches/0022-instrument-platform-start.patch"
fi

if [ ! -d "$XNU_WSL" ]; then
  "$ROOT/src/tools/sync_xnu_wsl.sh"
fi

echo "=== 1. BUILD XNU M3B_CANARY=4 + M3c.1b J2PE-TRACE (m3c1b) ==="
for f in "${CANARY_FILES[@]}" "${CONSOLE_FILES[@]}"; do
  { echo "#define M3B_CANARY 4"; tr -d '\r' < "$XNU_WIN/$f"; } > "$XNU_WSL/$f"
done
for f in "${IOKIT_FILES[@]}" "${TRACE_C_FILES[@]}"; do
  tr -d '\r' < "$XNU_WIN/$f" > "$XNU_WSL/$f"
done

OBJ_DEV="$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475"
mkdir -p "$M2/build" "$ROOT/build"
rm -f "$HOME/xnu-build/obj/mach.development.exynos3475" \
  "$OBJ_DEV/mach.development.exynos3475" \
  "$OBJ_DEV/osfmk/DEVELOPMENT/"{start.o,locore.o,arm_init.o,machine_routines.o,debug.o,model_dep.o,video_scroll.o,video_console.o,random.o,rtclock.o} \
  "$OBJ_DEV/pexpert/DEVELOPMENT/"{pe_init.o,pe_kprintf.o} \
  "$OBJ_DEV/iokit/DEVELOPMENT/"{KernelConfigTables.o,IOPlatformExpert.o,IOPMrootDomain.o,IOLib.o,IOService.o}

cd "$XNU_WSL"
"$ROOT/src/tools/xnu-build.sh" build >"$M2/build/xnu_m3c1b.log" 2>&1
if [ ! -f "$HOME/xnu-build/obj/mach.development.exynos3475" ]; then
  echo "XNU BUILD FAILED: missing mach.development.exynos3475"
  tail -n 60 "$M2/build/xnu_m3c1b.log"
  exit 1
fi
echo "XNU build exited 0 cleanly"

llvm-objdump -d "$OBJ_DEV/osfmk/DEVELOPMENT/start.o" > "$M2/build/m3c1b_start.disasm"
ldrd_cnt=$(cut -d: -f2- "$M2/build/m3c1b_start.disasm" | grep -cE '\bldrd|\bstrd' || true)
echo "start.o (m3c1b) ldrd/strd count: $ldrd_cnt"
[ "$ldrd_cnt" -eq 0 ] || exit 1

cd "$M2"
cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/m3c1b.macho"
echo "m3c1b.macho size=$(stat -c%s build/m3c1b.macho) sha256=$(sha256sum build/m3c1b.macho | awk '{print $1}')"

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

echo "=== 2. GENERATE m3c1b_expected.h + BUILD LOADER ==="
gen_expected "build/m3c1b.macho" "build/m3c1b_expected.h"

CFLAGS_BASE=(-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror "-ffile-prefix-map=$ROOT=j2" -DM3A_JUMP=1 -DM3A_USE_EXPECTED=1 -DM3B_SERIAL_ZERO=1 -DM3B4_SPLIT_VIDEO=1 -I. -I../m1)
SRCS=(m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c)

arm-none-eabi-gcc "${CFLAGS_BASE[@]}" -include build/m3c1b_expected.h -nostdlib -T ../m1/m1_linker.ld "${SRCS[@]}" -o build/m3c1b-loader.elf -lgcc
arm-none-eabi-gcc "${CFLAGS_BASE[@]}" -include build/m3c1b_expected.h -nostdlib -Wl,-q -T ../m1/m1_linker.ld "${SRCS[@]}" -o build/m3c1b-loader.check.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3c1b-loader.elf build/m3c1b-loader.bin

python3 - << 'PY'
import re, subprocess, sys, pathlib
sec_out = subprocess.check_output(["arm-none-eabi-readelf", "-S", "-W", "build/m3c1b-loader.elf"]).decode()
for line in sec_out.splitlines():
    m = re.search(r"\[\s*\d+\]\s+(\S+)\s+\S+\s+[0-9a-f]+\s+[0-9a-f]+\s+([0-9a-f]+)", line)
    if m and m.group(1).startswith(".data") and int(m.group(2), 16) != 0:
        sys.exit(f"FAIL: non-empty {m.group(1)}")
qrel = subprocess.check_output(["arm-none-eabi-readelf", "-r", "-W", "build/m3c1b-loader.check.elf"]).decode()
cur_sec = None
for line in qrel.splitlines():
    m = re.match(r"Relocation section '([^']+)'", line)
    if m: cur_sec = m.group(1); continue
    if "R_ARM_ABS32" in line and cur_sec != ".rel.got":
        sys.exit(f"FAIL: R_ARM_ABS32 in {cur_sec}: {line}")
sz = pathlib.Path("build/m3c1b-loader.bin").stat().st_size
max_k_area = 19 * 2048  # 0x9800 = 38,912 B -> 0xA000 ramdisk offset
if sz > max_k_area:
    sys.exit(f"FAIL: Loader {sz} B exceeds {max_k_area} B (19x2048); ramdisk offset would shift past 0xA000!")
headroom = max_k_area - sz
print(f"AUDIT PASS: m3c1b-loader.bin {sz} B (<= {max_k_area}, headroom {headroom} B before 0xA000), ZERO .data, ZERO R_ARM_ABS32 outside .got")
PY
echo "m3c1b-loader.bin sha256=$(sha256sum build/m3c1b-loader.bin | awk '{print $1}')"

arm-none-eabi-gcc "${CFLAGS_BASE[@]}" -include build/m3c1b_expected.h -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld "${SRCS[@]}" -o build/m3c1b-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3c1b-loader-qemu44.elf build/m3c1b-loader-qemu44.bin

cat > build/m3c1b_hyp_drop.S << 'EOF'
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
sed 's/ENTRY(_qemu_reloc_start)/ENTRY(_hyp_entry)/' "$SCRATCH/m3a_reloc_qemu.ld" > build/m3c1b_hyp.ld

arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild \
  -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3c1b-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3c1b.macho\"" \
  -T build/m3c1b_hyp.ld build/m3c1b_hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3c1b-reloc-qemu.elf

echo "=== 3. QEMU M3c.1b VERIFY (virt=on -> J2PE-TRACE lines appear) ==="
rm -f build/m3c1b_fb.bin build/q_m3c1b_norm.log build/q_m3c1b_serial.log
(
  sleep 3.0
  echo 'pmemsave 0x57E05000 0x200000 "build/m3c1b_fb.bin"'
  echo "quit"
) | timeout 12 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial file:build/q_m3c1b_serial.log -kernel build/m3c1b-reloc-qemu.elf -d int -D build/q_m3c1b_norm.log >/dev/null 2>&1 || true

python3 - << 'PY'
import pathlib, struct, re
fb = pathlib.Path("build/m3c1b_fb.bin").read_bytes()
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
inv = {tuple(int(f"{b:08b}"[::-1], 2) for b in vals[c*16:(c+1)*16]): chr(c) for c in range(32, 127)}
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
print("  QEMU M3c.1b FB Console (all non-empty rows):")
for idx, r in enumerate(rows):
    if r: print(f"    [{idx:2d}] {r}")

qlog = pathlib.Path("build/q_m3c1b_norm.log").read_text(errors="replace")
u_cnt = qlog.count("Undefined Instruction")
d_cnt = qlog.count("Data Abort")
p_cnt = qlog.count("Prefetch Abort")
print(f"  QEMU exceptions: Undef={u_cnt}, PrefAbt={p_cnt}, DataAbt={d_cnt}")
assert u_cnt == 0 and p_cnt == 0 and d_cnt == 0
for req in [
    "J2PE-TRACE: <IOPMrootDomain::start",
    "J2PE-TRACE: <PMInstantiatePowerDomains",
    "J2PE-TRACE: >configure",
    "J2PE-TRACE: >processTopLevel",
    "J2PE-TRACE: >createNubs(cpus)",
    "J2PE-TRACE: >createNubs(root)",
    "J2PE-TRACE: <processTopLevel",
    "J2PE-TRACE: <configure=1",
    "J2PE-TRACE: <IODTPE::start=1",
    "J2PE: start end",
]:
    assert req in txt, f"Missing FB trace: {req}"
assert "Unable to find driver" not in txt and "N41AP" not in txt
print("  M3c.1b QEMU TEST PASS!")
PY

echo "=== 4. PACKAGE boot-m3c1b.img ONLY ==="
python3 - << 'PY'
import os, pathlib, struct, hashlib, sys
cand = [os.environ.get("BOOT_TEMPLATE", ""), "../m1/build/boot-m1.img", "../../backups/BOOT_m3c1_readback.img"]
tpl_p = next((pathlib.Path(c) for c in cand if c and pathlib.Path(c).exists()), None)
if tpl_p is None:
    sys.exit("FAIL: no BOOT_TEMPLATE found")
tpl = tpl_p.read_bytes()
kbin = pathlib.Path("build/m3c1b-loader.bin").read_bytes()
rbin = pathlib.Path("build/m3c1b.macho").read_bytes()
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
if not (8840000 <= len(out) <= 8930000):
    sys.exit(f"FAIL: image size {len(out)} B outside gate range [8840000, 8930000]")
sha = hashlib.sha256(out).hexdigest()
pathlib.Path("build/boot-m3c1b.img").write_bytes(out)
pathlib.Path("../../build/boot-m3c1b.img").write_bytes(out)
print(f"  template: {tpl_p}")
print(f"  boot-m3c1b.img: {len(out)} B, sha256={sha}")
ref_p = pathlib.Path("../../backups/BOOT_m3c1_readback.img")
if not ref_p.exists():
    sys.exit("FAIL: missing ../../backups/BOOT_m3c1_readback.img")
ref = ref_p.read_bytes()
comb = out + ref[len(out):]
print(f"  expected_full (over BOOT_m3c1_readback.img tail): {hashlib.sha256(comb).hexdigest()}")
PY
