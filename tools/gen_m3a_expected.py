#!/usr/bin/env python3
import os
import pathlib
import struct
import zlib

b = pathlib.Path(os.environ.get("XNU_WSL_ROOT", os.path.expanduser("~/xnu-build")), "obj", "mach.development.exynos3475").read_bytes()
magic, cputype, cpusub, ftype, ncmds, sizeofcmds, flags = struct.unpack_from("<7I", b, 0)
assert magic == 0xFEEDFACE
off = 28
segs = []
entry_va = 0
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<2I", b, off)
    if cmd == 1:
        name = b[off + 8 : off + 24].split(b"\x00", 1)[0].decode("ascii", "replace")
        vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<4I", b, off + 24)
        if vmsize != 0 and name != "__PAGEZERO":
            crc = (zlib.crc32(b[fileoff : fileoff + filesize]) & 0xFFFFFFFF) if filesize > 0 else 0
            segs.append((name, vmaddr, vmsize, filesize, crc))
    elif cmd == 5:
        entry_va = struct.unpack_from("<I", b, off + 16 + 15 * 4)[0]
    off += cmdsize

lines = [
    "#ifndef M3A_EXPECTED_H",
    "#define M3A_EXPECTED_H",
    "",
    "#include <stdint.h>",
    "",
    f"#define M3A_EXP_FILE_SIZE {len(b)}u",
    f"#define M3A_EXP_ENTRY_VA  0x{entry_va:08X}u",
    f"#define M3A_EXP_SEG_COUNT {len(segs)}u",
    "",
    "typedef struct {",
    "    char     name[16];",
    "    uint32_t vmaddr;",
    "    uint32_t vmsize;",
    "    uint32_t filesize;",
    "    uint32_t crc32;",
    "} m3a_exp_seg_t;",
    "",
    "static const m3a_exp_seg_t m3a_expected_segs[M3A_EXP_SEG_COUNT] = {",
]
for name, vm, vsz, fsz, crc in segs:
    lines.append(f'    {{ "{name}", 0x{vm:08X}u, 0x{vsz:08X}u, 0x{fsz:08X}u, 0x{crc:08X}u }},')
lines += ["};", "", "#endif /* M3A_EXPECTED_H */", ""]

out = pathlib.Path(__file__).resolve().parent.parent / "src/m2/m3a_expected.h"
out.write_text("\n".join(lines), encoding="ascii")
print(f"Wrote {out} ({len(segs)} segs, {len(b)} B, entry=0x{entry_va:08X})")
