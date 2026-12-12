import pathlib, re, struct

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
M2 = REPO_ROOT / "src" / "m2"
XNU = REPO_ROOT / "src" / "xnu-4570.71.2"
fb = (M2 / "build/m3b4_fb.bin").read_bytes()

cols = {}
for y in range(560, 960):
    for p in struct.unpack_from("<540I", fb, y * 2160):
        if p != 0:
            cols[p] = cols.get(p, 0) + 1
print("Console y=560..959 non-black colors:", {hex(k): v for k, v in cols.items()})

row492 = [hex(p) for p in struct.unpack_from("<48I", fb, (485+7)*2160)]
print("y=492 x=0..47:")
for i, v in enumerate(row492):
    print(f"  x={i}: {v}")

# Also dump ASCII render of y=560..959 using ANY non-zero foreground pixel!
font_txt = (XNU / "osfmk/console/iso_font.c").read_text(errors="replace")
raw_bytes = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]{2}", font_txt)]
glyphs = {tuple(raw_bytes[ch*16 : ch*16 + 16]): chr(ch) for ch in range(32, 127)}

print("Console OCR (non-zero fg):")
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
        chars.append(glyphs.get(tuple(pat), "?" if any(pat) else " "))
    line = "".join(chars).rstrip()
    if line:
        print(f"  [{r:02d}] {line}")
