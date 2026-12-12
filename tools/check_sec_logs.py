#!/usr/bin/env python3
import os, glob, re

root = str(pathlib.Path(__file__).resolve().parent.parent)
dev = os.path.join(root, "device-info")
print("=== device-info ===")
if os.path.exists(dev):
    for f in sorted(os.listdir(dev)):
        p = os.path.join(dev, f)
        print(f"  {f} ({os.path.getsize(p)} bytes)")
        if os.path.getsize(p) < 20000:
            txt = open(p, encoding="utf-8", errors="replace").read()
            if any(k in f.lower() for k in ("mem", "cmd", "dt", "part", "board", "cpu", "info")):
                print("--- content preview ---")
                print(txt[:1500])

kdir = os.path.join(root, "kernel_src")
print("\n=== kernel_src search for sec_tima_log / sec_log / ess_setup / sec_avc_log ===")
if os.path.exists(os.path.join(kdir, "patches_export")):
    for p in sorted(glob.glob(os.path.join(kdir, "patches_export/*"))):
        txt = open(p, encoding="utf-8", errors="replace").read()
        for pat in ["sec_tima_log", "sec_avc_log", "ess_setup", "sec_log", "sec_debug", "TZASC", "tima"]:
            cnt = len(re.findall(pat, txt))
            if cnt:
                print(f"  {os.path.basename(p)}: {pat} -> {cnt} hits")

for sub in ["drivers/staging/samsung", "drivers/misc", "arch/arm/mach-exynos", "drivers/soc/samsung", "arch/arm/boot/dts", "security"]:
    sp = os.path.join(kdir, sub)
    if not os.path.exists(sp):
        continue
    for dp, _, fns in os.walk(sp):
        for fn in fns:
            if not fn.endswith((".c", ".h", ".dts", ".dtsi", "Kconfig")):
                continue
            fp = os.path.join(dp, fn)
            try:
                txt = open(fp, encoding="utf-8", errors="replace").read()
            except Exception:
                continue
            for kw in ["sec_tima_log", "sec_avc_log", "ess_setup", "exynos-snapshot", "sec_log_buf", "SEC_DEBUG_LAST_KMSG"]:
                if kw in txt:
                    rel = os.path.relpath(fp, kdir)
                    print(f"MATCH {kw} in {rel}")
                    for i, line in enumerate(txt.splitlines(), 1):
                        if kw in line or "memblock" in line or "0x2740" in line or "0x2600" in line:
                            if kw in line:
                                print(f"  L{i}: {line.strip()[:140]}")
