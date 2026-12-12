#!/usr/bin/env python3
import os, struct

k = os.path.join(os.environ.get("XNU_WSL_ROOT", os.path.expanduser("~/xnu-build")), "obj", "mach.development.exynos3475")
d = open(k, "rb").read()
print("len:", len(d))
nz = next((i for i, b in enumerate(d) if b != 0), None)
print("first non-zero offset:", hex(nz) if nz is not None else None)
if nz is not None:
    print("bytes at first non-zero:", d[nz:nz+32].hex())
for sig_name, sig in [("FEEDFACE (LE)", b"\xce\xfa\xed\xfe"), ("FEEDFACE (BE)", b"\xfe\xed\xfa\xce"), ("ELF", b"\x7fELF")]:
    pos = d.find(sig)
    print(f"{sig_name} @ {hex(pos) if pos >= 0 else -1}")
    if pos >= 0:
        hdr = struct.unpack_from("<IIIIIII", d, pos)
        print("  hdr:", [hex(x) for x in hdr])
