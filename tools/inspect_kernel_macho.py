#!/usr/bin/env python3
import os, struct, subprocess

k = os.path.join(os.environ.get("XNU_WSL_ROOT", os.path.expanduser("~/xnu-build")), "obj", "mach.development.exynos3475")
data = open(k, "rb").read()
base_off = data.find(b"\xce\xfa\xed\xfe")
print(f"Found 0xFEEDFACE at file offset 0x{base_off:x}")
magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags = struct.unpack_from("<IIIIIII", data, base_off)
print(f"Mach-O header: magic=0x{magic:08x} cputype=0x{cputype:x} cpusubtype=0x{cpusubtype:x} filetype={filetype} ncmds={ncmds} sizeofcmds={sizeofcmds} flags=0x{flags:08x}")

off = base_off + 28
LC_NAMES = {0x1: "LC_SEGMENT", 0x2: "LC_SYMTAB", 0x5: "LC_UNIXTHREAD", 0xb: "LC_DYSYMTAB", 0x1d: "LC_CODE_SIGNATURE", 0x24: "LC_VERSION_MIN_MACOSX", 0x25: "LC_VERSION_MIN_IPHONEOS", 0x26: "LC_FUNCTION_STARTS", 0x29: "LC_DATA_IN_CODE", 0x2a: "LC_SOURCE_VERSION"}

max_va = 0
min_va = 0xffffffff
for i in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<II", data, off)
    name = LC_NAMES.get(cmd, f"0x{cmd:x}")
    if cmd == 0x1:
        segname, vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects, sflags = struct.unpack_from("<16sIIIIIIII", data, off + 8)
        sn = segname.split(b"\x00", 1)[0].decode(errors="replace")
        print(f"  [{i:2d}] {name:14s} {sn:16s} vm=0x{vmaddr:08x}..0x{vmaddr+vmsize:08x} (sz=0x{vmsize:08x}) file=0x{fileoff:08x}..0x{fileoff+filesize:08x} (fsz=0x{filesize:08x}) prot={initprot}/{maxprot} nsects={nsects}")
        if vmsize > 0 and vmaddr >= 0x80000000 and vmaddr < 0xf0000000:
            min_va = min(min_va, vmaddr)
            max_va = max(max_va, vmaddr + vmsize)
    elif cmd == 0x5:
        flavor, count = struct.unpack_from("<II", data, off + 8)
        regs = struct.unpack_from("<17I", data, off + 16)
        print(f"  [{i:2d}] {name:14s} flavor={flavor} count={count} PC=0x{regs[15]:08x} CPSR=0x{regs[16]:08x}")
    else:
        print(f"  [{i:2d}] {name:24s} size={cmdsize}")
    off += cmdsize

print(f"\nKernel VA span (0x80000000..0xf0000000): 0x{min_va:08x} .. 0x{max_va:08x} ({(max_va-min_va)/1024/1024:.2f} MiB)")
print(f"Corresponds to PA span (physBase=0x30000000): 0x{min_va-0x80000000+0x30000000:08x} .. 0x{max_va-0x80000000+0x30000000:08x}")
print(f"File size: {len(data):,} bytes ({len(data)/(1024*1024):.2f} MiB) vs BOOT partition 13,631,488 bytes -> fits={len(data) < 13500000}")
