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
XNU_KERN="${XNU_WSL_ROOT:-$HOME/xnu-build}/obj/mach.development.exynos3475"

mkdir -p "$M2/build"
cd "$M2"

echo "=== 1. HOST TESTS (Apple device_tree.c + m2_macho_load on real XNU kernel) ==="
gcc -Wall -Wextra -Wno-unused-parameter -O2 -I"$SHIMS" -I"$XNU_PE" -I. \
  m2_apple_dt.c m2_macho.c "$XNU_PE/gen/device_tree.c" test_m2_host.c \
  -o build/test_m2_host
./build/test_m2_host build/m2-stub.macho
./build/test_m2_host "$XNU_KERN"

echo "=== 2. BUILD M3a LOADER BINARY (M3A_USE_EXPECTED=1, M3A_JUMP=0) ==="
CFLAGS="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -DM3A_USE_EXPECTED=1 -DM3A_JUMP=0 -I. -I../m1"
SRCS="m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c"
arm-none-eabi-gcc $CFLAGS -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/m3a.elf -lgcc
arm-none-eabi-gcc $CFLAGS -nostdlib -Wl,-q -T ../m1/m1_linker.ld $SRCS -o build/m3a.check.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3a.elf build/m3a.bin
arm-none-eabi-objdump -d build/m3a.elf > build/m3a.disasm
arm-none-eabi-readelf -S -r build/m3a.elf > build/m3a.readelf

echo "m3a.bin size: $(wc -c < build/m3a.bin) bytes"

echo "=== 3. BUILD CHECK: STATIC POINTER / RELOCATION AUDIT (m3a, m2, m1b) ==="
python3 - << 'PY'
import pathlib, re, subprocess, sys

def audit_elf(elf_path, check_elf=None):
    sec_out = subprocess.check_output(["arm-none-eabi-readelf", "-S", "-W", elf_path]).decode()
    print(f"--- Auditing {elf_path} ---")
    for line in sec_out.splitlines():
        m = re.search(r"\[\s*\d+\]\s+(\S+)\s+\S+\s+([0-9a-f]+)\s+[0-9a-f]+\s+([0-9a-f]+)", line)
        if m:
            name, addr, sz_hex = m.group(1), int(m.group(2), 16), int(m.group(3), 16)
            if name.startswith(".data") and sz_hex != 0:
                print(f"FAIL: {elf_path} has non-empty {name} ({sz_hex} B) — unrelocated data risk!")
                sys.exit(1)
            if name in (".text", ".data", ".got", ".bss"):
                print(f"  {name:8s}: addr=0x{addr:08X} size=0x{sz_hex:X}")
    rel_out = subprocess.check_output(["arm-none-eabi-readelf", "-r", "-W", elf_path]).decode()
    if "There are no relocations" not in rel_out:
        print(f"FAIL: {elf_path} has dynamic/unresolved relocations!\n{rel_out}")
        sys.exit(1)
    if check_elf:
        qrel = subprocess.check_output(["arm-none-eabi-readelf", "-r", "-W", check_elf]).decode()
        cur_sec = None
        bad_abs = []
        for line in qrel.splitlines():
            m = re.match(r"Relocation section '([^']+)'", line)
            if m:
                cur_sec = m.group(1)
                continue
            if "R_ARM_ABS32" in line:
                if cur_sec not in (".rel.got", ".rel.debug_info", ".rel.debug_line", ".rel.debug_aranges"):
                    bad_abs.append((cur_sec, line.strip()))
        if bad_abs:
            print(f"FAIL: {check_elf} has R_ARM_ABS32 outside .got: {bad_abs[:5]}")
            sys.exit(1)
        print(f"  PASS: {check_elf} has ZERO R_ARM_ABS32 outside .got!")

audit_elf("build/m3a.elf", "build/m3a.check.elf")
if pathlib.Path("build/m2.elf").exists():
    audit_elf("build/m2.elf")
if pathlib.Path("../m1/build/m1b.elf").exists():
    audit_elf("../m1/build/m1b.elf")
if pathlib.Path("../m1/build/m1.elf").exists():
    audit_elf("../m1/build/m1.elf")
PY

python3 - << 'PY'
import pathlib, re
dis = pathlib.Path("build/m3a.disasm").read_text().splitlines()
insns = [l for l in dis if re.match(r"^\s+[0-9a-f]+:\s+[0-9a-f]{8}\s+", l)]
halfs = [l for l in dis if re.match(r"^\s+[0-9a-f]+:\s+[0-9a-f]{4}\s+", l)]
print(f"m3a.disasm ARM insns: {len(insns)}, halfword/Thumb: {len(halfs)}")
assert len(halfs) == 0, f"Thumb insns found: {halfs[:5]}"
PY

echo "=== 4. RELOCATED QEMU TEST (load_addr=0x20008000 != link_addr=0x00000000) ==="
run_reloc_qemu() {
  local bin_path="$1"
  local tag="$2"
  arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
    -Wa,-I"$M2/build" -DRELOC_LOADER_BIN="\"$bin_path\"" \
    -T "$SCRATCH/m3a_reloc_qemu.ld" "$SCRATCH/m3a_reloc_qemu.S" -o "build/m3a-reloc-${tag}.elf"
  rm -f "build/reloc_${tag}_fb.bin" "build/reloc_${tag}_int.log"
  (
    sleep 3.0
    echo "pmemsave 0x57E05000 0x200000 build/reloc_${tag}_fb.bin"
    echo "quit"
  ) | qemu-system-arm -M virt -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none \
        -d int -D "build/reloc_${tag}_int.log" -kernel "build/m3a-reloc-${tag}.elf" >/dev/null 2>&1 || true
}

if [ -f build/m3a_old_buggy.bin ]; then
  run_reloc_qemu "$M2/build/m3a_old_buggy.bin" "old"
  python3 - << 'PY'
import pathlib, struct
int_log = pathlib.Path("build/reloc_old_int.log").read_text()
fb = pathlib.Path("build/reloc_old_fb.bin").read_bytes()
panic_px = sum(1 for i in range(0, 2160*100, 4) if struct.unpack_from("<I", fb, i)[0] == 0xFF7A0808)
print("OLD m3a_old_buggy.bin reloc QEMU check:")
for line in int_log.splitlines()[:10]:
    print(" ", line)
print(f"  FB COL_PANIC_BG (0xFF7A0808) top pixels: {panic_px}")
assert "DFAR 0x2b97" in int_log and panic_px > 1000, "Relocated QEMU did NOT reproduce DFAR=0x2b97 panic!"
print("  VERIFIED: Old buggy build reproduces exact DFAR=0x2B97 Data Abort in relocated QEMU!")
PY
fi

run_reloc_qemu "$M2/build/m3a.bin" "fixed"
python3 - << 'PY'
import pathlib, struct, re

fb = pathlib.Path("build/reloc_fixed_fb.bin").read_bytes()
int_log = pathlib.Path("build/reloc_fixed_int.log").read_text().strip()
print(f"FIXED m3a.bin reloc QEMU Taking exception count={int_log.count('Taking exception')} (expect 0)")
assert "Taking exception" not in int_log, f"Unexpected exceptions in fixed m3a: {int_log}"

# Verify Stage markers 1..10
expected_cols = [
    0xFFFFFFFF, 0xFFFFFF00, 0xFFFF8000, 0xFF00FFFF, 0xFF00FF00,
    0xFF3399FF, 0xFFFF00FF, 0xFF00FFB0, 0xFFA0FF20, 0xFFFF2070,
]
for i, col in enumerate(expected_cols):
    x = 6 + i * 20 + 8
    y = 4 + 8
    got = struct.unpack_from("<I", fb, y * 2160 + x * 4)[0]
    assert got == col, f"Stage {i+1} color mismatch: got {got:#010x}, exp {col:#010x}"
print("  Stage markers 1..10: ALL PRESENT & EXACT COLOR MATCH")

panic_px = sum(1 for i in range(0, 2160*960, 4) if struct.unpack_from("<I", fb, i)[0] == 0xFF7A0808)
assert panic_px == 0, f"Unexpected panic pixels: {panic_px}"

# Decode framebuffer 8x8 glyphs (scale=2, origin_x=8, origin_y=26, line_h=18, cols=32) using m1_console.c font!
src = pathlib.Path("../m1/m1_console.c").read_text()
glyphs = {}
for m in re.finditer(r"case '((?:\\.|[^'])+)':\s*return\s*0x([0-9A-Fa-f]+)ULL;", src):
    ch_lit, val = m.group(1), int(m.group(2), 16)
    ch = bytes(ch_lit, "utf-8").decode("unicode_escape")
    glyphs[val] = ch

print("  Decoded screen text from relocated QEMU FB (0x57E05000):")
decoded_lines = []
for row in range(51):
    y0 = 26 + row * 18
    line = []
    for col in range(32):
        x0 = 8 + col * 16
        bits = 0
        for r in range(8):
            py = y0 + r * 2
            for c in range(8):
                px_x = x0 + c * 2
                pix = struct.unpack_from("<I", fb, py * 2160 + px_x * 4)[0]
                if pix not in (0xFF0A0E14, 0xFF283848):
                    bits |= (1 << ((7 - r) * 8 + (7 - c)))
        line.append(glyphs.get(bits, "?"))
    s = "".join(line).rstrip()
    if s:
        decoded_lines.append(s)
        print(f"    [{row:02d}] {s}")

full_txt = "\n".join(decoded_lines)
assert "CRC 5/5 PASS" in full_txt and "M3a PASS - NOT JUMPING" in full_txt, "Missing PASS lines on FB!"
assert full_txt.count("MATCH") == 5, f"Expected 5 MATCH lines, got {full_txt.count('MATCH')}"
print("  VERIFIED: Relocated QEMU FB decoded all 5 MATCH + CRC 5/5 PASS + M3a PASS - NOT JUMPING!")
PY

echo "=== 5. PACKAGE boot-m3a.img & COMPUTE CHECKSUMS ==="
python3 - << 'PY'
import pathlib, struct, hashlib

import os
tpl_p = pathlib.Path(os.environ.get("BOOT_TEMPLATE", "../m1/build/boot-m1.img"))
if not tpl_p.exists():
    print(f"SKIP packaging: missing {tpl_p} (set BOOT_TEMPLATE or build M1 first)")
    raise SystemExit(0)
tpl = tpl_p.read_bytes()
kbin = pathlib.Path("build/m3a.bin").read_bytes()
rbin = pathlib.Path(os.environ.get("XNU_WSL_ROOT", os.path.expanduser("~/xnu-build")) + "/obj/mach.development.exynos3475").read_bytes()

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
pathlib.Path("build/boot-m3a.img").write_bytes(out)

part_sz = 13631488
assert len(out) <= part_sz
headroom = part_sz - len(out)

ref_p = pathlib.Path("../../backups/BOOT_m3a_readback.img")
comb = out + ref_p.read_bytes()[len(out):] if ref_p.exists() else None

m2a_hdr = pathlib.Path("build/boot-m2a.img").read_bytes()[:2048]
hdiffs = [i for i in range(2048) if out[i] != m2a_hdr[i]]
print(f"Header diffs vs boot-m2a.img: {hdiffs}")
print(f"m3a.bin:        {len(kbin):8d} B  sha256={hashlib.sha256(kbin).hexdigest()}")
print(f"mach.dev.ex3475:{len(rbin):8d} B  sha256={hashlib.sha256(rbin).hexdigest()}")
print(f"boot-m3a.img:   {len(out):8d} B  sha256={hashlib.sha256(out).hexdigest()}")
print(f"BOOT partition: {part_sz:8d} B  headroom={headroom} B ({headroom/1024/1024:.2f} MiB)")
if comb is not None:
    print(f"expected_full (over BOOT_m3a_readback.img): {hashlib.sha256(comb).hexdigest()}")
PY
