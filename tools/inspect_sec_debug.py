#!/usr/bin/env python3
import glob, re

root = str(pathlib.Path(__file__).resolve().parent.parent)

print("=== kernel_src dts memory & reserved-memory ===")
for fn in sorted(glob.glob(f"{root}/kernel_src/arch/arm/boot/dts/*exynos3475*j2*")) + \
          [f"{root}/kernel_src/arch/arm/boot/dts/exynos3475.dtsi"]:
    txt = open(fn, encoding="utf-8", errors="replace").read()
    lines = txt.splitlines()
    for i, l in enumerate(lines):
        if any(k in l for k in ("memory", "reserved-memory", "mfc_nfw", "reg =", "bootargs")):
            if "memory@" in l or "memory {" in l or "reserved-memory" in l or "mfc_nfw" in l or "bootargs" in l:
                s = max(0, i-1)
                e = min(len(lines), i+6)
                print(f"[{fn.split('/')[-1]}:{i+1}]")
                print("\n".join("  " + x for x in lines[s:e]))

print("\n=== kernel_src patch sec_tima_log / tima_log / ess_items / sec_log ===")
p = f"{root}/kernel_src/patches_export/0001-ARM-dts-exynos3475-j2lte-set-front_sensor_id-to-302-.patch"
with open(p, encoding="utf-8", errors="replace") as f:
    lines = f.read().splitlines()

def show_block(idx_start, count=25):
    for j in range(max(0, idx_start-1), min(len(lines), idx_start-1+count)):
        print(f"  {j+1}: {lines[j][:130]}")

print("--- ess_items around line 13153800 ---")
show_block(13153760, 85)

print("\n--- searching for tima_log / TZASC / sec_debug / upload_cause ---")
hits = []
for i, l in enumerate(lines, 1):
    if any(k in l for k in ("sec_tima", "tima_log", "sec_log_buf", "UPLOAD_CAUSE", "TZASC", "tzasc", "0x27402000", "0x27604000")):
        hits.append((i, l[:130]))
print(f"Total hits: {len(hits)}")
for i, l in hits[:60]:
    print(f"  L{i}: {l}")
