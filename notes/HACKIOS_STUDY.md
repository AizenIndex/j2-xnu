# HackiOS & `ios-sweet` Architecture Study (`HACKIOS_STUDY.md`)

**Date:** 2026-12-06  
**Sources Studied (Read-Only):** `dipa-studio/ios-sweet` (`NOTES.md`, `tools/mkadt.py`, `tools/sweet-log-pull.sh`), `oosexgang/hakios-xnu-kernel` (`xnu-build.sh`, `docs/PORTING.md` / `docs/porting/`, `checks.md` / sanity checks), `blacktop/darwin-xnu-build` pattern.

---

## 1. `dipa-studio/ios-sweet` Findings (`[FROM SOURCE]` via public summary)
- **Target & Kernel:** Xiaomi Redmi Note 10 Pro (`sweet`, Snapdragon 732G ARM64) running `xnu-8796` (iOS 16).
- **Apple Device Tree Strategy (`tools/mkadt.py`):**
  - Instead of attempting to hand-convert Linux FDT directly at runtime inside early C, `ios-sweet` constructs a minimal synthetic Apple DeviceTree (`/` -> `device-tree`, `/chosen`, `/cpus`, `/defaults`, `/arm-io` with only the needed MMIO nodes), pairing target SoC physical MMIO addresses with an Apple hardware identity so `PE_init_platform()`, `pe_identify_machine()`, `pmap_compute_io_rgns()`, and `StartIOKit()` satisfy all asserts.
  - **Applied in our M2:** Our [m2_apple_dt.c](../src/m2/m2_apple_dt.c) follows this exact minimal synthetic ADT design and already passes unmodified `xnu-4570.71.2/pexpert/gen/device_tree.c` (`APPLE_DT_TEST_OK`).
- **Persistent Log Without UART Cable (`NOTES.md`, `tools/sweet-log-pull.sh`):**
  - Phones without exposed UART debug ports cannot print live serial crashes. `sweet` redirects early kernel console/kprintf output to a fixed persistent buffer (stored/flushed at a carved-out physical region or tail of a non-volatile/recovery-accessible slot) and boots into recovery (OrangeFox) on panic/reboot to pull the log via ADB (`sweet-log-pull.sh`).
  - **Applied to SM-J200G:** TWRP exposes `/dev/mem` and `/sbin/devmem` (`[VERIFIED]` on device), and `kernel_src/arch/arm/mach-exynos/common.c:1136-1146` proves `EXYNOS_INFORM4 = 0xF` (`INFORM_RECOVERY`) + `EXYNOS_SWRESET` reboots straight into recovery without cold power-off!
- **`launchd` / Userland Bring-up Lessons (`NOTES.md`):**
  - Reaching `StartIOKit` / BSD init (`PID 1` `launchd`) requires stubbing/bypassing missing Apple proprietary hardware daemons (Baseband, Secure Enclave, proprietary GPU/display) and matching the kernel `cpu_subtype` (`grade_binary`) with the userland `dyld` + binaries' slice!

---

## 2. `oosexgang/hakios-xnu-kernel` (`hackios`) Build & Porting Patterns
- **Linux Cross-Build Architecture (`xnu-build.sh`):**
  1. **`HOST_CC` + `hostcompat.h`:** XNU's `SETUP/` tools (`config`, `decomment`, `setsegname`, `kextsymboltool`, `replacecontents`, `installfile`) expect macOS `<mach-o/...>` and BSD string/endian helpers (`strlcpy`, `strlcat`, `<libkern/OSTypes.h>`). Injecting `-include hostinc/hostcompat.h` builds all `SETUP/` tools natively on Linux Clang without Xcode.
  2. **Toolchain Wrappers (`xnu-clang`):** Maps Apple-style `-arch` / `-mkernel` / SDK sysroot flags onto Linux `clang` + `ld64` (`cctools-port` `arm-apple-darwin11-ld`) and strips Apple-only flags unsupported on Linux (`-new_linker`, `-miphoneos-version-min` SDK lookup if SDK absent).
  3. **Build Toggles:** `BUILD_WERROR=0` (avoid halting on Clang 18+ new warnings against 2018 XNU), `BUILD_LTO=0`, `DO_CTFMERGE=0` / omit `config_dtrace` (no Solaris CTF tools required).
  4. **`mig` (`bootstrap_cmds`):** Required for generating Mach IPC `.h`/`.c` user/server stubs during `osfmk/` compilation.
- **Structured Porting & Verification (`docs/porting/`, `checks.md`):**
  - Clean separation between **SoC board config** (`board_config.h`, `Exynos3475.h`), **`pexpert/arm/`** (console, timer, GIC), and **`Makefile`/`MakeInc.def`**.
  - Strict provenance/license hygiene checks (`checks.md`): keep our own open-source Exynos drivers strictly separated from any third-party/proprietary artifacts.

---

## 3. Translation to Our 32-Bit `xnu-4570.71.2` Port (`SM-J200G`)
1. **Advantage we have over ARM64 ports:** `xnu-4570.71.2` already includes 32-bit ARM Cortex-A7 architecture support (`ARMA7` in `osfmk/arm/proc_reg.h:84-110`) AND an `S3CUART` polled driver (`pexpert/arm/pe_serial.c:48-140`), though `makedefs/MakeInc.def` had ARM rules stripped and needs restoration alongside `bootstrap_cmds` `mig` + `hostcompat.h` for `SETUP/`.
2. **Critical Watch-vs-iPhone ABI fix caught from source:** Stock `ARMA7` defines `__ARM_SUB_ARCH__ = CPU_ARCH_ARMv7k` (`proc_reg.h:86`), which locks `grade_binary()` (`bsd/dev/arm/kern_machdep.c:103-108`) to `CPU_SUBTYPE_ARM_V7K` ONLY — rejecting iOS 10.3.3 `armv7`/`armv7s` userland binaries with `EBADARCH`. Must patch `EXYNOS3475` to report `CPU_SUBTYPE_ARM_V7S` / `ARM_V7` (or extend `grade_binary`).
