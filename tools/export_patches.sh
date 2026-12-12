#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$REPO_ROOT"
WIN_XNU="$ROOT/src/xnu-4570.71.2"
PATCH_DIR="$ROOT/patches"
UPSTREAM_REF="${UPSTREAM_REF:-$(git -C "$ROOT" rev-list --max-parents=0 HEAD | head -n1)}"
mkdir -p "$PATCH_DIR"

export_diff() {
  local out="$1"; shift
  git -C "$WIN_XNU" diff --ignore-cr-at-eol "$UPSTREAM_REF" --relative -- "$@" | sed 's/\r$//' > "$PATCH_DIR/$out"
}

export_new_file() {
  python3 - "$1" << 'PY'
import pathlib, sys
rel = sys.argv[1]
txt = pathlib.Path(rel).read_bytes().replace(b"\r\n", b"\n").decode()
lines = txt.splitlines()
print(f"diff --git a/{rel} b/{rel}")
print("new file mode 100644")
print("--- /dev/null")
print(f"+++ b/{rel}")
print(f"@@ -0,0 +1,{len(lines)} @@")
for l in lines:
    print("+" + l)
PY
}

cd "$WIN_XNU"
export_diff "0001-exynos3475-board-config.patch" pexpert/pexpert/arm/board_config.h pexpert/pexpert/arm/Makefile
export_new_file "pexpert/pexpert/arm/Exynos3475.h" >> "$PATCH_DIR/0001-exynos3475-board-config.patch"
export_diff "0002-exynos3475-armv7s-abi.patch" osfmk/arm/proc_reg.h
export_diff "0003-arm-cpu-gphysbase-va-bugfix.patch" osfmk/arm/cpu.c
export_diff "0004-arm-makedefs-enable-arch-exynos3475.patch" makedefs/MakeInc.def
{
  export_new_file "san/conf/Makefile.arm"
  export_new_file "san/conf/files.arm"
} > "$PATCH_DIR/0005-san-arm-empty-conf.patch"
export_diff "0006-arm-commpage-guard-remote-time.patch" osfmk/arm/commpage/commpage.c
export_diff "0007-bsd-if_data_internal-align64-for-armv7s.patch" bsd/net/if_var.h
export_diff "0008-linux-host-build-scripts-portability.patch" libkern/libkern/Makefile bsd/sys/make_posix_availability.sh bsd/kern/makekdebugevents.py SETUP/config/doconf

ls -la "$PATCH_DIR"
