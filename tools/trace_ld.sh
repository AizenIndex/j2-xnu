#!/usr/bin/env bash
cd ${XNU_WSL_ROOT:-$HOME/xnu-build}/obj/DEVELOPMENT_ARM_EXYNOS3475
export PATH="${J2_TOOLS:-$HOME/j2-xnu-tools}/bin:$PATH"
export LD_LIBRARY_PATH="${J2_TOOLS:-$HOME/j2-xnu-tools}/lib:${LD_LIBRARY_PATH:-}"
echo "=== nm libfirehose ==="
arm-apple-darwin11-nm -m ${J2_TOOLS:-$HOME/j2-xnu-tools}/fake-sdk/usr/local/lib/kernel/libfirehose_kernel.a | head -n 10
echo "=== nm libcc_kext ==="
arm-apple-darwin11-nm -m ${J2_TOOLS:-$HOME/j2-xnu-tools}/fake-sdk/usr/local/lib/kernel/libcc_kext.a | head -n 15
echo "=== clang -v link ==="
$(tr '\0' ' ' < .LDFLAGS) -v -filelist link.filelist version.o lastkerneldataconst.o lastkernelconstructor.o -o /tmp/test_mach 2>&1 | grep -E "arm-apple-darwin11-ld|cc_kext|symbol|Undefined" | head -n 20
