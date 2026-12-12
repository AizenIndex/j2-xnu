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
)

if [ "${EXPORT_PATCHES:-0}" = "1" ]; then
  echo "=== 0. EXPORT PATCHES 0017 & 0018 (LF) ==="
  UPSTREAM_REF=$(git -C "$ROOT" rev-list --max-parents=0 HEAD | head -n1)
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- "${CANARY_FILES[@]}") > "$ROOT/patches/0017-arm-start-m3b-fb-canaries.patch"
  (cd "$XNU_WIN" && git diff "$UPSTREAM_REF" --relative -- "${CONSOLE_FILES[@]}") > "$ROOT/patches/0018-m3b4-console-and-savepanic-guard.patch"
fi

if [ ! -d "$XNU_WSL" ]; then
  "$ROOT/src/tools/sync_xnu_wsl.sh"
fi

echo "=== 1. BUILD XNU M3B_CANARY=4 (m3b4) ==="
for f in "${CANARY_FILES[@]}"; do
  { echo "#define M3B_CANARY 4"; tr -d '\r' < "$XNU_WIN/$f"; } > "$XNU_WSL/$f"
done
for f in "${CONSOLE_FILES[@]}"; do
  { echo "#define M3B_CANARY 4"; tr -d '\r' < "$XNU_WIN/$f"; } > "$XNU_WSL/$f"
done

OBJ_DEV="$HOME/xnu-build/obj/DEVELOPMENT_ARM_EXYNOS3475"
mkdir -p "$M2/build"
rm -f "$HOME/xnu-build/obj/mach.development.exynos3475" \
  "$OBJ_DEV/osfmk/DEVELOPMENT/"{start.o,locore.o,arm_init.o,machine_routines.o,debug.o,model_dep.o,video_scroll.o} \
  "$OBJ_DEV/pexpert/DEVELOPMENT/"{pe_init.o,pe_kprintf.o}

cd "$XNU_WSL"
set +e
"$ROOT/src/tools/xnu-build.sh" all >"$M2/build/xnu_m3b4.log" 2>&1
set -e
if [ ! -f "$HOME/xnu-build/obj/mach.development.exynos3475" ]; then
  echo "XNU link failed:"
  tail -n 60 "$M2/build/xnu_m3b4.log"
  exit 1
fi

llvm-objdump -d "$OBJ_DEV/osfmk/DEVELOPMENT/start.o" > "$M2/build/m3b4_start.disasm"
ldrd_cnt=$(cut -d: -f2- "$M2/build/m3b4_start.disasm" | grep -cE '\bldrd|\bstrd' || true)
echo "start.o (m3b4) ldrd/strd count: $ldrd_cnt"
[ "$ldrd_cnt" -eq 0 ] || exit 1

cd "$M2"
cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/m3b4.macho"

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

echo "=== 2. GENERATE m3b4_expected.h + BUILD LOADER ==="
gen_expected "build/m3b4.macho" "build/m3b4_expected.h"

CFLAGS_BASE="-mcpu=cortex-a7 -marm -msoft-float -mno-unaligned-access -fPIC -msingle-pic-base -mpic-register=r9 -mpic-data-is-text-relative -ffreestanding -fno-builtin -fno-jump-tables -Os -Wall -Wextra -Werror -DM3A_JUMP=1 -DM3A_USE_EXPECTED=1 -DM3B_SERIAL_ZERO=1 -DM3B4_SPLIT_VIDEO=1 -I. -I../m1"
SRCS="m2_start.S m2_main.c m2_macho.c m2_apple_dt.c ../m1/m1_fmt.c ../m1/m1_console.c"

arm-none-eabi-gcc $CFLAGS_BASE -include build/m3b4_expected.h -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b4-loader.elf -lgcc
arm-none-eabi-gcc $CFLAGS_BASE -include build/m3b4_expected.h -nostdlib -Wl,-q -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b4-loader.check.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3b-m3b4-loader.elf build/m3b-m3b4-loader.bin

python3 - << 'PY'
import re, subprocess, sys, pathlib
sec_out = subprocess.check_output(["arm-none-eabi-readelf", "-S", "-W", "build/m3b-m3b4-loader.elf"]).decode()
for line in sec_out.splitlines():
    m = re.search(r"\[\s*\d+\]\s+(\S+)\s+\S+\s+[0-9a-f]+\s+[0-9a-f]+\s+([0-9a-f]+)", line)
    if m and m.group(1).startswith(".data") and int(m.group(2), 16) != 0:
        sys.exit(f"FAIL: non-empty {m.group(1)}")
qrel = subprocess.check_output(["arm-none-eabi-readelf", "-r", "-W", "build/m3b-m3b4-loader.check.elf"]).decode()
cur_sec = None
for line in qrel.splitlines():
    m = re.match(r"Relocation section '([^']+)'", line)
    if m: cur_sec = m.group(1); continue
    if "R_ARM_ABS32" in line and cur_sec != ".rel.got":
        sys.exit(f"FAIL: R_ARM_ABS32 in {cur_sec}: {line}")
sz = pathlib.Path("build/m3b-m3b4-loader.bin").stat().st_size
max_k_area = 19 * 2048  # 0x9800 = 38,912 B so page_sz (2048) + k_area == ramdisk offset 0xA000
if sz > max_k_area:
    sys.exit(f"FAIL: Loader {sz} B exceeds {max_k_area} B (19x2048); ramdisk offset would shift past 0xA000!")
headroom = max_k_area - sz
print(f"AUDIT PASS: m3b-m3b4-loader.bin {sz} B (<= {max_k_area}, headroom {headroom} B before 0xA000), ZERO .data, ZERO R_ARM_ABS32 outside .got")
PY
echo "m3b-m3b4-loader.bin sha256=$(sha256sum build/m3b-m3b4-loader.bin | awk '{print $1}')"

arm-none-eabi-gcc $CFLAGS_BASE -include build/m3b4_expected.h -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b4-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3b-m3b4-loader-qemu44.elf build/m3b-m3b4-loader-qemu44.bin

cat > build/m3b4_hyp_drop.S << 'EOF'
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
sed 's/ENTRY(_qemu_reloc_start)/ENTRY(_hyp_entry)/' "$SCRATCH/m3a_reloc_qemu.ld" > build/m3b4_hyp.ld

echo "=== 3. RELOCATED QEMU NORMAL TEST (m3b4, virt=on PFR1[15:12]=1) ==="
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b4-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b4.macho\"" \
  -T build/m3b4_hyp.ld build/m3b4_hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b4-reloc-qemu.elf

rm -f build/m3b4_fb.bin build/m3b4_wdt.bin build/m3b4_bc.bin build/q_m3b4_norm.log
(
  sleep 2.2
  echo 'pmemsave 0x581C0000 0x100 "build/m3b4_wdt.bin"'
  echo 'pmemsave 0x58200000 0x40 "build/m3b4_bc.bin"'
  echo 'pmemsave 0x57E05000 0x200000 "build/m3b4_fb.bin"'
  echo "quit"
) | timeout 12 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b4-reloc-qemu.elf -d int -D build/q_m3b4_norm.log >/dev/null 2>&1 || true

python3 - "$XNU_WIN/osfmk/console/iso_font.c" << 'PY'
import pathlib, re, struct, sys

# Parse iso_font glyphs (16 bytes per char) from XNU source to OCR rows y=560..959!
font_txt = pathlib.Path(sys.argv[1]).read_text(errors="replace")
raw_bytes = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]{2}", font_txt)]
assert len(raw_bytes) >= 256 * 16, f"Expected 4096 font bytes, got {len(raw_bytes)}"
glyphs = {}
for ch in range(32, 127):
    pat = tuple(raw_bytes[ch*16 : ch*16 + 16])
    glyphs[pat] = chr(ch)

def decode_cells(fb):
    vals = []
    for row in range(3):
        y_mid = 485 + row * 17 + 7
        v = 0
        for bit in range(31, -1, -1):
            x_mid = 14 + (31 - bit) * 16 + 7
            px = struct.unpack_from("<I", fb, y_mid * 2160 + x_mid * 4)[0]
            v = (v << 1) | (1 if px in (0xFFFF2244, 0xFFCCFF00, 0xFF00EEFF) else 0)
        vals.append(v)
    return vals, (
        struct.unpack_from("<I", fb, 537 * 2160 + 80 * 4)[0],
        struct.unpack_from("<I", fb, 537 * 2160 + 250 * 4)[0],
        struct.unpack_from("<I", fb, 537 * 2160 + 420 * 4)[0],
    )

wdt = pathlib.Path("build/m3b4_wdt.bin").read_bytes()
wtcon, wtdat, wtcnt, wtclrint = struct.unpack_from("<4I", wdt, 0)
print(f"  WDT: WTCON={wtcon:#010x}, WTCLRINT={wtclrint}")
assert wtcon == 0x8000 and wtclrint == 1

bc = pathlib.Path("build/m3b4_bc.bin").read_bytes()
magic, lstage, bcnt, saved_wtcon = struct.unpack_from("<4I", bc, 0)
print(f"  BC : magic={magic:#010x}, stage={lstage}, count={bcnt}, saved_wtcon={saved_wtcon:#010x}")
assert magic == 0x4A324243 and lstage == 5 and bcnt == 1 and saved_wtcon == 0x8025

fb = pathlib.Path("build/m3b4_fb.bin").read_bytes()
bars = [
    ("Canary 1 Violet (MMU OFF)",        100, 160, 0xFF8000FF),
    ("Canary 2 Coral (MMU ON)",          200, 260, 0xFFFF4500),
    ("Canary (a) Royal Blue",            270, 290, 0xFF0055FF),
    ("Canary (b) Gold Yellow",           300, 320, 0xFFFFD700),
    ("Canary (c) Hot Pink",              330, 350, 0xFFFF0099),
    ("Canary (d) Turquoise",             360, 380, 0xFF00CC99),
    ("Canary (e) Bright Mint",           390, 410, 0xFF00FF88),
    ("Exc Debugger/Panic Orchid",        435, 450, 0xFFCC66FF),
    ("Exc fleh_undef Crimson",           460, 465, 0xFFFF0033),
    ("Exc fleh_prefabt Chartreuse",      465, 470, 0xFFAAFF00),
    ("Exc fleh_dataabt Sky Blue",        470, 475, 0xFF0099FF),
]
for name, y0, y1, col in bars:
    t = (y1 - y0) * 540
    h = sum(1 for y in range(y0, y1) for p in struct.unpack_from("<540I", fb, y * 2160) if p == col)
    print(f"  {name:34s}: {h:5d}/{t:5d} px")
    if "Chartreuse" in name or "Sky Blue" in name:
        assert h == 0, f"Unexpected {name}={h}"
    else:
        assert h == t, f"Incomplete {name}={h}/{t}"

cell_1 = sum(1 for y in range(485, 533) for p in struct.unpack_from("<540I", fb, y * 2160) if p == 0xFFFF2244)
cell_0 = sum(1 for y in range(485, 533) for p in struct.unpack_from("<540I", fb, y * 2160) if p in (0xFF343E4A, 0xFF1A2028))
vals, markers = decode_cells(fb)
print(f"  Binary cells: red_1_px={cell_1}, slate_0_px={cell_0}, LR={vals[0]:#010x} DFAR={vals[1]:#010x} SPSR={vals[2]:#010x}")
print(f"  Cell markers (L/M/R): {[hex(x) for x in markers]}")
assert markers == (0xFFFF2244, 0xFF202020, 0xFF202020)

text_fg = sum(1 for y in range(560, 960) for p in struct.unpack_from("<540I", fb, y * 2160) if p != 0)
print(f"  Console region (y=560..959): fg_px={text_fg}")
assert text_fg > 500

# OCR text lines from 25x67 grid starting at y=560
ocr_lines = []
for r in range(25):
    chars = []
    for c in range(67):
        pat = []
        for dy in range(16):
            row_px = struct.unpack_from("<8I", fb, (560 + r * 16 + dy) * 2160 + (c * 8) * 4)
            byte = 0
            for dx in range(8):
                if row_px[dx] != 0:
                    byte |= (1 << dx)
            pat.append(byte)
        chars.append(glyphs.get(tuple(pat), " "))
    line = "".join(chars).rstrip()
    if line:
        ocr_lines.append((r, line))
print("  OCR Console Text (y=560..959):")
for r, line in ocr_lines:
    print(f"    [{r:02d}] {line}")
joined = "\n".join(l for _, l in ocr_lines)
assert "N41AP" in joined and "zalloc" in joined and "panic.apple.com" in joined, "Missing expected console text!"

qlog = pathlib.Path("build/q_m3b4_norm.log").read_text(errors="replace")
dabts = sum(1 for l in qlog.splitlines() if "Data Abort" in l)
undefs = sum(1 for l in qlog.splitlines() if "Undefined Instruction" in l)
print(f"  QEMU -d int (virt=on): Undef={undefs}, DataAbort={dabts}")
assert dabts == 0
PY

echo "=== 3b. EARLY RSP CAPTURE FOR 'M3b.4 console up' (before scroll) ==="
KBOOT_ADDR=$(llvm-nm build/m3b4.macho | awk '$3=="_kernel_bootstrap"{print $1}')
FBVA_ADDR=$(llvm-nm build/m3b4.macho | awk '$3=="_m3b_fb_va"{print $1}')
echo "  _kernel_bootstrap = 0x$KBOOT_ADDR, _m3b_fb_va = 0x$FBVA_ADDR"
python3 - "$KBOOT_ADDR" "$XNU_WIN/osfmk/console/iso_font.c" "$FBVA_ADDR" << 'PY'
import pathlib, re, socket, struct, subprocess, sys, time

addr = sys.argv[1].lstrip("0") or "0"
font_txt = pathlib.Path(sys.argv[2]).read_text(errors="replace")
raw_bytes = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]{2}", font_txt)]
glyphs = {tuple(raw_bytes[ch*16 : ch*16 + 16]): chr(ch) for ch in range(32, 127)}

p = subprocess.Popen(
    ["qemu-system-arm", "-M", "virt,virtualization=on", "-cpu", "cortex-a7", "-m", "512",
     "-nographic", "-monitor", "none", "-serial", "none",
     "-kernel", "build/m3b4-reloc-qemu.elf", "-S", "-gdb", "tcp::24567"],
    stdout=subprocess.DEVNULL, stderr=subprocess.PIPE
)
try:
    s = None
    for _ in range(50):
        if p.poll() is not None:
            sys.exit(f"QEMU exited early: {p.stderr.read().decode(errors='replace')}")
        try:
            s = socket.create_connection(("127.0.0.1", 24567), timeout=10)
            break
        except OSError:
            time.sleep(0.1)
    assert s is not None
    def pkt(cmd):
        cs = sum(cmd.encode()) & 0xFF
        s.sendall(f"${cmd}#{cs:02x}".encode())
    def recv_pkt():
        buf = b""
        while True:
            c = s.recv(4096)
            if not c: return ""
            buf += c
            i = buf.find(b"$")
            if i != -1:
                j = buf.find(b"#", i + 1)
                if j != -1 and len(buf) >= j + 3:
                    s.sendall(b"+")
                    return buf[i+1:j].decode(errors="replace")
    def read_reg_pc():
        pkt("g"); g = recv_pkt()
        return struct.unpack("<I", bytes.fromhex(g[15*8:16*8]))[0]
    pkt("Hg0"); recv_pkt()
    # Wait for _start -> loader unpacks XNU to 0x44000000, set Z1 at _kernel_bootstrap physical (PA = 0x44000000 + (VA - 0x80000000)) or use Z0 after loader jump
    z1 = pkt(f"Z1,{addr},4"); z1r = recv_pkt()
    print(f"  RSP Z1({addr}) -> {z1r!r}")
    pkt("c"); cr = recv_pkt()
    print(f"  RSP c -> {cr[:40]!r}, PC={read_reg_pc():#010x}")
    # Read physical FB directly via QEMU monitor-over-RSP (qRcmd) or m3b_fb_va in r0/mem!
    # Wait: use 'm' at m3b_fb_va + 560*2160 if mapped, else PA 0x57F2C500:
    fb_va_ptr = llvm_fb_va = None
    pkt(f"m{sys.argv[3].lstrip('0')},4"); r_va = recv_pkt()
    base = struct.unpack("<I", bytes.fromhex(r_va))[0] + 560 * 2160
    print(f"  RSP m3b_fb_va -> base={base:#010x}")
    raw = bytearray()
    for off in range(0, 32 * 2160, 0x400):
        n = min(0x400, 32 * 2160 - off)
        pkt(f"m{base + off:x},{n:x}")
        rep = recv_pkt()
        assert not rep.startswith("E"), f"RSP mem error at {base+off:#x}: {rep}"
        raw.extend(bytes.fromhex(rep))
    s.close()
finally:
    p.terminate()
    p.wait(timeout=5)

for r in range(2):
    chars = []
    for c in range(67):
        pat = []
        for dy in range(16):
            row_px = struct.unpack_from("<8I", raw, (r * 16 + dy) * 2160 + (c * 8) * 4)
            byte = 0
            for dx in range(8):
                if row_px[dx] != 0:
                    byte |= (1 << dx)
            pat.append(byte)
        chars.append(glyphs.get(tuple(pat), "?" if any(pat) else " "))
    line = "".join(chars).rstrip()
    print(f"  Early Console [{r:02d}]: {line}")
    if r == 0:
        assert "M3b.4 console up" in line, f"Missing early M3b.4 console up in line 0: {line!r}"
PY

echo "=== 4. NEGATIVE CORRUPT-SEGMENT TEST (m3b4) ==="
python3 - << 'PY'
import pathlib
m = bytearray(pathlib.Path("build/m3b4.macho").read_bytes())
m[0x190000] ^= 0xFF
pathlib.Path("build/m3b4_corrupt.macho").write_bytes(bytes(m))
PY
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b4-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b4_corrupt.macho\"" \
  -T build/m3b4_hyp.ld build/m3b4_hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b4-corrupt-qemu.elf
rm -f build/m3b4_neg_bc.bin build/m3b4_neg_fb.bin
(
  sleep 1.2
  echo 'pmemsave 0x58200000 0x40 "build/m3b4_neg_bc.bin"'
  echo 'pmemsave 0x57E05000 0x200000 "build/m3b4_neg_fb.bin"'
  echo "quit"
) | timeout 10 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b4-corrupt-qemu.elf >/dev/null 2>&1 || true
python3 - << 'PY'
import pathlib, struct
bc = pathlib.Path("build/m3b4_neg_bc.bin").read_bytes()
w = struct.unpack_from("<16I", bc, 0)
fb = pathlib.Path("build/m3b4_neg_fb.bin").read_bytes()
def px(x,y): return struct.unpack_from("<I", fb, y*2160 + x*4)[0]
b1 = sum(1 for y in range(100,160) for x in range(0,540,10) if px(x,y)==0xFF8000FF)
fail_bg = sum(1 for y in range(0,960,4) for x in range(0,540,10) if px(x,y)==0xFF7A0808)
print("  m3b4 neg_bc:", " ".join(f"{x:08x}" for x in w[:8]))
print(f"  m3b4 neg_fb: bar1={b1}/3240, fail_bg={fail_bg}")
assert w[0] == 0x4A324243 and w[1] == 2 and b1 == 0 and fail_bg > 0
PY

echo "=== 5. EXCEPTION-FORCING DATA ABORT TEST (m3b4 QEMU-only, virt=on) ==="
python3 - "$XNU_WIN/iokit/Kernel/IOPlatformExpert.cpp" "$XNU_WSL/iokit/Kernel/IOPlatformExpert.cpp" << 'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text().replace("\r", "")
marker = '    if (provider) platform_name = provider->getName();'
inject = marker + '\n    *(volatile uint32_t *)0x12345000u = 0xDEADBEEFu;'
assert marker in src
pathlib.Path(sys.argv[2]).write_text(src.replace(marker, inject, 1))
PY
rm -f "$HOME/xnu-build/obj/mach.development.exynos3475" "$OBJ_DEV/iokit/DEVELOPMENT/IOPlatformExpert.o"
cd "$XNU_WSL"
set +e
"$ROOT/src/tools/xnu-build.sh" all >"$M2/build/xnu_m3b4_dabt.log" 2>&1
set -e
if [ ! -f "$HOME/xnu-build/obj/mach.development.exynos3475" ]; then
  tail -n 60 "$M2/build/xnu_m3b4_dabt.log"
  exit 1
fi
cd "$M2"
cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/m3b4_dabt.macho"
gen_expected "build/m3b4_dabt.macho" "build/m3b4_dabt_expected.h"
arm-none-eabi-gcc $CFLAGS_BASE -include build/m3b4_dabt_expected.h -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b4-dabt-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3b-m3b4-dabt-loader-qemu44.elf build/m3b-m3b4-dabt-loader-qemu44.bin
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b4-dabt-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b4_dabt.macho\"" \
  -T build/m3b4_hyp.ld build/m3b4_hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b4-dabt-qemu.elf
rm -f build/m3b4_dabt_fb.bin build/q_m3b4_dabt.log
(
  sleep 2.0
  echo 'pmemsave 0x57E05000 0x200000 "build/m3b4_dabt_fb.bin"'
  echo "quit"
) | timeout 10 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b4-dabt-qemu.elf -d int -D build/q_m3b4_dabt.log >/dev/null 2>&1 || true

# Restore clean IOPlatformExpert.cpp in WSL build dir!
tr -d '\r' < "$XNU_WIN/iokit/Kernel/IOPlatformExpert.cpp" > "$XNU_WSL/iokit/Kernel/IOPlatformExpert.cpp"

python3 - << 'PY'
import pathlib, struct
fb = pathlib.Path("build/m3b4_dabt_fb.bin").read_bytes()
sky = sum(1 for y in range(470, 475) for p in struct.unpack_from("<540I", fb, y * 2160) if p == 0xFF0099FF)
cyan_1 = sum(1 for y in range(485, 533) for p in struct.unpack_from("<540I", fb, y * 2160) if p == 0xFF00EEFF)
vals = []
for row in range(3):
    y_mid = 485 + row * 17 + 7
    v = 0
    for bit in range(31, -1, -1):
        x_mid = 14 + (31 - bit) * 16 + 7
        px = struct.unpack_from("<I", fb, y_mid * 2160 + x_mid * 4)[0]
        v = (v << 1) | (1 if px == 0xFF00EEFF else 0)
    vals.append(v)
m_left = struct.unpack_from("<I", fb, 537 * 2160 + 80 * 4)[0]
m_mid  = struct.unpack_from("<I", fb, 537 * 2160 + 250 * 4)[0]
m_rgt  = struct.unpack_from("<I", fb, 537 * 2160 + 420 * 4)[0]
print(f"  DAbt test: SkyBlue={sky}/2700, cyan_1_px={cyan_1}")
print(f"  DAbt cells decoded: LR={vals[0]:#010x}, DFAR={vals[1]:#010x}, DFSR={vals[2]:#010x}")
print(f"  DAbt markers (L/M/R): {[hex(x) for x in (m_left, m_mid, m_rgt)]}")
qlog = pathlib.Path("build/q_m3b4_dabt.log").read_text(errors="replace").splitlines()
for l in qlog[:20]:
    if "Abort" in l or "DFSR" in l:
        print("  QLOG:", l)
assert sky == 2700 and vals[1] == 0x12345000 and (vals[2] & 0x80F) in (0x805, 0x807)
assert m_left == 0xFF202020 and m_mid == 0xFF202020 and m_rgt == 0xFF00EEFF
PY

echo "=== 5b. EARLY EXCEPTION IN arm_init BEFORE m3b_fb_va TEST (m3b4 QEMU-only, virt=on) ==="
python3 - "$XNU_WIN/osfmk/arm/arm_init.c" "$XNU_WSL/osfmk/arm/arm_init.c" << 'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text().replace("\r", "")
marker = 'cpu_init();'
inject = marker + '\n\t*(volatile uint32_t *)0x12345000u = 0xDEADBEEFu;'
assert marker in src
pathlib.Path(sys.argv[2]).write_text("#define M3B_CANARY 4\n" + src.replace(marker, inject, 1))
PY
rm -f "$HOME/xnu-build/obj/mach.development.exynos3475" "$OBJ_DEV/osfmk/DEVELOPMENT/arm_init.o"
cd "$XNU_WSL"
set +e
"$ROOT/src/tools/xnu-build.sh" all >"$M2/build/xnu_m3b4_early_exc.log" 2>&1
set -e
if [ ! -f "$HOME/xnu-build/obj/mach.development.exynos3475" ]; then
  tail -n 60 "$M2/build/xnu_m3b4_early_exc.log"
  exit 1
fi
cd "$M2"
cp "$HOME/xnu-build/obj/mach.development.exynos3475" "build/m3b4_early_exc.macho"
gen_expected "build/m3b4_early_exc.macho" "build/m3b4_early_exc_expected.h"
arm-none-eabi-gcc $CFLAGS_BASE -include build/m3b4_early_exc_expected.h -DQEMU_FAST_PAUSE=1 -DXNU_PHYS_BASE=0x44000000u -DXNU_MEM_SIZE=0x08000000u -nostdlib -T ../m1/m1_linker.ld $SRCS -o build/m3b-m3b4-early-exc-loader-qemu44.elf -lgcc
arm-none-eabi-objcopy -O binary build/m3b-m3b4-early-exc-loader-qemu44.elf build/m3b-m3b4-early-exc-loader-qemu44.bin
arm-none-eabi-gcc -mcpu=cortex-a7 -marm -msoft-float -ffreestanding -nostdlib \
  -Wa,-Ibuild -DRELOC_V_EQ_P=1 \
  -DRELOC_LOADER_BIN="\"$M2/build/m3b-m3b4-early-exc-loader-qemu44.bin\"" \
  -DXNU_IMG_BIN="\"$M2/build/m3b4_early_exc.macho\"" \
  -T build/m3b4_hyp.ld build/m3b4_hyp_drop.S "$SCRATCH/m3a_reloc_qemu.S" -o build/m3b4-early-exc-qemu.elf
rm -f build/m3b4_early_exc_fb.bin build/q_m3b4_early_exc.log
(
  sleep 2.0
  echo 'pmemsave 0x57E05000 0x200000 "build/m3b4_early_exc_fb.bin"'
  echo "quit"
) | timeout 10 qemu-system-arm -M virt,virtualization=on -cpu cortex-a7 -m 512 -nographic -monitor stdio -serial none -kernel build/m3b4-early-exc-qemu.elf -d int -D build/q_m3b4_early_exc.log >/dev/null 2>&1 || true

# Restore clean arm_init.c in WSL build dir!
{ echo "#define M3B_CANARY 4"; tr -d '\r' < "$XNU_WIN/osfmk/arm/arm_init.c"; } > "$XNU_WSL/osfmk/arm/arm_init.c"

python3 - << 'PY'
import pathlib, struct
fb = pathlib.Path("build/m3b4_early_exc_fb.bin").read_bytes()
sky = sum(1 for y in range(470, 475) for p in struct.unpack_from("<540I", fb, y * 2160) if p == 0xFF0099FF)
cyan_1 = sum(1 for y in range(485, 533) for p in struct.unpack_from("<540I", fb, y * 2160) if p == 0xFF00EEFF)
slate_0 = sum(1 for y in range(485, 533) for p in struct.unpack_from("<540I", fb, y * 2160) if p in (0xFF343E4A, 0xFF1A2028))
vals = []
for row in range(3):
    y_mid = 485 + row * 17 + 7
    v = 0
    for bit in range(31, -1, -1):
        x_mid = 14 + (31 - bit) * 16 + 7
        px = struct.unpack_from("<I", fb, y_mid * 2160 + x_mid * 4)[0]
        v = (v << 1) | (1 if px == 0xFF00EEFF else 0)
    vals.append(v)
m_left = struct.unpack_from("<I", fb, 537 * 2160 + 80 * 4)[0]
m_mid  = struct.unpack_from("<I", fb, 537 * 2160 + 250 * 4)[0]
m_rgt  = struct.unpack_from("<I", fb, 537 * 2160 + 420 * 4)[0]
print(f"  Early-arm_init DAbt test: SkyBlue={sky}/2700, cyan_1_px={cyan_1}, slate_0_px={slate_0}")
print(f"  Early-arm_init cells decoded: LR={vals[0]:#010x}, DFAR={vals[1]:#010x}, DFSR={vals[2]:#010x}")
print(f"  Early-arm_init markers (L/M/R): {[hex(x) for x in (m_left, m_mid, m_rgt)]}")
qlog = pathlib.Path("build/q_m3b4_early_exc.log").read_text(errors="replace")
assert "DFAR 0x12345000" in qlog, "Expected forced early DAbt at 0x12345000!"
assert "DFAR 0x57f04c30" not in qlog, "Cell drawing still faulted on 0x57F!"
assert sky == 2700 and cyan_1 > 0 and slate_0 > 0
# Pre-arm_vm_init sleh_abort faults at DFAR=0x28 after cell draw completes & unlocks m3b_exc_in_draw
assert vals[1] in (0x12345000, 0x00000028) and (vals[2] & 0x80F) in (0x5, 0x7, 0x805, 0x807)
assert m_left == 0xFF202020 and m_mid == 0xFF202020 and m_rgt == 0xFF00EEFF
PY

echo "=== 6. PACKAGE boot-m3b4.img (NOT STAGED IN TWRP) ==="
python3 - << 'PY'
import os, pathlib, struct, hashlib, sys
tpl_p = pathlib.Path(os.environ.get("BOOT_TEMPLATE", "../m1/build/boot-m1.img"))
if not tpl_p.exists():
    print(f"SKIP packaging: missing {tpl_p} (set BOOT_TEMPLATE or build M1 first)")
    raise SystemExit(0)
tpl = tpl_p.read_bytes()
kbin = pathlib.Path("build/m3b-m3b4-loader.bin").read_bytes()
rbin = pathlib.Path("build/m3b4.macho").read_bytes()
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
pathlib.Path("build/boot-m3b4.img").write_bytes(out)
print(f"  boot-m3b4.img: {len(out)} B, sha256={hashlib.sha256(out).hexdigest()}")
ref_p = pathlib.Path("../../backups/BOOT_m3b3_readback.img")
if ref_p.exists():
    ref = ref_p.read_bytes()
    comb = out + ref[len(out):]
    print(f"  expected_full (over BOOT_m3b3_readback.img): {hashlib.sha256(comb).hexdigest()}")
PY
