# XNU 4570.71.2 (`armv7`) Build Feasibility on WSL Ubuntu

**Date:** 2026-12-06  
**Target XNU Tree:** `j2-xnu/src/xnu-4570.71.2` (Apple Open Source Darwin 17.7.0)  
**Target Host:** WSL 2 Ubuntu 24.04 (`noble`, `x86_64`)  
**Target SoC:** Samsung Exynos 3475 (`SM-J200G`, quad Cortex-A7 `ARMv7`, `GICv2`, `MCT`, `Exynos UART2`)

---

## 1. Verdict, Effort Estimate, and Single Biggest Risk

- **Verdict:** **GO for `armv7` Mach-O toolchain (`clang-18` + `cctools-port` `ld64-957.1` built from source and verified on WSL Ubuntu with ZERO Apple SDK); Conditional GO overall for full XNU `xnu-4570.71.2` port.**
  - All 32-bit ARM kernel sources (`osfmk/arm/` — 92 files — and `pexpert/arm/` — 6 files) are present in `xnu-4570.71.2` (**VERIFIED**).
  - Our live **WSL Ubuntu Spike (#6)** proved three decisive facts (**VERIFIED**):
    1. `clang 18.1.3` (`--target=armv7-apple-ios10.0 -mkernel -nostdinc -msoft-float`) compiles `pexpert/gen/device_tree.c`, `pexpert/arm/pe_init.c`, `pe_serial.c`, and `pe_identify_machine.c` straight to `Mach-O armv7` objects (`exit=0`) using XNU's own headers (`osfmk`, `pexpert`, `bsd`, `libkern`, `iokit`, `osfmk/libsa`, `EXTERNAL_HEADERS`) + generated `config` headers.
    2. `ld64.lld 18.1.3` rejects 32-bit `-arch armv7` (`error: missing or unsupported -arch armv7`).
    3. **RESOLVED:** Building `apple-libdispatch` (`75d416fbffb9ef05e94559d193917ffb007c6f0d`) + `cctools-port` (`ef969083aecf77dee1814d6961a06b88af23edef`, `ld64-957.1`, upstream Apple `ld64` reference `f60a74eaa2c99585de1dc0f2820e7a9f8aaf522c`) from source on WSL Ubuntu succeeded **with zero Apple SDK**, and `~/j2-xnu-tools/bin/arm-apple-darwin11-ld` linked a valid static freestanding `armv7` Mach-O executable (`__TEXT` at `0x80000000`, `LC_UNIXTHREAD` `pc=0x80000fe4`, no `dyld`, `NOUNDEFS`).
  - Apple still **stripped `ARM` rules from `makedefs/MakeInc.def`** (`SUPPORTED_ARCH_CONFIGS := X86_64 X86_64H` only — **FROM SOURCE**), so `makedefs/`, `SETUP/*`, `mig`, and `libfirehose_kernel` stubs must be wired into a Linux cross-build driver (M3 stays paused pending review).
- **Revised Effort Estimate (`[GUESS]`, excluding M1–M2):**
  - **`[GUESS]` Linux cross-build wiring (`MakeInc.def` ARM restoration + `bootstrap_cmds`/`mig` + `SETUP/*` + `genassym` + `libfirehose_kernel` stub):** ~1.5–3 weeks (reduced risk now that both `clang-18` and `ld64-957.1` are built and working on WSL).
  - **`[GUESS]` Exynos 3475 `pexpert/arm` + `osfmk/arm` platform bring-up (`GICv2`, `MCT`, `UART2`):** ~3–6 weeks of kernel coding and early-boot debugging.
- **Single Biggest Remaining Risk:**
  - **Restoring `MakeInc.def` ARM kernel segment rules, `mig`/`genassym` host tooling, and Apple internal SDK bits (`libfirehose_kernel` / `bsd/kern/subr_log.c`)** rather than Mach-O linking itself (which is now solved on WSL Ubuntu via `ld64-957.1`).

---

## 1b. WSL Ubuntu Build Spike Observed Results (2026-12-06, `VERIFIED`)
- **Installed/Built Versions & Upstream Commits:**
  - `Ubuntu clang version 18.1.3 (1ubuntu1)`, `Ubuntu LLD 18.1.3` (`/usr/lib/llvm-18/bin/ld64.lld`), `QEMU emulator version 8.2.2`.
  - `cctools-port`: commit `ef969083aecf77dee1814d6961a06b88af23edef` (`https://github.com/tpoechtrager/cctools-port`) -> installed to `~/j2-xnu-tools/` (`arm-apple-darwin11-ld` = `ld64-957.1`, `arm-apple-darwin11-otool`, `libtool`, `nm`, `strip`, etc.).
  - `ld64` (upstream mirror checked): commit `f60a74eaa2c99585de1dc0f2820e7a9f8aaf522c` (`https://github.com/apple-oss-distributions/ld64`).
  - `apple-libdispatch`: commit `75d416fbffb9ef05e94559d193917ffb007c6f0d` (`https://github.com/tpoechtrager/apple-libdispatch`).
  - Built out-of-tree (`configure --target=arm-apple-darwin11 --disable-tapi-support --disable-xar-support`) after inspecting `usage_examples/ios_toolchain/build.sh` (skipped because it requires an Apple SDK), `cctools/configure.ac`, and `apple-libdispatch/CMakeLists.txt`. No prebuilt binaries and no Apple SDKs used.
- **Spike 6a (`clang 18` + `ld64-957.1` freestanding `armv7` Mach-O link):**
  - `ld64.lld 18.1.3`: **FAIL** (`missing or unsupported -arch armv7`).
  - `arm-apple-darwin11-ld -arch armv7 -static -e __start -pagezero_size 0x0 -segaddr __TEXT 0x80000000`: **PASS!** `file` reports `Mach-O armv7 executable, flags:<NOUNDEFS>`, `otool -hv -l` shows `MH_MAGIC ARM V7 EXECUTE`, `__TEXT vmaddr=0x80000000`, `LC_UNIXTHREAD pc=0x80000fe4`, zero `dyld` commands. Notice this proves our M2 Mach-O test stub pipeline end-to-end!
- **Spike 6b (`xnu-4570.71.2` compile test with `config/MASTER.arm` defines):**
  - **Real include paths only (`-Iosfmk -Ipexpert -Ibsd -Ilibkern -Iiokit -Iosfmk/libsa -IEXTERNAL_HEADERS`):** stopped only on config-generated headers (`debug.h`, `mach_kdp.h`) plus missing `assym.s`.
  - **With dummy config headers (`debug.h`, `mach_ldebug.h`, `mach_kdp.h`, `mach_assert.h`, `config_dtrace.h`, `meta_features.h`):**
    - **Compiled (`exit=0`) to `Mach-O armv7`:** `pexpert/gen/device_tree.c`, `pexpert/arm/pe_init.c`, `pexpert/arm/pe_serial.c`, `pexpert/arm/pe_identify_machine.c`.
    - **`osfmk/arm/cpuid.c` (`exit=1`):** missing generated header `mach_pagemap.h` (easily generated by `SETUP/config`).
    - **`osfmk/arm/arm_init.c` (`exit=1`):** builtin `printf` prototype mismatch in `pexpert/protos.h` (needs `-fno-builtin` / SDK `printf`) and `MACH_KERNEL_PRIVATE` config defines for `pmap.h`.
    - **`osfmk/arm/start.s`, `locore.s` (`exit=1`):** empty `assym.s` (requires `genassym` + `nm` step).

---

## 2. XNU Build System & Prerequisites Analysis (`FROM SOURCE` in `xnu-4570.71.2`)

Inspection of `Makefile`, `makedefs/MakeInc.top`, `makedefs/MakeInc.cmd`, `makedefs/MakeInc.def`, and `makedefs/MakeInc.kernel` shows the exact tools XNU invokes:

| Prerequisite | How XNU Uses It (`FROM SOURCE`) | Official Source URL | License / Redistributable? | Linux Difficulty & Notes |
|---|---|---|---|---|
| **Clang (`CC`/`CXX`/`AS`)** | `MakeInc.cmd:73-76`: `-arch`, `-mkernel`, `-fapple-kext`, `-nostdinc`, `-Weverything`, `-mwatchos-version-min` / `-miphoneos-version-min`. | `https://llvm.org` (Ubuntu pkg: `clang` `1:18.0`) | Apache-2.0 with LLVM Exception (**Yes**, redistributable) | **Easy–Medium:** `clang-18` exists in Ubuntu `apt`, supports `-target armv7-apple-darwin` / `-arch` via driver flags, though Apple-specific `-fapple-kext` / `-mkernel` / warning flags may need minor `MakeInc.def` tweaks. |
| **Mach-O Linker (`ld64` or `ld64.lld`)** | `MakeInc.def:326-345`: `-nostdlib`, `-fapple-kext`, `-Wl,-e,__start`, `-Wl,-sectalign,...`, `-Wl,-sectcreate,__PRELINK_TEXT,...`, `-Wl,-new_linker`, `-Wl,-pagezero_size,0x0`, `-Wl,-version_load_command`, `-Wl,-function_starts`, `-Wl,-headerpad,152`, `-Wl,-rename_section,...`, `-Wl,-no_zero_fill_sections`. | Apple `ld64`: `https://github.com/apple-oss-distributions/ld64` (or LLVM `lld`: `https://llvm.org`, Ubuntu pkg `lld` `1:18.0`; or `tpoechtrager/cctools-port`) | `ld64`: APSL 2.0 (`NOASSERTION` on GitHub); `lld`: Apache-2.0 w/ LLVM Exception (**Yes**) | **Hard:** GNU `ld` cannot link Mach-O. LLVM's `ld64.lld` (Mach-O backend) or `cctools-port` `ld64` is required. Custom flags like `-new_linker` and `-no_zero_fill_sections` may need `MakeInc.def` adjustments for `ld64.lld`. |
| **`cctools` (`libtool`, `strip`, `lipo`, `nm`, `nmedit`)** | `MakeInc.cmd:88-98, 115`, `MakeInc.kernel:69`: `strip`, `libtool` (static Mach-O archives), `lipo`, `nm`. | `https://github.com/apple-oss-distributions/cctools` (Linux port: `cctools-port`) | APSL 2.0 (`NOASSERTION` on GitHub) (**Yes** under APSL) | **Medium–Hard:** Must build `cctools-port` on Linux or map `llvm-strip`/`llvm-libtool-darwin`/`llvm-lipo`/`llvm-nm` from LLVM 18. |
| **`bootstrap_cmds` (`mig`, `migcom`)** | `MakeInc.cmd:79-85`: generates Mach IPC stubs from `.defs` files (`osfmk/mach/*.defs`, `osfmk/device/*.defs`). | `https://github.com/apple-oss-distributions/bootstrap_cmds` | APSL 2.0 (`NOASSERTION` on GitHub) (**Yes** under APSL) | **Medium:** Well-known Linux ports exist (e.g., Darling's `bootstrap_cmds`); requires `flex` and `bison` (already installed in WSL Ubuntu). |
| **`SETUP/*` host tools (`decomment`, `setsegname`, `kextsymboltool`, `replacecontents`, `installfile`, `config`)** | `MakeInc.cmd:143-149`, `SETUP/Makefile`: compiled with `HOST_CC` during build setup. | Bundled inside `xnu-4570.71.2/SETUP/` | APSL 2.0 (**Yes**) | **Easy–Medium:** Included in `xnu` source; needs minor Linux host header portability patches (e.g., `<mach-o/...>` from `EXTERNAL_HEADERS/`). |
| **`dtrace` (`ctfconvert`, `ctfmerge`, `ctf_insert`, `dtrace`)** | `MakeInc.cmd:105-113`, `MakeInc.def:432-525`, `MakeInc.kernel:71-80`. | `https://github.com/apple-oss-distributions/dtrace` | APSL / CDDL (`NOASSERTION` on GitHub) | **Hard if enabled, Easy to omit:** `MakeInc.def:516-525` disables `DO_CTFCONVERT` when `CTFCONVERT` is absent; omit `config_dtrace` and set `DO_CTFMERGE=0` for research bring-up. |
| **`AvailabilityVersions`** | Provides OS availability macros/plists for `installhdrs`. | `https://github.com/apple-oss-distributions/AvailabilityVersions` | Apple OSS (`None` SPDX on GitHub) | **Easy:** `xnu-4570.71.2/EXTERNAL_HEADERS/` already bundles `Availability.h`, `AvailabilityInternal.h`, `AvailabilityMacros.h`. |
| **`libdispatch` (`libfirehose_kernel.a` + `os/firehose_buffer_private.h`)** | `MakeInc.def:346`: `-L$(SDKROOT)/usr/local/lib/kernel -lfirehose_kernel`; `bsd/kern/subr_log.c:76`: `#include <os/firehose_buffer_private.h>`. | `https://github.com/apple-oss-distributions/libdispatch` | Apache-2.0 (**Yes**, redistributable) | **Medium:** Either compile kernel-side firehose from `libdispatch` (`os/firehose_buffer_private.h`) or stub `__firehose_buffer_create` / `__firehose_merge_updates` in `bsd/kern/subr_log.c`. |
| **Apple SDK (`SDKROOT` / `xcrun` / `device_map.db`)** | `MakeInc.cmd:32-67, 127-130`: `xcrun -sdk ...` resolves `SDKROOT`, `SDKVERSION`, `embedded_device_map`. | `https://developer.apple.com` (Xcode / iPhoneOS or WatchOS SDK) | **Proprietary Apple SLA (NOT redistributable)** | **Blocker for stock Makefiles:** On Linux, `xcrun`/`sw_vers`/`plutil`/`codesign` don't exist; `MakeInc.cmd` must be replaced with explicit tool paths. Any proprietary Apple SDK headers you need must be downloaded by you from Apple with your own account (never from third-party mirrors), or replaced by open-source `apple-oss-distributions` headers (`xnu` `installhdrs` + `libdispatch`). |

---

## 3. Adding a New Platform `EXYNOS3475` to `xnu-4570.71.2`

### A. Build Configuration Wiring (`FROM SOURCE`: `MakeInc.def`, `MakeInc.top`, `config/MASTER.arm`)
`xnu-4570.71.2` retains `config/MASTER.arm`, `config/*.arm.exports`, and `osfmk/conf/Makefile.arm`, but `makedefs/MakeInc.def` only defines `X86_64` and `X86_64H`. To add `EXYNOS3475` under `ARM`:
1. **`makedefs/MakeInc.def`:**
   - Add `ARM` to `SUPPORTED_ARCH_CONFIGS`.
   - Define `SUPPORTED_ARM_MACHINE_CONFIGS = EXYNOS3475` (and optionally `T8002` for reference).
   - Define `ARCH_FLAGS_ARM = -arch armv7` (or `-target armv7-apple-darwin` on Linux Clang), `CFLAGS_ARM = -D__arm__ -Darm -D__MACHO__=1 -msoft-float -mkernel` (note: `-D__ARM_ARCH_7A__` / `-march=armv7-a` rather than watchOS `armv7k` if targeting standard `armv7` soft-float ABI; **VERIFY** against `osfmk/arm/arch.h`), and `SFLAGS_ARM = $(CFLAGS_ARM)`.
   - Define `MACHINE_FLAGS_ARM_EXYNOS3475 = -DARM_BOARD_CONFIG_EXYNOS3475`.
   - Add `LDFLAGS_KERNEL_*ARM` based on `LDFLAGS_KERNEL_GEN` and ARM virtual/physical layout (`__TEXT`, `__DATA`, `__LAST`, `__HIB` / `KERNEL_TEXT_BASE` matching `osfmk/arm/arm_vm_init.c`).
2. **`makedefs/MakeInc.top`:**
   - Define `override DEFAULT_ARM_MACHINE_CONFIG := EXYNOS3475` and pass `TARGET_CONFIGS="DEVELOPMENT ARM EXYNOS3475"` explicitly (bypassing `EMBEDDED_DEVICE_MAP`).
3. **`config/MASTER.arm` & `osfmk/conf/files.arm` / `pexpert/conf/files.arm`:**
   - Initially disable `config_dtrace` (`DO_CTFCONVERT=0`, `DO_CTFMERGE=0`) and review `# <arm>` / `# <exynos3475>` options in `config/MASTER.arm` (e.g., `SLIDABLE=0` initially for deterministic fixed-base bring-up, `DEVELOPMENT` config).

### B. Required Platform Changes in `osfmk/arm` and `pexpert/arm` (`FROM SOURCE`)

1. **Board Header (`pexpert/pexpert/arm/board_config.h` & new `Exynos3475.h`):**
   - Add `#ifdef ARM_BOARD_CONFIG_EXYNOS3475`:
     - `#define ARMA7` (or define Cortex-A7 `ARMV7` features directly in `osfmk/arm/proc_reg.h` without forcing `CPU_ARCH_ARMv7k` if `armv7` userland compatibility is desired — see `osfmk/arm/cpuid.c:93-96` and `bsd/dev/arm/kern_machdep.c:103`).
     - Start with `#define __XNU_UP__` (single boot core CPU 0 for initial bring-up, later enabling SMP bring-up via Exynos PMU/sysram).
     - `#include <pexpert/arm/Exynos3475.h>` defining GICv2, MCT, and Exynos UART2 register offsets.
2. **Interrupt Controller — ARM GICv2 (`0x10C01000` GICD, `0x10C02000` GICC):**
   - `xnu-4570.71.2` only supports Apple's `AIC` / `PL192_VIC` (`pexpert/pexpert/arm/AIC.h`, `PL192_VIC.h`).
   - **`pexpert/arm/pe_identify_machine.c` (`pe_arm_map_interrupt_controller`):** Map `GICD` (`0x10C01000`, `0x1000`) and `GICC` (`0x10C02000`, `0x1000`), initialize distributor & CPU interface (`GICD_CTLR`, `GICC_PMR=0xFF`, `GICC_CTLR`), and route PPI/SPIs.
   - **`osfmk/arm/locore.s` (`fleh_irq` / `fleh_fiq_generic`) & `osfmk/arm/machine_routines.c` (`ml_init_interrupt`):** Acknowledge IRQ via `GICC_IAR`, dispatch `MCT` timer tick directly if timer IRQ, dispatch other IRQs via `cpu_data_ptr->interrupt_handler`, and write `GICC_EOIR` on exit.
3. **Timer — Exynos Multi-Core Timer (`MCT` `0x100B0000`, IRQ 134 / 138–141):**
   - Phase 1 proved Exynos 3475 uses `mct@100B0000` (`samsung,exynos4210-mct`) and has no ARM Generic Timer (`arm,armv7-timer`) node.
   - **`pexpert/arm/pe_identify_machine.c` (`pe_arm_init_timer`):** Map `0x100B0000` (`0x800`), start MCT global 64-bit free-running counter (`G_CNT_L`/`G_CNT_U` + `G_TCON`) and CPU0 local tick timer (`L0_TCNTB`/`L0_TCON`/`L0_INT_ENB`), and call `ml_init_timebase(args, &exynos3475_funcs, ...)`.
   - **`osfmk/arm/machine_routines_asm.s` (or C helpers in `pexpert/arm/`):** Implement `exynos3475_get_decrementer`, `exynos3475_set_decrementer`, `fleh_irq_exynos3475_mct` (clear `L0_INT_CSTAT`), and `ml_get_timebase()` reading MCT's 64-bit `G_CNT` (`L`/`U` wrap-safe read) for `mach_absolute_time()`.
4. **Serial Console — Exynos UART2 (`0x13820000`):**
   - **`pexpert/arm/pe_serial.c` & `pexpert/pexpert/arm/S3cUART.h`:** `pe_serial.c` already contains `#ifdef S3CUART` (`ln2410_uart_init` / `ln2410_putc`) using `0x00 ULCON`, `0x04 UCON`, `0x10 UTRSTAT`, `0x20 UTXH`, `0x24 URXH`, `0x28 UBRDIV` — matching Exynos 3475's UART register layout (`VERIFIED` against `sboot.bin` `0x23e00400`).
   - Update `pe_init_serial()` in `pe_serial.c` to map `"uart2"` / `"samsung,exynos3475-uart"` at `0x13820000` (from Apple DeviceTree `/arm-io/uart2`) and bind `gPESF` to the S3C UART functions.
5. **Early Video Console (`osfmk/console/video_console.c`, `pexpert/arm/pe_init.c`):**
   - `PE_init_platform()` + `PE_create_console()` already consume `boot_args->Video` (`v_baseAddr = 0x57e05000`, `v_width = 540`, `v_height = 960`, **`v_rowBytes = 2160`** [`VERIFIED` in Milestone 0 & `sboot.bin`], `v_depth = 32`) directly with zero hardware driver changes (`FROM SOURCE`). `pe_init.c:302` hardcodes `v_pixelFormat = "BBBBBBBBGGGGGGGGRRRRRRRR"` (`BGRA`/`BGRX`), which **matches** Milestone 0's `VERIFIED` `BGRA_8888` pixel order.
