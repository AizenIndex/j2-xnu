#!/usr/bin/env python3
import difflib, os, glob, pathlib

REPO_ROOT = str(pathlib.Path(__file__).resolve().parent.parent)
A = os.environ.get("XNU_3789_DIR", os.path.expanduser("~/j2-xnu-src/xnu-3789.70.16"))
B = os.path.join(REPO_ROOT, "src", "xnu-4570.71.2")

def show_diff(rel, max_lines=120):
    pa, pb = os.path.join(A, rel), os.path.join(B, rel)
    print(f"\n================ DIFF: {rel} ================")
    if not os.path.exists(pa):
        print(f"MISSING IN 3789: {pa}")
        return
    if not os.path.exists(pb):
        print(f"MISSING IN 4570: {pb}")
        return
    la = open(pa, encoding="utf-8", errors="replace").read().splitlines()
    lb = open(pb, encoding="utf-8", errors="replace").read().splitlines()
    d = list(difflib.unified_diff(la, lb, fromfile=f"3789/{rel}", tofile=f"4570/{rel}", n=2, lineterm=""))
    print(f"diff lines: {len(d)}")
    for l in d[:max_lines]:
        print(l)
    if len(d) > max_lines:
        print(f"... (+{len(d) - max_lines} more diff lines)")

print("=== locating cpu_capabilities / commpage files ===")
for root in (A, B):
    hits = []
    for p in glob.glob(os.path.join(root, "osfmk/**/*cpu_cap*"), recursive=True) + \
             glob.glob(os.path.join(root, "osfmk/**/*commpage*"), recursive=True):
        hits.append(os.path.relpath(p, root))
    print(os.path.basename(root), sorted(hits))

show_diff("bsd/kern/syscalls.master", 160)
show_diff("osfmk/arm/commpage/commpage.c", 160)
show_diff("bsd/sys/spawn_internal.h", 120)
show_diff("bsd/sys/spawn.h", 120)
show_diff("bsd/kern/kern_exec.c", 120)
show_diff("bsd/sys/proc_info.h", 120)
show_diff("bsd/sys/kdebug.h", 120)
