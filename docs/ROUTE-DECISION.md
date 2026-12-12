# Target Route Decision (`SM-J200G` / Exynos 3475)

**Date:** 2026-12-12
**Status:** Standing decision accepted (`A1`: stay on `xnu-4570.71.2` / Darwin 17).
**Evidence provenance:** Direct PC-side clones and build/license inspections conducted 2026-12-11 (never copied into the repository).

---

## Evaluated Routes & Evidence

### a) Option A2 (`xnu-3789.70.16`, iOS 10.2-era tarball) — **DEAD**
- **[CONFIRMED]** Cloned `apple-oss-distributions/xnu` tag `xnu-3789.70.16` and ran `make ARCHS=armv7s -n`:
  - `osfmk/arm/` does **not** exist (`osfmk/` contains only `i386` and `x86_64`).
  - `pexpert/arm/` and `pexpert/pexpert/arm/board_config.h` do **not** exist (`pexpert/` contains only `i386`, `gen`, and `conf`).
  - `makedefs/MakeInc.def:12` declares `SUPPORTED_ARCH_CONFIGS := X86_64 X86_64H` (zero `ARM`/`ARM64` build support).
  - `make -n` immediately fails on missing `/usr/bin/xcrun`, missing `sw_vers`, missing Darwin `sysctl` keys (`hw.physicalcpu`, `hw.logicalcpu`, `hw.memsize`), and `MakeInc.cmd:326` arithmetic/wordlist error.
- Moving `4570 -> 3789` is neither a version bump nor a small build-system port; the public `3789` release omits the entire 32-bit ARM kernel implementation.

### b) Option B (Darwin 13 / `winocm` + iOS 7.1.2, `kOtusin/xnu-j1xlte` & `uniloader`) — **BLOCKED**
- **[CONFIRMED]** `kOtusin/xnu-j1xlte` (`xnu/j1xlte-source`) does **not** build standalone:
  - Missing external cross-Clang / Mach-O `ld64` / `mig` / `libcc_kext.a` / `Availability.h` SDK / `BUILD` generated headers; `MakeInc.def:253` hardcodes `-fuse-ld=/home/kotu/j1ios/ios7/j1/ld64-wrapper`; `MakeInc.def:226` invokes `xcodebuild` and `/usr/bin/xcrun`; neither `EXYNOS3475_J1` nor `EXYNOS3475_J1XLTE` is defined in `xnu/*/conf/MASTER.arm`; and `nokextd/` + `network-port/` live outside `xnu/`.
- **[CONFIRMED]** Licence incompatibility / ambiguity:
  - `kOtusin/uniloader` (`j1xlte` branch) is licensed under **GPL-2.0**.
  - `kOtusin/xnu-j1xlte`'s newly authored files carry **no reuse licence** (`LICENSE-NOTICE.md`: *"Newly authored port files without an explicit license notice are provided for inspection; no additional blanket license is asserted for those files"*).
  - Upstream `winocm` headers (`PlatformConfigs.h`, `boot.h`) carry a custom prior-notice clause.
  - Note also J1 vs J2 hardware differs in display panel (`480x800` `ea8061s` vs `540x960` `s6e88a0`) and sub-PMIC (`s2mu005` vs `sm5703`), and `xnu-j1xlte` carries only a stub touch driver while SM-J200G uses `Zinitix` (`bt532_ts_device`).

### c) `Garysss123/xnu-hd2` Licence Audit
- **[CONFIRMED]** `Garysss123/xnu-hd2` preserves **APSL 2.0** (`xnu/APPLE_LICENSE`, `xnu/LICENSE`) for the imported Apple XNU tree and upstream Apple IOKit families.
- **[CONFIRMED]** Newly authored HD2 port files (`pe_qsd8250_leo.c`, `IOS7Leo*`, etc.) without an explicit notice are **INSPECTION ONLY** (`LICENSE-NOTICE.md`: *"Newly authored port files without an explicit license notice are provided for inspection; no additional blanket license is asserted for those files"*).
- **Correction:** Any claim calling `xnu-hd2` or its new port files MIT or MIT/GPL dual-licensed is **false** and must not be repeated anywhere in this repository.

### d) `HTC-Leo-Revival-Project/xnu` Upstream Visibility
- **[CONFIRMED]** Direct HTTP/API checks (`curl -sI` and `/users/HTC-Leo-Revival-Project/repos`) return **HTTP 404 (Not Found)** for `https://github.com/HTC-Leo-Revival-Project/xnu`.
- **[UNKNOWN]** Whether the repository was deleted, renamed, or made private (and exact license terms beyond what downstream `Garysss123/xnu-hd2` and `lvyufeng/mi4-ios7` document) is unknown.

### e) `GT-I8190` iOS 6.1.3 Port (`L0nginusXXXL`)
- **[CONFIRMED]** The XDA showcase thread (`[CLOSED][PORT] iOS 6.1.3 for Samsung Galaxy S III Mini (GT-I8190)`) has released **no source code** and no public GitHub repository.
- **[UNKNOWN]** How `L0nginusXXXL` implements its Darwin-17-to-iOS-6 userland compatibility layer is unpublished and cannot be inspected.

---

## Standing Decision: Option A1 — Stay on `xnu-4570.71.2` (Darwin 17, `ARM_BOARD_CONFIG_EXYNOS3475`)

- **[CONFIRMED]** `xnu-4570.71.2` is the **only permissively licensed (APSL 2.0) Darwin tree with published 32-bit ARM source** (`osfmk/arm/`, `pexpert/arm/`), and our repo already compiles it reproducibly on Linux, passes QEMU tests, and runs cleanly on real SM-J200G hardware (`M3b.1`–`M3c.1`).
- **[CONFIRMED]** Clean-room architectural patterns for later stages (built-in HFS+ over custom storage, minimal AMFI/entitlements/AppleKeyStore/Sandbox shims, persistent log ring) are publicly demonstrated under MIT licence in `dipa-studio/ios-sweet` (though `xnu-4570` is older and avoids PAC/PPL/SSV).
- **[CONFIRMED]** Scope separation: the **iOS 10.3.3 (`armv7s`) userland compatibility layer** (`AMFI`/Sandbox/shared-cache/BSD root) blocks **`M3d`**, **not** `M3c.2` (`MCT` + `GIC-400` timer/interrupts) or `M3c.3` (CPU bring-up past `ml_get_max_cpus()`). Do **not** begin the `M3d` compatibility layer now; stay focused on `M3c.1b` -> `M3c.2` -> `M3c.3`.
