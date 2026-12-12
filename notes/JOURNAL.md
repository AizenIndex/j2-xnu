# J2-XNU Research Journal

Last updated: 2026-12-06T13:30:00+05:30

## Project Goal
Research port of Apple's open-source XNU kernel to the Samsung Galaxy J2 (`SM-J200G`).
Primary goal: boot XNU and print early boot messages to the screen.

## Phase 0: Environment Check (Completed)

### Host PC
- **OS:** Microsoft Windows 11 Pro (Version `10.0.26300`, 64-bit)
- **Available on Windows:**
  - `adb` (`C:\platform-tools\adb.exe`, Android Debug Bridge 1.0.41 / v36.0.2)
  - `fastboot` (`C:\platform-tools\fastboot.exe`)
  - `python` (`C:\Python314\python.exe`, Python 3.14.5)
  - `git` (`C:\Program Files\Git\cmd\git.exe`, git 2.56.0)
  - `tar` (`C:\WINDOWS\system32\tar.exe`), `curl.exe`, `java` (JDK 21), `7z` (`C:\Program Files\7-Zip\7z.exe`)
  - `wsl` (WSL 2 with `Ubuntu` distro)
- **Available inside WSL (`Ubuntu`):** `gcc`, `make`, `ld`, `as`, `objcopy`, `python3`, `git`
- **Missing (needed for later phases):**
  - Flashing tool for Samsung Download Mode: `odin` or `heimdall`
  - ARM cross-compiler / build tools in WSL: `arm-linux-gnueabi-gcc`, `arm-linux-gnueabihf-gcc`, `arm-none-eabi-gcc`, `clang`, `dtc`, `mkbootimg`, `lz4`

### Phone Connection & State
- **`adb devices -l`:** `<DEVICE_SERIAL> device product:j2ltedd model:SM_J200G device:j2lte transport_id:3`
- **Android Version:** `5.1.1` (SDK `22`, Build `LMY47X.J200GDCU2ARL1`, Security Patch `2017-08-01`)
- **Root Status:** Not rooted via `adb shell` (`uid=2000(shell)`, `ro.secure=1`, `ro.debuggable=0`, `ro.build.type=user`, SELinux `Enforcing`, no `su` in `/system/bin` or `/system/xbin`, `/sbin/su` permission denied, no root manager packages found).
  - Note: `ro.boot.warranty_bit=1` (Knox warranty bit is already tripped).
- **Battery:** `89%` (USB powered, 4132 mV, 34.2 C) — safe (>50%).

---

## Phase 1: Hardware Identification (Completed, Read-Only)

All raw dumps saved under `j2-xnu/device-info/`.

### Critical Correction to Working Hypothesis
- **SoC is NOT Spreadtrum.** The `SM-J200G` (`j2ltedd` / `j2lte`, India `INS` dual-SIM `SM-J200GZDHINS`) uses a **Samsung Exynos 3475** SoC (`ro.arch=exynos3475`, `ro.chipname=exynos3475`, `ro.board.platform=exynos3`, `Hardware: UNIVERSAL3475`, DT compatible `samsung,UNIVERSAL3475` / `samsung,exynos3475`).
- Note: Some other variants (e.g., Galaxy J1 2016 `SM-J120H` or Galaxy J2 `SM-J200H`) use Spreadtrum chips, whereas `SM-J200G` and Galaxy J1 2016 `SM-J120F` use Exynos 3475.

### Verified Hardware Details
- **CPU:** 4x ARM Cortex-A7 (`implementer: 0x41`, `part: 0xc07`, `variant: 0x0`, `revision: 3`)
- **Architecture & ISA:** 32-bit ARMv7 (`ARMv7 Processor rev 3 (v7l)`, `armeabi-v7a,armeabi`)
- **CPU Features:** `swp half thumb fastmult vfp edsp neon vfpv3 tls vfpv4 idiva idivt` (VFPv3/v4, NEON, hardware integer divide)
- **RAM:** 1 GB physical
  - `/proc/device-tree/memory/reg`: 4 banks starting at `0x20000000` (`0x10000000` + `0x10000000` + `0x10000000` + `0x0f500000` = `0x3f500000` bytes = ~1013 MB, `0x20000000..0x5f500000`; top ~11 MB reserved before Linux)
  - Linux `MemTotal`: `913900 kB` (~892 MB) + `524284 kB` `vnswap0`
- **Kernel:** `Linux version 3.10.9-15041099 (dpi@21HH1G21) (gcc version 4.8 (GCC) ) #1 SMP PREEMPT Wed Dec 19 21:15:05 KST 2018`
- **Bootloader:** `J200GDCU2ARL1` (`ro.boot.odin_download=1`, `ro.boot.warranty_bit=1`). `ro.oem_unlock_supported` and `ro.boot.flash.locked` are unset/blank; `settings get global oem_unlock_allowed` is `null` (Android 5.1.1 Samsung model without OEM unlock toggle).
- **Interrupt Controller:** ARM GICv2 (`interrupt-controller@10C00000`, `compatible: arm,cortex-a15-gic`)
  - `GICD`: `0x10c01000` (size `0x1000`), `GICC`: `0x10c02000` (size `0x1000`)
- **Timer:** Samsung Exynos Multi-Core Timer (`mct@100B0000`, `reg: 0x100b0000` size `0x800`, `compatible: samsung,exynos4210-mct`). `/proc/interrupts` shows `mct_comp_irq` (IRQ 134) and `mct_tick0..3` (IRQs 138-141) active; no `arm,armv7-timer` node is present.
- **UARTs:** `uart@13800000`, `uart@13810000`, `uart@13820000` (`samsung,exynos3475-uart`); `androidboot.sec_atd.tty=/dev/ttySAC2` (`0x13820000`, IRQ 455).
- **Display & Framebuffer:**
  - Controller: `decon_fb@14830000` (`samsung,exynos5-decon_driver`) + MIPI DSI `dsim@14800000` + panel `s6e88a0_qhd`
  - Resolution: `540x960` (qHD), density `240` dpi
  - Android `fb0` (after Linux re-init): `32` bpp, `stride=2176` bytes (`544` pixels * 4 bytes, Gralloc/SurfaceFlinger aligned `[540x960: 544, 1]`), `virtual_size=540,960`. **S-Boot handoff scanout:** `stride=2160` bytes (`540 * 4`, unpadded — `VERIFIED` in Milestone 0 & `sboot.bin` `0x23e13468`).
  - Bootloader framebuffer physical address: `0x57e05000` (verified in both `/proc/device-tree/chosen/bootargs` `s3cfb.bootloaderfb=0x57e05000` and `/proc/device-tree/decon_fb@14830000/bootloader_fb`: `[0x57e05000, 0x0, 0x0, 0x21c, 0x3c0, 0x0]`)
- **Other Key Peripherals:**
  - GPU: `mali@0x11400000` (`arm,mali`)
  - Storage: eMMC on `dwmmc0@13540000` (`samsung,exynos3475-dw-mshc`), 23 partitions (`mmcblk0p1..mmcblk0p23`) + `mmcblk0boot0/1/rpmb`
  - Modem: `SHANNON308` (`shmem@50000000`)
  - PMIC: `s2mpu04`, Charger/Fuelgauge: `sm5703`, Touch: `bt532_ts_device`, Audio: `cod3025`
- **Read-only gaps without root:** `/proc/iomem` and `/proc/cmdline` returned `Permission denied` (`chosen/bootargs` gave full kernel cmdline instead); `/proc/last_kmsg` and `/sys/fs/pstore` do not exist on this stock kernel; `/dev/block/mmcblk0p*` partitions are `root:root` `0600` (not readable via unprivileged `adb shell`).

### Comparison with Galaxy J1 (2016) from Reddit (`u/u_a_svo`)
- Public references to `u/u_a_svo`'s post `"iOS kernel booted on galaxy j1(16)"` note an Exynos-based ARMv7 Galaxy J1 (2016) (`SM-J120F` uses Exynos 3475 + Mali-T720 + 1 GB RAM) booted using an intermediary loader (`uniLoader`). (Note: the `SM-J120H` variant uses Spreadtrum SC9830 instead; exact J1 sub-model used by `u/u_a_svo` is not confirmed beyond Exynos ARMv7 + Mali-T720.)
- **Likely identical (if `SM-J120F`):** Exynos 3475 SoC, quad-core Cortex-A7 (ARMv7), 1 GB RAM, GICv2 at `0x10C00000`, Exynos MCT at `0x100B0000`, Exynos UARTs, DECON/DSIM display controller, Samsung bootloader / Odin flashing workflow.
- **Different:** Display panel & resolution (`540x960` `s6e88a0_qhd` on J2 vs `480x800` on J1), framebuffer address/stride, board peripherals/PMIC/touch IC, and partition sizes/offsets.

## Next Step
Phase 2 (Backup and recovery):
1. Locate official stock firmware for `SM-J200G` (`INS` / `J200GDCU2ARL1` or latest compatible `U2` binary).
2. Confirm flashing/recovery tool (`Odin` or `Heimdall`) and Download Mode entry.
3. Resolve how to read/back up partitions (`BOOT`, `RECOVERY`, `SYSTEM`, etc.) since `/dev/block/mmcblk0p*` are root-only under unprivileged `adb shell` (e.g., check if a custom recovery is already installed or how to safely dump partitions read-only).

---

## Phase 2 Audit & XNU 10.3.3 Verification (In Progress, Read-Only So Far)

### 1. Workspace & D: Drive Backup Audit
- **`device_full_backup_20261012/`** contains backups taken on 2026-10-23 right before `flash_stock.py` flashed Android 5.1.1 stock firmware:
  - `efs_current.img` (20 MiB) — EFS partition dump.
  - `recovery_current.img` & `recovery_before_stock_test.img` (15 MiB each, identical SHA-256 `5bf02625...`) — verified byte-for-byte prefix match with `D:\DEVICES\SM-J200G\SMj200G\CUSTOM ROMS\RECOVERY\twrp-3.6.2_9-0-j2lte.img.tar` (`recovery.img`, `11,104,256` bytes, rest zero-padded).
  - `boot_current.img`, `boot_before_stock_test.img`, `system_before_stock_test.img.gz`, `userdata_before_stock_test.img.gz` — these are **LineageOS 19.1** backups (NOT the stock 5.1.1 currently on the phone; `boot_current.img` has `cmdline: buildvariant=userdebug` and differs from stock `boot.img`).
  - `flash_stock.py` (2026-10-23 11:14) flashed `BOOT`, `SYSTEM`, `CACHE`, `HIDDEN` via TWRP and did **not** touch `RECOVERY`. Combined with `/sdcard/TWRP/.twrps` (timestamp `2026-10-28 00:20`), **TWRP 3.6.2_9-0 is almost certainly still installed on `RECOVERY` (`mmcblk0p11`)**.
- **`kernel_src/`** is a modified LineageOS/custom kernel tree (`ARM: dts: exynos3475-j2lte: set front_sensor_id to 302 (SR200)...`), NOT unmodified Samsung stock source.
- **`D:\DEVICES\SM-J200G\SMj200G\Stock Firmware\`** ALREADY holds the exact official Samsung stock firmware matching the phone's current build (`SAMFW.COM_SM-J200G_INS_J200GDCU2ARL1_fac.zip` + extracted `BL_`, `AP_`, `CP_`, `CSC_`, and `boot.img`/`system.raw.img`/`cache.raw.img`/`hidden.raw.img`).
- **`D:\DEVICES\SM-J200G\SMj200G\CUSTOM ROMS\TOOLS\Odin3_v3.14.4\Odin3_v3.14.4.exe`** ALREADY exists from the earlier project.
- All SHA-256 checksums saved in `j2-xnu/backups/CHECKSUMS.sha256` and recovery plan written to `j2-xnu/notes/RECOVERY.md`.

### 2. XNU Source Verification for iOS 10.3.3 (32-bit ARMv7)
- **Checked `https://github.com/apple-oss-distributions/xnu`:**
  - `xnu-3789.1.32` through `xnu-3789.70.16` (iOS 10 / macOS 10.12 Sierra era; cloned locally to `j2-xnu/src/xnu-3789.70.16`): **NO ARM code exists** (`osfmk/` contains only `i386` and `x86_64`; `pexpert/` contains only `i386`). Apple had not open-sourced ARM XNU yet in the `3789` releases.
  - **`xnu-4570.1.46` through `xnu-4570.71.2`** (macOS 10.13 High Sierra / iOS 11 / watchOS 4 era; also `xnu-4903.*`): **First Apple open-source XNU releases containing 32-bit ARM (`osfmk/arm/` — 92 files — and `pexpert/arm/` — 6 files).**
  - `pexpert/pexpert/arm/board_config.h` in `xnu-4570.71.2` defines `ARM_BOARD_CONFIG_S7002`, `ARM_BOARD_CONFIG_T8002` (`#define ARMA7`), and `ARM_BOARD_CONFIG_T8004` (`#define ARMA7`), plus `S3cUART.h` (Samsung S3C/Exynos-style UART).
  - Apple's open-source XNU tree does NOT include closed-source Apple kexts (`iokit/Drivers` is absent: no `AppleARMPE`, `AppleInterruptController`, `AppleMobileFileIntegrity`, `IOMobileFramebuffer`, storage, touch, or GPU drivers).
  - **Open Phase 2 items before Phase 3:**
    1. Test Download Mode PC↔phone communication (Odin3 vs Heimdall).
    2. Boot into Recovery (TWRP) read-only to confirm TWRP is live and dump the exact live `BOOT` (`mmcblk0p10`), `RECOVERY` (`mmcblk0p11`), and `PARAM` (`mmcblk0p9`) partitions if desired, verifying against `j2-xnu/backups/CHECKSUMS.sha256`.

### 3. XNU `xnu-4570.71.2` Architecture, ABI & Userland Findings (Verified in Local Clone)
- **Cloned:** `j2-xnu/src/xnu-4570.71.2` (`tag xnu-4570.71.2`, commit `925687e1592f2ca08052622e35d1f61df4ad3c85`).
- **32-bit ARM targets in `xnu-4570.71.2` (`pexpert/pexpert/arm/board_config.h`):**
  - `ARM_BOARD_CONFIG_S7002`, `ARM_BOARD_CONFIG_T8002`, `ARM_BOARD_CONFIG_T8004` — all define `ARMA7` (Apple Watch S1/S2/S3 Cortex-A7 platforms).
  - In `osfmk/arm/proc_reg.h` (`#if defined(ARMA7)`): `__ARM_ARCH__ = 7`, `__ARM_SUB_ARCH__ = CPU_ARCH_ARMv7k` (`0xb`), `__ARM_VMSA__ = 7`, `__ARM_VFP__ = 3`, `__ARM_SMP__ = 1` (unless `__XNU_UP__`).
  - In `osfmk/arm/cpuid.h`: `#define CPU_ARCH_ARMv7k 0xb /* ARMv7 for Cortex A7 */` and `#define CPU_PART_CORTEXA7 0xC07`.
  - **Cortex-A7 hardware match:** SM-J200G's Cortex-A7 (`implementer 0x41`, `part 0xC07`, `VFPv3`/`VFPv4`, `NEON`, `idiva`/`idivt`) satisfies `armv7`, `armv7k`, and `armv7s` ISA features (though `armv7k` uses watchOS hard-float/ABI conventions).
  - **Crucial `grade_binary()` ABI check (`bsd/dev/arm/kern_machdep.c:100-108`):**
    - When `hostsubtype == CPU_SUBTYPE_ARM_V7K` (as set by `ARMA7`), `grade_binary()` **ONLY accepts `CPU_SUBTYPE_ARM_V7K`** ("For Cortex A7, accept v7k only due to differing ABI") — it rejects `armv7` and `armv7s` binaries!
    - When `hostsubtype == CPU_SUBTYPE_ARM_V7` (the fallback in `osfmk/arm/cpuid.c:96` if `__ARM_SUB_ARCH__` is not overridden to `CPU_ARCH_ARMv7k`), `grade_binary()` accepts `ARM_V7`, `V6`, `V5TEJ`, `V4T`, and `ARM_ALL`.
  - **Page size & commpage (`osfmk/mach/arm/vm_param.h`, `osfmk/arm/commpage/commpage.c`):**
    - Kernel `PAGE_SHIFT_CONST = 12` (4 KB) for `__arm__`.
    - `_COMM_PAGE_USER_PAGE_SHIFT_32` is `PAGE_SHIFT` (4 KB) unless `(__ARM_ARCH_7K__ >= 2) && defined(PLATFORM_WatchOS)` (which uses 16 KB).
  - **Userland reality check:** Apple did not ship a 32-bit iOS 11 (`xnu-4570`) userland; only watchOS 4 (`armv7k`) ran 32-bit on `xnu-4570`. Running iOS 10.3.3 (`armv7`/`armv7s`) userland on `xnu-4570` would require building XNU with `CPU_SUBTYPE_ARM_V7` (or patching `grade_binary()`), disabling/stubbing code-signing (`AMFI` kext is closed-source), supplying a ramdisk + platform drivers, and bridging Darwin 16 vs 17 userland/commpage expectations. Minimal self-compiled static Mach-O `armv7` test binaries (`DEVELOPMENT`/`DEBUG` kernels allow static `MH_EXECUTE` per `mach_loader.c:656-659`) are far more realistic than full iOS 10.3.3 SpringBoard/UI.

### 4. Bootloader Custom-Boot Evidence from Workspace
- `boot_patched_cam.img` was built by `bootimg_tool.py` (`ANDROID!`, `page_size=2048`, `k_addr=0x10008000`, `r_addr=0x11000000`, `tags_addr=0x10000100`, Samsung `DTBH` table `442368` bytes, XZ ramdisk, no `SEANDROIDENFORCE` appended).
- `boot_before_stock_test.img` (dumped from `/dev/block/mmcblk0p10` on 2026-10-23) matches `boot_patched_cam.img` byte-for-byte for the first `7,131,136` bytes, proving that custom image was actually on `BOOT` and booted to `sys.boot_completed=1` (`BOOT_LOOP_FIX_SUMMARY.md`).
- Workspace scripts show TWRP `dd` (`flash_stock.py`: `adb exec-in "dd of=/dev/block/mmcblk0p10..."`) AND Odin `.tar.md5` packaging (`boot_patched_cam.tar.md5`). TWRP `dd` bypasses Odin transfer checks, so whether Odin accepts a `boot.img` without `SEANDROIDENFORCE` is still to be verified in Phase 3.

---

## Step-by-Step Checklist (Phase 2 -> Phase 3)

- [ ] **2.1 [PC + PHYSICAL, READ-ONLY]** Open `Odin3_v3.14.4.exe` (no files loaded, never press Start), boot phone into Download Mode, verify `COM` / `Added!!`, then exit Download Mode cleanly.
- [ ] **2.2 [PHYSICAL + ADB, READ-ONLY]** Boot phone into Recovery Mode (TWRP), select **"Keep Read Only"** (do NOT swipe to allow modifications, do NOT mount system/data RW, do NOT wipe/install).
- [ ] **2.3 [READ-ONLY]** Verify TWRP `adb` root access and dump live `BOOT` (`mmcblk0p10`), `RECOVERY` (`mmcblk0p11`), `PARAM` (`mmcblk0p9`), `BOTA0` (`mmcblk0p1`), `BOTA1` (`mmcblk0p2`) to `j2-xnu/backups/` with SHA-256 checksums; compare `BOOT` against stock `boot.img` and `RECOVERY` against `recovery_current.img`. Reboot to Android.
- [ ] **2.4** User confirms Phase 2 backups are complete and verified.
- [ ] **3.1 [PC ONLY]** Download unmodified official Samsung `SM-J200G` kernel source (`opensource.samsung.com`, matching `J200GDCU2ARL1` / `3.10.9-15041099`), set up ARM cross-compiler (`arm-linux-gnueabi-gcc` / `clang`) + `dtc` in WSL Ubuntu.
- [ ] **3.2 [PC ONLY]** Build stock kernel from official source, package with `bootimg_tool.py` into `j2-xnu/src/` (`boot-stock-rebuilt.img` + `.tar.md5`).
- [ ] **3.3 [WRITES TO PHONE — REQUIRES "GO"]** Flash test stock-rebuilt `boot.img` to `BOOT` (`mmcblk0p10`) via Odin (or TWRP `dd`), verify it boots, inspect early boot output (`dmesg` / `pstore` / `ramoops` / framebuffer console).
- [ ] **3.4 [WRITES TO PHONE — REQUIRES "GO"]** Restore verified original `BOOT` backup (`mmcblk0p10`) and confirm stock boot works cleanly.
- [ ] **3.5 [PC ONLY]** Design & prepare **Phase 4 Proposal** (loader/shim wrapping Mach-O `xnu-4570.71.2` + Apple `boot_args` + flattened DeviceTree inside Samsung `ANDROID!` `boot.img`, plus Exynos 3475 GICv2/MCT/UART board support). Stop and review before building XNU.

---

## Phase 2 Read-Only Dumps & S-Boot Analysis (Completed)

### 1. Live TWRP Read-Only Partition Dumps (Verified MATCH)
Booted TWRP (`Keep Read Only`), streamed 1:1 dumps via `adb exec-out dd` to `j2-xnu/backups/`, verified `sha256sum` on phone == PC SHA-256, then rebooted normally to Android (`sys.boot_completed=1`):
- `BOOT.img` (`mmcblk0p10`): `13,631,488` bytes — SHA-256 `e60235fd98f57962ca8d8a64ea3d0a6944f3b31694e73a4c74e9779210fcdb65` (first `7,614,752` bytes match `Stock Firmware/extracted/boot.img` byte-for-byte).
- `RECOVERY.img` (`mmcblk0p11`): `15,728,640` bytes — SHA-256 `5bf02625376250b0489abecaf17404a4040576677165efab807706127404b66d` (exact match with `recovery_current.img` = TWRP 3.6.2_9-0).
- `PARAM.img` (`mmcblk0p9`): `8,388,608` bytes — SHA-256 `578cc0bacf6f6951028f373699cd85661f96d5e46a14d552675148abb34dd191`.
- `BOTA0.img` (`mmcblk0p1`): `4,194,304` bytes — SHA-256 `bb9f8df61474d25e71fa00722318cd387396ca1736605e1248821cc0de3d3af8` (all zeros).
- `BOTA1.img` (`mmcblk0p2`): `4,194,304` bytes — SHA-256 `bb9f8df61474d25e71fa00722318cd387396ca1736605e1248821cc0de3d3af8` (all zeros).
- `EFS`: Earlier `device_full_backup_20261012/efs_current.img` verified valid ext4 (`0xef53`, `20,971,520` bytes), so `EFS` was not re-dumped.

### 2. S-Boot Analysis (`BL_J200GDCU2ARL1...tar.md5` -> `sboot.bin`)
`BOTA0`/`BOTA1` on `mmcblk0p1`/`p2` are empty 0-filled OTA staging partitions; Samsung Exynos S-Boot lives in eMMC `mmcblk0boot0`, and the matching `sboot.bin` (`1,411,344` bytes) from `BL_J200GDCU2ARL1_CL15041099_QB21163031_REV00_user_low_ship.tar.md5` was analyzed read-only:
- **Verified from `sboot.bin` + M1 hardware photos (`VERIFIED`):**
  - `load_kernel` loads the `ANDROID!` boot image into DRAM at **`0x20007800`**, so `boot_img_hdr` sits at `0x20007800..0x20007FFF` and the kernel payload starts at **`0x20008000`** (`PC=0x20008000` `[VERIFIED]` on M0 & M1).
  - Ramdisk copy target is **`0x22000000`**, with S-Boot enforcing `r_size <= 0x01E00000` (`30 MiB`, `0x23e04c28` -> `Invalid RAMDISK LENGTH!`, `[FROM SOURCE]` — matches `[0x22000000, 0x23E00000)` directly below S-Boot `0x23E00000`).
  - Jump address stored at `0x23e509a0` is **`0x20008000`** (`"Starting kernel at 0x%x..."` -> `blx r3`).
  - Entry registers (`[VERIFIED]` on M0 & M1): **`r0 = 0x00000000`**, **`r1 = 0x00001F45`** (`[VERIFIED]` numeric value from `[r6 + 0x24]`; **`[GUESS]`** that `0x1F45` is Samsung's Exynos 3475 machine ID — not found in `kernel_src` `mach-types` or `sboot.bin` literals), **`r2 = 0x21F00000`** (expanded FDT v17, `87,823` B = `0x1570F`), `CPSR = 0x600001D3` (`SVC`, `A/I/F` masked), `SCTLR = 0x00C5187F` (`M=1, A=1, C=1, Z=1, I=1, V=0, TRE=0`), `VBAR = 0x23E00000`, `SP = 0x23EEC038` (consistent with S-Boot `.text` at `0x23E00000` / `BASE = 0x23DF8800`), `TTBR0 = 0x240FC000` (`TTBCR.N = 0`), `DACR = 0x0000FFFF`, `ACTLR = 0x00006040`, `CPACR = 0x00000000`, `TTBR1 = 0x2000406A` (unused when `N=0`).
  - Display: `sboot.bin` (`0x23e1e1ec..0x23e1e318`, `0x23e54928`) initializes `DECON` (`0x14830000`) Window 0 only, single-buffered, continuous video mode (`dsi_mode=0, psr_mode=0, trig_mode=0`) at **`0x57E05000`**, **`540x960`**, `BGRA_8888`, **`stride = 2160`** bytes (`[VERIFIED]` on M0 & M1).
  - Note on `2oglevel=4` (`[VERIFIED]`): `chosen/bootargs` printed `console=ram 2oglevel=4 ...` matching live `device-info/dt_summary.txt`; `j2-xnu/backups/PARAM.img` at `0x700228` literally stores `"console=ram 2oglevel=4"` (while slot `0x428` has `"console=ram loglevel=4"`), confirming our M1 font/parser rendered the literal bytes from `PARAM`.
- **Corrected vs earlier Phase 2 notes (`[VERIFIED]`):** Earlier assumption that S-Boot `0x23e002f4` disables caches before kernel entry was false (`SCTLR = 0x00C5187F` has `M=1, C=1, I=1` on entry); S-Boot cleans/flushes caches without disabling MMU/C/I before jumping.

---

## Milestone 0 (Before Any XNU Work)
- [ ] **M0.1 [PC ONLY]** Install `gcc-arm-none-eabi` (and `binutils-arm-none-eabi`) in WSL Ubuntu, write minimal position-independent ARMv7 bare-metal payload (`j2-xnu/src/milestone0/`):
  - Capture entry `PC` (load address), `r0`, `r1`, `r2` on entry.
  - Ensure interrupts disabled (`cpsid if`) and check/disable MMU/D-cache cleanly if needed.
  - (a) Fill `540x960` framebuffer (`0x57e05000`, 32 bpp; initially tried `2176`, corrected to S-Boot's actual `2160`-byte stride for M1+) with a solid color.
  - (b) Transmit test characters to Exynos UART2 (`0x13820000`, `UTXH2` at `+0x20`, polling `UTRSTAT2` at `+0x10`).
  - (c) Render entry `PC` and `r0`, `r1`, `r2` as hex digits on screen using an embedded 8x8 bitmap font, then loop in `wfe`.
- [ ] **M0.2 [PC ONLY]** Package `hello.bin` in the kernel (`zImage`) slot of an Android `boot.img` using `bootimg_tool.py`, reusing the stock `boot.img-dtb` (`DTBH`) and a tiny empty/dummy ramdisk so S-Boot boots it cleanly, and create an Odin `.tar.md5`.
- [ ] **M0.3 [WRITES TO PHONE — REQUIRES "GO"]** Flash ONLY the `BOOT` partition (`mmcblk0p10`) with `boot-hello.img` (never touching `RECOVERY`, `EFS`, `PARAM`, `BOTA0/1`, or `BL`), observe screen/result.
- [ ] **M0.4 [WRITES TO PHONE — REQUIRES "GO"]** Restore verified `j2-xnu/backups/BOOT.img` to `mmcblk0p10` (via TWRP or Odin) and confirm normal Android boot.

---

## Updated Master Plan & Checklist (M0 -> M4)

### Step 1: Dump eMMC Hardware Boot Partitions (Read-Only)
- [x] Run `adb reboot recovery` (2026-12-06).
- [ ] User taps "Keep Read Only" in TWRP.
- [ ] Dump `mmcblk0boot0` and `mmcblk0boot1` read-only via `dd` (never touching `force_ro=1`), verify phone vs. PC SHA-256, add to `j2-xnu/backups/CHECKSUMS.sha256`.
- [ ] Search `mmcblk0boot0` for `sboot.bin` (SHA-256 `83fdcc65...2b96`), report offset and full match (or diagnose if missing).
- [ ] Reboot to Android and verify `sys.boot_completed=1`.

### Step 2: Build Milestone 0 (`hello.bin`) & Recovery Packages (PC Only)
- [ ] Install `gcc-arm-none-eabi` and `binutils-arm-none-eabi` from Ubuntu repos; record versions.
- [ ] Build position-independent ARMv7 `hello.bin` (DRAW FIRST -> UART SECOND, bounded waits, legal PL1 regs only, 3 RGB color bands + white border, 4x+ 8x8 hex dump of `PC`, `R0`, `R1`, `R2`, `CPSR`, `SCTLR`, `MIDR`, `MPIDR`, `[R2]` + `DTB OK/BAD`, `DCCMVAC`/`DSB` if `SCTLR.C=1`, UART2 `HELLO J2\r\n`, `wfe` loop).
- [ ] Package `boot-hello.img` and `boot-hello.tar.md5` via `bootimg_tool.py` (stock `DTBH`, small valid ramdisk, no `SEANDROIDENFORCE`, size <= `13,631,488` bytes).
- [ ] Build & verify `stock-boot.tar.md5` from official `Stock Firmware/extracted/boot.img` (confirming SHA-256 matches first `7,614,752` bytes of `j2-xnu/backups/BOOT.img`).
- [ ] Disassemble final `hello.bin` and verify no stores outside framebuffer, UART2, and own stack.

### Step 3: Rehearse Recovery (`[GATE — WRITES TO PHONE]`) — `[DONE]`
- [x] Flash `stock-boot.tar.md5` via Odin (`AP` slot only, Re-Partition OFF, no PIT, Auto Reboot + F. Reset Time ON). — **PASS, Android booted normally (`sys.boot_completed=1`, `LMY47X.J200GDCU2ARL1`)**.
- [x] Verify Android boots (`sys.boot_completed=1`) and re-dump `BOOT` read-only to confirm first `7,614,752` bytes match official `boot.img`. — **VERIFIED (`b655dc95216d90e4153c5734f866650b636a8bb12915f29299bc00d0f004c44b`)**.

### Step 4: Flash Milestone 0 (`[GATE — WRITES TO PHONE]`) — `[DONE]`
- [x] In TWRP (no read-write mount), write ONLY `boot-hello.img` to `/dev/block/mmcblk0p10` (`BOOT`) via `dd`, `sync`, and verify read-back SHA-256 (`4efd6013...abb2` prefix, `3e096bcb...c193b` full partition, tail unchanged).
- [x] Reboot normally, wait 30 seconds, photograph screen. — **MILESTONE 0 EXECUTED ON PHONE (`PC=0x20008000`, `SP=0x2000CC30`, `BGRA_8888`, `stride=2160`, `CPSR=0x600001D3`, `SCTLR=0x00C5187F`)**.

### Step 5: Interpret M0 Result & Restore Stock BOOT (`[GATE — WRITES TO PHONE]`)
- [x] Classify outcome (`[VERIFIED]`): Bands + 10 hex lines ran natively (`PC=0x20008000`, `SP=0x2000CC30`, `BGRA_8888`, DECON `stride=2160`, `CPSR=0x600001D3` SVC, `SCTLR=0x00C5187F` with `M=1, A=1, C=1, I=1, V=0`, `[R2]=0xEDFE0DD0`).
- [x] Restore stock `BOOT` (`stock-boot.tar.md5` via Odin) and confirm `"PASS, Android booted normally"` (`sys.boot_completed=1`, `LMY47X.J200GDCU2ARL1`, live `BOOT` prefix `VERIFIED`).

### Step 6 / M1 Checklist (Gated Flash Plan)
- [x] **M1 Build & PC Verification (`[VERIFIED]`):** Clear `SCTLR.A` after capturing entry state and installing static 32-byte aligned `VBAR` (`m1_vectors`); add GOT self-check, 9 top-left `16x16` Stage Markers, `stride=2160` orthogonal test pattern, CP15 register dump, defensive TTBR0 L1 walker, defensive FDT parser, `test_m1_host` + QEMU Cortex-A7 pass, zero unaligned accesses in `m1.disasm`.
- [ ] **M1.1 `[GATE — WRITES TO PHONE]` Flash `boot-m1.img` first:**
  1. [x] Boot TWRP (`adb reboot recovery`), verify `by-name/BOOT` -> `/dev/block/mmcblk0p10`, `13631488` B, starts with `ANDROID!`.
  2. [x] Read-only `BOOT` dump to `BOOT_post_step5_m1pre.img` (`0835a47da1324a50937d2830df925ead9ae83ca19bc0cd4af37d6c9870f9cf25`, phone==PC): first `7,614,752` B **MATCH** stock `boot.img` (`b655dc95216d90e4153c5734f866650b636a8bb12915f29299bc00d0f004c44b`).
  3. [x] Recomputed expected full-partition SHA-256 from fresh live dump: **`8c05bb5edc4c7e74c5f36b4143fbfc6a1e50f5d3a32137dfe71eca123d7a825c`** (differs from `53421c00...25131` only in unused tail bytes `7,614,976..11,094,031`, now `0x00`).
  4. [x] Asked user for `"go"`, wrote `131,072` B to `mmcblk0p10`, `sync`, and passed 3-way verification (`b894e491...25b01` prefix exact match, `8c05bb5e...a825c` phone==PC full-part match, tail unchanged vs `BOOT_post_step5_m1pre.img`).
  5. [x] Reboot > System (no buttons), wait 30s, take 2 straight-on photos (full screen + text closeup). — **M1 SUCCESS ON PHONE!**
- [x] **M1.2 Interpret M1 Photos (`[VERIFIED]`):** All 9 Stage Markers present, crisp `stride=2160` border/grid/cyan stripe, `00C5187F -> 00C5187D`, all CP15 registers decoded, `TTBR0` 1 MB ID sections (`20008000`/`13820000`/`10C01000`/`100B0000` Strongly-Ordered `T0C0B0X0`, `57E05000` Write-Through `T0C1B0X0`), DTB v17 `87823` B, `MEM [0..3]` & `decon_fb` verified (`RAM_MAP.md` written). Restore stock `BOOT` via Odin or enter TWRP Read-Only for fault/M1b session.
- [ ] **M1.3 `[GATE — SEPARATE FLASH]` Panic Screen Proof (`boot-m1-fault-dabt.img`):** Next gated flash (`-dabt` only; `-undef`/`-pabt` skipped unless `-dabt` warrants another trip). Wait for user `"go"` after TWRP read-only `BOOT` check + recomputed full-partition hash (`1c81f72f8bfbfc4e435b5f94aae789e34ce3b9b59bfdec7a8a2c26c3260b8b9e` expected over `BOOT_m1_readback.img`).
- [ ] **M1b `[BUILT & QEMU-VERIFIED; GATE BEFORE PHONE]` (`boot-m1b.img`):** Full run-length `TTBR0` map + `/reserved-memory` & all depth-1 DT nodes + **MMU-OFF test (`Marker 10`, `"MMU OFF OK SCTLR=..."`)**; wait for user `"go"` after M1b TWRP preflight.

### Post-M1 Roadmap (Every Write to Phone Gated; Effort Estimates Are `[GUESS]`)
- [ ] **M2 (Mach-O Loader — Design Complete in `notes/M2_DESIGN.md`):** Kernel in ramdisk slot (`0x22000000`, `<=30 MiB` S-Boot cap, `<=13 MiB` `BOOT` flash), load segments to `[0x30001000..)` (`physBase=0x30000000`, `memSize=0x20000000` avoiding Bank 0/`shmem`/FB/TZ), build Apple DT (verified with `pexpert/gen/device_tree.c`) + `boot_args` (`deviceTreeP` as VA), run M1b MMU-off teardown, boot `armv7` stub printing `reached kernel`. (`[GUESS]` Effort: medium; Risk: low-medium.)
- [ ] **M3 (Build XNU `xnu-4570.71.2` + Exynos 3475 Platform):** Compile ARMv7 XNU (`clang-18` + `cctools-port` `ld64`, paused until user reviews spike), implement Exynos 3475 platform layer (`GICv2` `0x10C01000`/`0x10C02000`, `MCT` `0x100B0000`, `UART2` `0x13820000`), document toolchain & licenses; exit test: compiles and links. (`[GUESS]` Effort: high — see `XNU_BUILD_FEASIBILITY.md`; Risk: medium-high.)
- [ ] **M4 (Boot XNU):** Boot XNU through loader and iterate on early boot log; exit test: kernel prints boot log on screen and stays running. (`[GATE — WRITES TO PHONE]` for each test flash.) (`[GUESS]` Effort: high; Risk: low-medium with verified `BOOT` recovery.)

---

## Step 1 Completed (2026-12-06)
- **[VERIFIED]** Dumped `mmcblk0boot0` (`4,194,304` bytes, `force_ro=1` untouched, SHA-256 `3d66c86a7d38462a1ed2776580a5d6bcf242264b1961aa0cc2c87ac20ad6e569`) and `mmcblk0boot1` (`4,194,304` bytes, all zeros, SHA-256 `bb9f8df61474d25e71fa00722318cd387396ca1736605e1248821cc0de3d3af8`). Phone and PC SHA-256 matched 100%.
- **[VERIFIED]** `sboot.bin` (`1,411,344` bytes, SHA-256 `83fdcc65d70002921bbe65f0de051cf9efa05ad24ab56190fe1ed754d9172b96`) is present **byte-for-byte** in `mmcblk0boot0` starting at offset `0x0` (`0x000000..0x158910`).
- **[VERIFIED / GUESS]** `mmcblk0boot0` non-zero regions: `0x000000..0x071000` (BL1 `0x0`, EPBL/BL2 `0x1c00`, S-Boot main `0x7800` — VERIFIED), `0x0d8000..0x158910` (`t-base-PK-Exynos3475` TrustZone + trailing signature — VERIFIED), `0x1ff000..0x200000` (`SM-J200G` / `SYSMAGIC000K` bootloader metadata — GUESS for exact purpose).
- **[VERIFIED]** Rebooted back to Android (`sys.boot_completed=1`).
- **[VERIFIED]** DECON DT flags (`decon_fb@14830000`): `dsi_mode=0`, `psr_mode=0`, `trig_mode=0` (video mode; continuous scanout from `0x57e05000`).

---

## Step 2 Completed: Milestone 0 Build & Verification (2026-12-06)

### Toolchain Versions (Ubuntu Noble Official Repos)
- `gcc-arm-none-eabi`: `15:13.2.rel1-2` (`arm-none-eabi-gcc` `13.2.1 20231009`)
- `binutils-arm-none-eabi`: `2.42-1ubuntu1+23` (`GNU objdump` `2.42`)

### Pixel Byte-Order Reference Table (Words Written Little-Endian to `0x57e05000`)
- Top band (`y=4..319`): `0xFF0000FF` -> bytes `[0xFF, 0x00, 0x00, 0xFF]`
- Middle band (`y=320..639`): `0xFF00FF00` -> bytes `[0x00, 0xFF, 0x00, 0xFF]`
- Bottom band (`y=640..955`): `0xFFFF0000` -> bytes `[0x00, 0x00, 0xFF, 0xFF]`
- **Result decoder:**
  - Top **Red**, Middle **Green**, Bottom **Blue** -> `RGBA_8888` / `RGBX_8888` (B0=R, B1=G, B2=B, B3=A/X)
  - Top **Blue**, Middle **Green**, Bottom **Red** -> `BGRA_8888` / `BGRX_8888` (B0=B, B1=G, B2=R, B3=A/X)
  - Top **Blue**, Middle **Magenta**, Bottom **Cyan** -> `XRGB_8888` (or dark/transparent if `ARGB_8888` alpha=0 on middle/bottom)
  - Top **Red**, Middle **Magenta**, Bottom **Yellow** -> `XBGR_8888`

### Disassembly Audit (`j2-xnu/src/milestone0/hello.disasm` & `hello.readelf`)
- **[VERIFIED]** `hello.bin` size: `3,044` bytes (`0xbe4`), `.bss` + 4 KB stack `0xbf0..0x1bf0`. Zero `.rodata`, zero `.data`, zero ELF relocations.
- **[VERIFIED]** Entry (`0x00`..`0x30`): `b entry_real`, ARM zImage magic `0x016f2818` at `0x24`, `_image_end - _start` (`0xbe4`) at `0x2c`; `cpsid aif`; captures `PC` via `sub r3, pc, #60`; reads only `CPSR`, `SCTLR`, `MIDR`, `MPIDR`; sets `sp = _start + 0x1bf0`.
- **[VERIFIED]** Safety on `[R2]`: checks `(r2 & 3) == 0` and `0x20000000 <= r2 < 0x5F500000` before `ldreq r7, [r1]`.
- **[VERIFIED]** Store instruction audit (all 780 lines read):
  - Historical M0 `hello.c` pixel loops wrote within `0x57e05000 .. 0x58003000` (`960 * 2176` test assumption; S-Boot DECON hardware actually scans `960 * 2160` bytes `0x57e05000..0x57fff400` — corrected to `2160` for M1/M2/XNU).
  - `if (SCTLR & 4)` runs `DCCMVAC` + `DSB SY` over `0x57e05000 .. 0x58003000`.
  - UART2 writes strictly to `0x13820020` (`UTXH2`) after bounded `100,000`-iteration poll of `0x13820010` (`UTRSTAT2` bit 2).
  - All other `str`/`strh`/`strb`/`push`/`stm` instructions target `sp` (`_start + 0xbf0..0x1bf0`).
  - Ends in `wfe; b halt_loop` with no watchdog/PMIC/clock writes and no jumps to external addresses.

### Output Artifacts & Checksums
- `j2-xnu/backups/stock-boot.tar.md5` (`7,618,609` bytes, SHA-256 `1fa9a73b8cf4cf8ccad78e6612ab1f13e7aca06d7bcaa3dbf857e6ded3e42e06`): contains `boot.img` (`7,614,752` bytes, SHA-256 `b655dc95216d90e4153c5734f866650b636a8bb12915f29299bc00d0f004c44b` — verified byte-for-byte match with first `7,614,752` bytes of `backups/BOOT.img`), MD5 trailer `22ab5d8c8540b52e94b6d89506f19428  stock-boot.tar`.
- `j2-xnu/src/milestone0/boot-hello.img` (`98,304` bytes, SHA-256 `d17dc289219090e1d9d3cbdf051662f66fb9e4bf03b3355764b82d888ce63ee1`): `ANDROID!`, `page_size=2048`, `k_size=3044`, `k_addr=0x10008000`, `r_size=90`, `r_addr=0x11000000`, `tags_addr=0x10000100`, `dt_size=90112` (`DTBH` preserved), `board=SYSMAGIC000K`, no `SEANDROIDENFORCE`.
- `j2-xnu/src/milestone0/boot-hello.tar.md5` (`102,449` bytes, SHA-256 `66a08b0b7ff9183822741485eb03d7cf15fc44f7b4c6becfd0a1823195f0d6f4`): contains `boot.img` matching `boot-hello.img`, MD5 trailer `f1770d5532b7ac1cb19bd2e4f10e41d8  boot-hello.tar`.
- Note: `bootimg_tool.py`'s `make_odin_tar()` was NOT used because line 239 omits the MD5 digest from the trailer; `.tar.md5` files were built directly with Python `tarfile` + Samsung MD5 trailer and verified by re-reading and re-hashing.

### Milestone 0 Stack Fix & Rebuild (2026-12-06)
- **Bug fixed:** Original `hello.bin` (`3,044` B) put `.bss` stack at `_start+0xbf0..0x1bf0`, which overflowed past the 2-page (`4,096` B) kernel slot into the ramdisk/DTBH area in RAM (`0x20009000+`).
- **Fix:** Added explicit 16 KB zero-filled `.stack_pad` (`0x0c30..0x4c30`, `16,384` bytes) emitted directly into `hello.bin` (`19,504` bytes total, `zImage` end marker `0x4c30`), with 8-byte-aligned `_stack_top = _start + 0x4c30` (`0x2000CC30` at `0x20008000`) computed from `adr`-captured `PC`, and added `SP  =0xXXXXXXXX` as line 2 on screen (11 lines total, `y=240..640`, dark backdrop `y=224..692`).
- **RAM layout when S-Boot loads `boot-hello.img` (`114,688` B) at `0x20007800` (`FROM SOURCE` in `sboot.bin`):**
  - Header (`2,048` B): `0x20007800 .. 0x20008000`
  - Kernel pages (`20,480` B = `10` pages, `k_size=19,504`): `0x20008000 .. 0x2000d000` (code `0x20008000..0x20008c2c`, 16 KB stack `0x20008c30..0x2000cc30`, zero padding `0x2000cc30..0x2000d000`)
  - Ramdisk page (`2,048` B, `r_size=90`): `0x2000d000 .. 0x2000d800` (copied by S-Boot to `0x22000000..0x2200005a`)
  - Stock `DTBH` (`90,112` B = `44` pages): `0x2000d800 .. 0x20023800`
- **UART2 (`0x13820000`) check (`FROM SOURCE` in `sboot.bin`):** `0x23e00400..0x23e00434` in `sboot.bin` writes `ULCON2=3`, `UCON2=0x3c5`, `UFCON2`, `UBRDIV2=0x1a`, `UDIVSLOT2=2`, and `'O'` to `UTXH2` (`0x13820020`). Whether UART2 remains clocked/unmuted in retail `debug_level=0x4f4c` when jumping to kernel is a **GUESS**; screen drawing runs FIRST and UART polling is bounded to `100,000` iterations so a silent/ungated UART cannot hang.
- **Re-audit (`hello.disasm`, 798 lines) — VERIFIED:** Zero relocations, zero stores outside `0x57e05000..0x58003000` (framebuffer), `0x13820020` (UART2), and `0x20008c30..0x2000cc30` (stack).
- **Updated Checksums:**
  - `hello.bin` (`19,504` B): `b8dae0c1782140376f5c48e38762cee7b2bc295dff0c1df913ee6aaeb7b60362`
  - `boot-hello.img` (`114,688` B): `4efd6013b7ae04a56336cc654bb8178a55d4afbcfaaf10baf3663c253924abb2`
  - `boot-hello.tar.md5` (`122,929` B): `d01caf3bbabb1bee67c2babee043d479827512909a15a97335c7ac84e75ecc74`

### Part B Color Byte-Order Math Table (Verified Against `hello.c`)
`hello.c` writes three 32-bit little-endian words to `0x57e05000`:
- Top band (`y=4..319`): `0xFF0000FFu` -> memory bytes `[B0=0xFF, B1=0x00, B2=0x00, B3=0xFF]`
- Middle band (`y=320..639`): `0xFF00FF00u` -> memory bytes `[B0=0x00, B1=0xFF, B2=0x00, B3=0xFF]`
- Bottom band (`y=640..955`): `0xFFFF0000u` -> memory bytes `[B0=0x00, B1=0x00, B2=0xFF, B3=0xFF]`

| Format (memory byte order `[B0,B1,B2,B3]`) | Top `[FF,00,00,FF]` | Middle `[00,FF,00,FF]` | Bottom `[00,00,FF,FF]` |
|---|---|---|---|
| `RGBA_8888` (`R,G,B,A`) | **Red** (`255,0,0,255`) | **Green** (`0,255,0,255`) | **Blue** (`0,0,255,255`) |
| `RGBX_8888` (`R,G,B,X`) | **Red** (`255,0,0`) | **Green** (`0,255,0`) | **Blue** (`0,0,255`) |
| `BGRA_8888` (`B,G,R,A`) | **Blue** (`255,0,0,255`) | **Green** (`0,255,0,255`) | **Red** (`0,0,255,255`) |
| `BGRX_8888` (`B,G,R,X`) | **Blue** (`255,0,0`) | **Green** (`0,255,0`) | **Red** (`0,0,255`) |
| `XRGB_8888` (`X,R,G,B`) | **Blue** (`R=0,G=0,B=255`) | **Magenta** (`R=255,G=0,B=255`) | **Cyan** (`R=0,G=255,B=255`) |
| `ARGB_8888` (`A,R,G,B`) | **Blue** (`A=255,R=0,G=0,B=255`) | **Black/Dark** (`A=0,R=255,G=0,B=255`) | **Black/Dark** (`A=0,R=0,G=255,B=255`) |
| `XBGR_8888` (`X,B,G,R`) | **Red** (`B=0,G=0,R=255`) | **Magenta** (`B=255,G=0,R=255`) | **Yellow** (`B=0,G=255,R=255`) |
| `ABGR_8888` (`A,B,G,R`) | **Red** (`A=255,B=0,G=0,R=255`) | **Black/Dark** (`A=0,B=255,G=0,R=255`) | **Black/Dark** (`A=0,B=0,G=255,R=255`) |

- Note on Part F: Completed PC-only build feasibility research in `j2-xnu/notes/XNU_BUILD_FEASIBILITY.md`.

---

## Step 3 & Part A Completed, Part B Preflight Ready (2026-12-06)
- **[VERIFIED] Odin Step 3 Result:** User reported `PASS, Android booted normally`; ADB confirmed `<DEVICE_SERIAL>`, `sys.boot_completed=1`, `ro.build.display.id=LMY47X.J200GDCU2ARL1`.
- **[VERIFIED] Part A TWRP Read-Only BOOT Verification:**
  - Rebooted via `adb reboot recovery` into TWRP (`recovery`, `/system` not mounted).
  - Re-dumped `/dev/block/mmcblk0p10` (`13,631,488` bytes) to `j2-xnu/backups/BOOT_post_step3.img`.
  - Phone `sha256sum` and PC SHA-256 both equal `eea61aa2a2d9ed93e688e8ca576d3d5138e7b15deb9e80615bf54e9d8f8ea57d` (`[MATCH]`).
  - First `7,614,752` bytes SHA-256: `b655dc95216d90e4153c5734f866650b636a8bb12915f29299bc00d0f004c44b` — exact byte-for-byte match against both `stock-boot.tar.md5:boot.img` and `D:\DEVICES\SM-J200G\SMj200G\Stock Firmware\extracted\boot.img`.
  - Tail note: `BOOT_post_step3.img[7614752:]` differs from pre-Odin `backups/BOOT.img`, so the expected full-partition SHA-256 after overlaying `boot-hello.img` (`114,688` B) onto the live partition is `3e096bcb0bb7171d88c5ca684410e667ed946b2830999a1e443a8c9ac4ec193b`.
- **[VERIFIED] Part B Read-Only Preflight (Phone Still in Same TWRP Session):**
  - Pushed `boot-hello.img` (`114,688` B) to TWRP RAM `/tmp/boot-hello.img`; phone `sha256sum`: `4efd6013b7ae04a56336cc654bb8178a55d4afbcfaaf10baf3663c253924abb2` (`[MATCH]`).
  - `readlink -f /dev/block/platform/13540000.dwmmc0/by-name/BOOT` -> `/dev/block/mmcblk0p10`.
  - `blockdev --getsize64 /dev/block/mmcblk0p10` -> `13631488`.
  - First 8 bytes of `/dev/block/mmcblk0p10` -> `ANDROID!`.

## Part E Pre-Work: M2 XNU Handoff & DeviceTree Findings (`FROM SOURCE`) + M1/M2 Ordering
- **`boot_args` (`pexpert/pexpert/arm/boot.h`):** Use `Revision = 2` (`kBootArgsRevision2`), `Version = 2` (`kBootArgsVersion2`), `virtBase = 0x80000000` (matches `vm_kernel_slide = gVirtBase - 0x80000000` in `arm_vm_init.c:495`), `physBase = 0x20000000`, `memSize`, `topOfKernelData` (page-aligned physical scratch area after kernel+DT where `start.s` clears/uses `10` pages = `40 KB` for boot/CPU L1+L2 tables), `Video` (`0x57e05000`, `2160`, `540`, `960`, `32`), `machineType`, `deviceTreeP`, `deviceTreeLength`, `CommandLine[256]`, `bootFlags`, `memSizeActual`.
- **Entry Handoff (`osfmk/arm/start.s:86-155`):**
  - Enter `_start` in `SVC` mode, interrupts disabled, MMU off (or flat `V=P`), **`r0` = physical pointer to `boot_args`** (`start.s` reads `BA_PHYS_BASE`, `BA_VIRT_BASE`, `BA_MEM_SIZE`, `BA_TOP_OF_KERNEL_DATA` via physical loads before enabling MMU).
  - `start.s` configures `TTBR0`/`TTBR1`/`TTBCR`, maps `V=P` trampoline + virtual kernel + `0xFFFF0000` `HIGH_EXC_VECTORS`, cleans D-cache, enables `MMU | DCACHE | ICACHE | PREDIC | HIGHVEC | AFE | TRE` + VFP, switches `r0` to virtual address, and jumps to `arm_init(args)`.
- **Apple DeviceTree Format (`pexpert/pexpert/device_tree.h`, `pexpert/gen/device_tree.c`):**
  - Not Linux FDT (`0xd00dfeed`). Each node is `DeviceTreeNode { uint32_t nProperties, nChildren; }` followed by `nProperties` structs `DeviceTreeNodeProperty { char name[32]; uint32_t length; }` (+ value padded to 4-byte boundary), then `nChildren` child subtrees recursively. Every node needs a `"name"` property.
- **Required Early Nodes/Properties (`assert`/`panic` if absent):**
  - Root (`"device-tree"`: `"name"`, `"target-type"`, `"model"` — `pe_init.c:318-328`).
  - `/cpus` + `/cpus/cpu0` (`"name"`, `"state"="running"`, `"reg"=0`, `"timebase-frequency"`, `"clock-frequency"` — `machine_routines.c:446-467`, `pe_identify_machine.c:109-185`).
  - `/defaults` (`assert` in `pmap.c:2723`; `"pmap-io-granule"`/`"pmap-io-ranges"` may be omitted initially so `pmap_compute_io_rgns` returns `0`).
  - `/chosen` (`pe_init.c:80,336`) and `/arm-io` (`"name"`, `"device_type"`, `"ranges"`, plus child `"interrupt-controller"="master"`, `"device_type"="timer"`, and `"uart2"`/`"boot-console"` — `pe_identify_machine.c:232-243,541-562`, `pe_serial.c:761-787`).
- **M1 / M2 / Build-Spike Ordering:**
  1. **M1 first (after M0 succeeds):** Framebuffer scrolling console + `printf` + UART2 + `VBAR` exception vectors (`UNDEF`/`PABT`/`DABT` register dump) + S-Boot FDT memory-map printer, unit-tested in `qemu-system-arm` before flashing. Gives crash diagnostics needed for everything after.
  2. **XNU Build Spike (PC-only, parallel with M1):** Install `clang`, `lld` (`ld64.lld`), `llvm`, `qemu-system-arm` in WSL Ubuntu; test linking a freestanding `armv7` Mach-O stub (produces M2's `"reached kernel"` test payload) and building XNU's `SETUP/` + `bootstrap_cmds` (`mig`) + one `osfmk/arm/` object to de-risk M3 early.
  3. **M2 second (using M1 runtime + Build-Spike Mach-O stub):** Implement Mach-O segment loader + Apple DeviceTree builder + `boot_args` builder, verify layout clear of framebuffer (`0x57e05000..0x58003000`) and S-Boot regions, then boot `"reached kernel"` stub.

---

## Step 4 Completed: Milestone 0 Flashed to `BOOT` (`mmcblk0p10`) & Verified (2026-12-06)
- **[VERIFIED] Pre-write preflight (TWRP awake on `<DEVICE_SERIAL>`):** `/tmp/boot-hello.img` SHA-256 `4efd6013b7ae04a56336cc654bb8178a55d4afbcfaaf10baf3663c253924abb2`; `by-name/BOOT` -> `/dev/block/mmcblk0p10` (`13,631,488` bytes, starts with `ANDROID!`).
- **[VERIFIED] Write:** `dd if=/tmp/boot-hello.img of=/dev/block/mmcblk0p10 bs=65536; sync` copied `114,688` bytes.
- **[VERIFIED] Post-write three-way verification:**
  1. First `114,688` bytes of `/dev/block/mmcblk0p10` SHA-256: `4efd6013b7ae04a56336cc654bb8178a55d4afbcfaaf10baf3663c253924abb2` (`prefix exact match: True`).
  2. Full `13,631,488`-byte partition SHA-256 (phone `sha256sum` AND PC read-back `j2-xnu/backups/BOOT_step4_readback.img`): `3e096bcb0bb7171d88c5ca684410e667ed946b2830999a1e443a8c9ac4ec193b`.
  3. Tail bytes (`114,688..13,631,488`) compared against `BOOT_post_step3.img`: `tail unchanged: True`.
- **[VERIFIED] WSL Ubuntu Build-Spike & QEMU Tools Installed (Official Ubuntu `noble` Repos):**
  - `clang`: `Ubuntu clang version 18.1.3 (1ubuntu1)`
  - `lld`: `Ubuntu LLD 18.1.3` (`/usr/bin/ld64.lld-18`, `/usr/lib/llvm-18/bin/ld64.lld`)
  - `llvm`: `Ubuntu LLVM version 18.1.3` (`/usr/bin/llvm-nm`, `/usr/lib/llvm-18/bin/llvm-libtool-darwin`)
  - `qemu-system-arm`: `QEMU emulator version 8.2.2 (Debian 1:8.2.2+ds-0ubuntu1.20)`

---

## Step 5 / Part D: Milestone 0 Photo Decoded & Verified (2026-12-06)
- **[VERIFIED] Bare-Metal Execution:** Phone screen showed Top Blue, Middle Green (with black box + 10 lines of white sheared 4x text), Bottom Red — **Milestone 0 ran natively after S-Boot handoff**.
- **[VERIFIED] Pixel Format & Stride Disagreement:**
  - Bands (Top Blue `[FF,00,00,FF]`, Middle Green `[00,FF,00,FF]`, Bottom Red `[00,00,FF,FF]`) prove DECON uses **`BGRA_8888` / `BGRX_8888`** (`pe_init.c:302` `"BBBBBBBBGGGGGGGGRRRRRRRR"` matches).
  - **FLAGGED DISAGREEMENT:** Border & text sheared diagonally at `+4` px/row (`7.11` wraps across `960` rows), proving **S-Boot DECON scanout stride is `2160` bytes (`540 * 4`, unpadded)**, NOT Linux's `2176` (`544 * 4`). Projective rectification + `2160`-stride unshearing recovered all 10 drawn hex lines cleanly.
- **[VERIFIED] Line-by-Line Register Decode (from unsheared photo):**
  - `PC   = 0x20008000` (matches layout table; S-Boot loads image at `0x20007800`, jumps to `0x20008000` — **upgraded to VERIFIED**)
  - `SP   = 0x2000CC30` (`0x20008000 + 0x4C30`, inside our 16 KB `.stack_pad` `0x20008C30..0x2000CC30`)
  - `R0   = 0x00000000` (**upgraded to VERIFIED**)
  - `R1   = 0x00001F45` (`[VERIFIED]` observed register value `8005`; **`[GUESS]`** that `0x1F45` is Samsung's Exynos 3475 machine ID — not present in `mach-types` or `sboot.bin` literals, loaded dynamically from `[r6 + 0x24]`)
  - `R2   = 0x21F00000` (physical FDT address — **VERIFIED**)
  - `CPSR = 0x600001D3` (Flags `N=0,Z=1,C=1,V=0`, `I=1,F=1,A=1` masked, **Mode `0x13` = SVC**, NOT HYP `0x1A`)
  - `SCTLR = 0x00C5187F` (**`M=1` MMU ON**, **`A=1` Alignment fault ON**, **`C=1` D-cache ON**, `Z=1` Branch pred ON, **`I=1` I-cache ON**, **`V=0` Low/VBAR vectors** — flags prior S-Boot cache-off assumption as wrong; loader must cleanly disable MMU + D-cache before XNU `_start`!)
  - `MIDR = 0x410FC073` (ARM `0x41`, Cortex-A7 `0xC07` r0p3)
  - `MPIDR = 0x80000000` (CPU 0, MP extensions active)
  - `[R2] = 0xEDFE0DD0` (valid FDT magic `0xD00DFEED` at `0x21F00000`)
  - Line 11 (`DTB :OK`) omitted: `hello.disasm:664` (`0xa10`) emitted unaligned `strhne r2, [sp, #17]` (odd address) which faulted on **`SCTLR.A = 1`** right after line 10, proving alignment faults are armed at handoff (use `-mno-unaligned-access` / clear `SCTLR.A` + install `VBAR` handler in M1).

### S-Boot `2160`-Byte Stride Cross-Check (`FROM SOURCE`)
- In `sboot.bin` (`0x23e54928`), the display descriptor holds `{ width = 0x21c (540), height = 0x3c0 (960), fb = 0x57e05000 }`.
- Both `putpixel` (`0x23e13458..0x23e13470`: `mla r1, ip, r1, r0` -> `str r2, [r3, r1, lsl #2]`) and rect fill (`0x23e13490..0x23e134b8`: `lsl r4, r4, #2` = `540 * 4 = 2160`) step rows by exact `540` pixels (`2160` bytes).
- **Why Android differs:** `j2-xnu/device-info/sf_format.txt` (`[ 540x 960: 544,  1]`) and `display_fb0.txt` (`stride = 2176`) reflect Android Gralloc/Mali alignment (padding 540 pixels up to 544 pixels = 16 px / 64 B) applied only after Linux's `14830000.decon_fb` driver takes over.

### Learnings & Planned Handoff to XNU `_start` (`[PLAN]`, NOT `[VERIFIED]`)
- **Verified S-Boot Entry State (`0x600001D3` / `0x00C5187F`):**
  1. **MMU ON (`SCTLR.M = 1`):** S-Boot enables page tables (`TTBR0`); **loader must turn `SCTLR.M` OFF** before XNU `osfmk/arm/start.s`, because `start.s` reads physical `boot_args` (`r0`), builds fresh `TTBR0`/`TTBR1` tables at `args->topOfKernelData` (`40 KB`), and assumes MMU is off until `start.s:366`.
  2. **D-cache ON (`SCTLR.C = 1`):** Clean & invalidate all D-cache lines by set/way (PoC) BEFORE turning MMU/C off so loader writes (Mach-O segments, `boot_args`, Apple DT) are visible in DRAM when MMU is disabled.
  3. **I-cache ON (`SCTLR.I = 1`) + Branch Pred (`SCTLR.Z = 1`):** Invalidate I-cache + branch predictor (`ICIALLU`, `BPIALL`) after loading executable Mach-O segments and after clearing `M`/`C`/`I`.
  4. **Alignment Checking ON (`SCTLR.A = 1`):** Must clear `SCTLR.A` cleanly (or pass `-mno-unaligned-access` everywhere); XNU `start.s:358` explicitly runs `bic r11, r11, #SCTLR_ALIGN`.
  5. **Low Vectors (`SCTLR.V = 0`):** Safe to redirect `VBAR` (`c12, c0, 0`) in M1/M2; XNU `start.s:360` sets `SCTLR_HIGHVEC` (`0xFFFF0000`) itself once page tables are active.
  6. **Supervisor Mode (`CPSR[4:0] = 0x13`) & Masked Interrupts (`I=1, F=1, A=1`):** Directly satisfies XNU `_start` entry requirements (`svc` mode, interrupts disabled); no HYP->SVC switch needed.
- **`[PLAN]` Safe MMU/Cache Shutdown Sequence (from identity-mapped `VA == PA` code, M2):**
  1. Ensure the currently executing trampoline page and `boot_args`/kernel pointers are identity-mapped (`VA == PA` — to be verified by M1's `TTBR0` walk).
  2. `cpsid aif` (ensure IRQ, FIQ, async aborts masked).
  3. Clean & invalidate L1 D-cache by set/way (read `CLIDR`/`CCSIDR`, loop `DCCISW` `p15, 0, rt, c7, c14, 2`), then `dsb sy`.
  4. Read `SCTLR`, clear `M` (`bit 0`), `C` (`bit 2`), `I` (`bit 12`), `Z` (`bit 11`) (keep `A=0`), write `SCTLR`, then `dsb sy; isb`.
  5. Invalidate I-cache (`ICIALLU` `p15, 0, r0, c7, c5, 0`), branch predictor (`BPIALL` `p15, 0, r0, c7, c5, 6`), and unified TLBs (`TLBIALL` `p15, 0, r0, c8, c7, 0`), then `dsb sy; isb`.
  6. Set `r0 = physical &boot_args`, `r1 = 0`, and `bx` directly to XNU physical `_start`.

---

## M1 Build, Tests, Audit & Packaged Images (2026-12-06, PC-Only)
- **[VERIFIED] Saved M0 unsheared reconstructions & transcription:** `j2-xnu/notes/milestone0/TRANSCRIPTION.md` + 6 PNGs (`rectified.png`, `unsheared_2160.png`, `unsheared_text.png`, `unsheared_text2.png`, `pc_sp_zoom.png`, `r2_cpsr_zoom.png`).
- **[VERIFIED] M1 Source & Init Order (`j2-xnu/src/m1/`):**
  - Single constant `FB_STRIDE = 2160u` (`540 * 4`), `BGRA_8888`, 2 px white border + 64 px orthogonal grid + right cyan vertical stripe + 32 px white ticks.
  - Entry order (`m1_start.S`): (1) capture `PC/SP/R0-R2/CPSR/SCTLR/VBAR` -> zero `.bss` -> relocate `.got` -> GOT self-check (`load_base <= got0 < load_base + img_size`; solid red top band + halt if failed) -> **Stage Marker 1**; (2) install **static 32-byte aligned `m1_vectors`** (`0x2a0`, not runtime-copied) into `VBAR` -> **Stage Marker 2**; (3) clear `SCTLR.A` (bit 1) with `dsb sy; isb`, keeping `M/C/I/V` unchanged -> **Stage Marker 3**; (4) draw test pattern -> **Stage Marker 4**; (5) console clear (`y>=24`) -> **Stage Marker 5**; (6) read & dump CP15 (`MIDR`, `MPIDR`, `TTBR0`, `TTBCR`, `DACR`, `CONTEXTIDR`, and risky TrustZone/NSACR-governed `ACTLR`, `CPACR`, `TTBR1`) behind live `VBAR` -> **Stage Marker 6**; (7) read-only `TTBR0`/`TTBR1` L1 page-table walk -> **Stage Marker 7**; (8) defensive FDT parser -> **Stage Marker 8**; (9) `M1 DONE` -> **Stage Marker 9**.
  - **Stage Marker Key (`16x16` solid squares, top-left `y=4..19`, `x=6+(n-1)*20`, each cleaned to D-cache immediately):**
    - `1` White (`Entry + GOT check OK`) | `2` Yellow (`VBAR vectors live`) | `3` Orange (`SCTLR.A cleared`) | `4` Cyan (`Test pattern drawn`) | `5` Green (`Console up`) | `6` Blue (`CP15 dump done`) | `7` Magenta (`TTBR0 walk done`) | `8` Teal (`FDT parsed`) | `9` Lime (`M1 DONE`).
- **[VERIFIED] Disassembly & ELF Audit (`m1.disasm` & `m1.elf`):**
  - `Halfword insns: 0`, `Odd-offset non-byte ldr/str: 0` (no unaligned accesses).
  - `m1_vectors` at offset `0x02a0` (32-byte aligned static table in `.text`), `.got` at `0x2e64..0x2e74` (`.got[0]=0x3c0` = `dcache_clean_range`), `PROGBITS` `.stack_pad` (`24,576` B = `16 KB` main + `8 KB` panic), total `m1.bin = 36,472` B (`18` pages).
- **[VERIFIED] Host Unit Tests & QEMU Cortex-A7 Test:**
  - `test_m1_host`: `ALL M1 HOST UNIT TESTS PASSED` (`m1_fmt`, valid/corrupt/unaligned/out-of-range FDT, synthetic MMU L1 decoder, `m1_got_entry_valid` bounds).
  - `qemu-system-arm -M virt -cpu cortex-a7`: `QEMU_M1 CONSOLE OK STRIDE=2160 GOT_CHK=1`, `SCROLL_LINE 00..59`, `QEMU_BORDER_AND_MARKERS_OK=1`, `QEMU_PANIC EXC=1 LR=4001033C` (caught UNDEF via `VBAR`).
- **[VERIFIED] Updated Packaged M1 Boot Images (`131,072` B each, stock `DTBH` preserved, `90` B ramdisk, no `SEANDROIDENFORCE`, expected full-partition SHA-256 overlaid on `BOOT_post_step3.img`):**
  - `boot-m1.img` (`FAULT_TEST=0`, `k_size=36472`): `b894e491decb9ef0c133ce7b428773e433f821df6e06824960516fbe0ec25b01`, full-partition `53421c0027d9829674173d965d8b31c1e3c36cc00202d25097fd7758e4f25131`.
  - `boot-m1-fault-dabt.img` (`FAULT_TEST=2`, Data Abort `0xF0000000`, `k_size=36488`): `5705aa1426aaf458ca6b123751a84c43d337c09529c5bd7c4d48bb2601dd93fc`, full-partition `4ae147e2a94b8ab9e468abb1acc70e771ec76c45643d7128690adebbde5b592a`.
  - `boot-m1-fault-undef.img` (`FAULT_TEST=1`, Undef, `k_size=36472`): `4439e3c7f269f9fdadff73981b575866fc15ea3418192be9480aba7c3a495a8a`, full-partition `44ac4d819800d6b3e99369f6b839f37d53d4c4d315dfba78479402dfa79bff6e`.
  - `boot-m1-fault-pabt.img` (`FAULT_TEST=3`, Prefetch Abort `0xF0000000`, `k_size=36480`): `ed1e29bab5929e76f2cdacc74f78f1de3483e3b7f7594afc941e3d4b89937276`, full-partition `9a1fc02fb80ae63e83efeeec844d8825627d58a099887ad5e6bce02f5fe85ab2`.
- **[VERIFIED] XNU Build Spike (`cctools-port` `ld64-957.1` from source on WSL Ubuntu, zero Apple SDK):**
  - Source commits: `cctools-port` `ef969083aecf77dee1814d6961a06b88af23edef`, `ld64` `f60a74eaa2c99585de1dc0f2820e7a9f8aaf522c`, `apple-libdispatch` `75d416fbffb9ef05e94559d193917ffb007c6f0d`.
  - Installed tools to `~/j2-xnu-tools/` (`arm-apple-darwin11-ld` `ld64-957.1`, `arm-apple-darwin11-otool`, `libtool`, `nm`, `strip`, etc.; `LLVM version 18.1.3` LTO).
  - Linked freestanding `armv7` Mach-O executable (`clang --target=armv7-apple-ios10.0 -marm -ffreestanding -nostdlib -O2` -> `arm-apple-darwin11-ld -arch armv7 -static -e __start -pagezero_size 0x0 -segaddr __TEXT 0x80000000`):
    - `file`: `Mach-O armv7 executable, flags:<NOUNDEFS>`.
    - `otool -hv -l`: `MH_MAGIC`, `ARM V7`, `EXECUTE`, `LC_SEGMENT __TEXT vmaddr 0x80000000`, `LC_UNIXTHREAD` (`pc 0x80000fe4`), zero `dyld` commands. Becomes M2's `"reached kernel"` test stub once enhanced.

---

## M1 TWRP Read-Only `BOOT` Check & Tail Difference Explained (2026-12-06)
- **[VERIFIED] Android boot & TWRP session:** `<DEVICE_SERIAL>` confirmed `sys.boot_completed=1`, `LMY47X.J200GDCU2ARL1`, rebooted to TWRP (`recovery`, `/system` not mounted).
- **[VERIFIED] Fresh live `BOOT` read-only dump (`j2-xnu/backups/BOOT_post_step5_m1pre.img`):**
  - Phone `sha256sum` == PC SHA-256 = `0835a47da1324a50937d2830df925ead9ae83ca19bc0cd4af37d6c9870f9cf25`.
  - First `7,614,752` bytes SHA-256 = `b655dc95216d90e4153c5734f866650b636a8bb12915f29299bc00d0f004c44b` (**exact match** to stock `boot.img`).
  - Bytes `0..7,614,975` are identical to `BOOT_post_step3.img`.
  - **Why full-partition hash differs (`8c05bb5e...` vs `53421c00...`):** Bytes `7,614,976..11,094,031` (unused space past stock `boot.img`) were old pre-Step-3 data in `BOOT_post_step3.img`, whereas after the Step 5 Odin restore those unused trailing blocks (`7,614,976..13,631,488`) are `0x00`.
  - **Recomputed Expected M1 Full-Partition SHA-256:** `8c05bb5edc4c7e74c5f36b4143fbfc6a1e50f5d3a32137dfe71eca123d7a825c`.
- **[VERIFIED] Pre-staged RAM preflight:** `/tmp/boot-m1.img` SHA-256 = `b894e491decb9ef0c133ce7b428773e433f821df6e06824960516fbe0ec25b01` (`[MATCH]`). Waiting at GATE before writing `mmcblk0p10`.

## M1.1 Flash Completed & Verified (2026-12-06)
- **[VERIFIED] Re-verified preflight:** `<DEVICE_SERIAL> recovery`, `/tmp/boot-m1.img` SHA-256 `b894e491decb9ef0c133ce7b428773e433f821df6e06824960516fbe0ec25b01`, `by-name/BOOT -> /dev/block/mmcblk0p10`, `13,631,488` B, starts with `ANDROID!`.
- **[VERIFIED] Write & Three-Way Verification:**
  - `dd if=/tmp/boot-m1.img of=/dev/block/mmcblk0p10 bs=65536; sync` copied `131,072` bytes.
  - First `131,072` B (phone & PC read-back `BOOT_m1_readback.img`): `b894e491decb9ef0c133ce7b428773e433f821df6e06824960516fbe0ec25b01` (`prefix exact match: True`).
  - Full `13,631,488`-B partition (phone `sha256sum` & PC): `8c05bb5edc4c7e74c5f36b4143fbfc6a1e50f5d3a32137dfe71eca123d7a825c` (`[MATCH]`).
  - Tail (`131,072..13,631,488`) vs `BOOT_post_step5_m1pre.img`: `tail unchanged: True`.

---

## M1 Phone Photos Verified, M1b Built & M2 Designed (2026-12-06)

### 1. M1 Photo Transcription & Hardware Findings (`[VERIFIED]` + `[FROM SOURCE]`)
- **Screen transcription verified (`media_1796542928356_99bd3b5d.jpg`, `media_1796542928363_363c5844.jpg`):**
  - Top bar: 9 solid `16x16` markers (`White, Yellow, Orange, Cyan, Green, Blue, Magenta, Teal, Lime`); straight 2 px white border, 64 px orthogonal grid, 3 px right cyan stripe + 32 px white ticks (**`stride = 2160` confirmed**).
  - Exact text lines matched user transcription 100%, including `ARGS: console=ram 2oglevel=4 ...` (verified `PARAM.img` at `0x700228` holds `2oglevel=4`) and truncated `lcdtype=` (due to `char bootargs[256]` buffer cap in `m1_fdt.h`, whereas DT holds `lcdtype=4259842` per `dt_summary.txt`).
  - Why `RESV` was empty in M1: Stock DTB `/reserved-memory/mfc_nfw` (`size=<0x100000>`, `alignment=<0x100000>`, `id=<12>`) has **no `reg` property**, and `m1_fdt.c` only matched `reg` inside `depth==2`.
- **TTBR0 `T/C/B/X` Decode (`m1_mmu.c`, `SCTLR = 0x00C5187D`, `TRE = 0` per bit 28 -> ARMv7-A ARM Section B3.8.2 Short-Descriptor without TEX remap):**
  - `T = TEX[2:0]`, `C = Cacheable` (bit 3), `B = Bufferable` (bit 2), `X = XN` (bit 4 Execute-Never).
  - `20008000` (payload/stack), `13820000` (UART2), `10C01000` (GICD), `100B0000` (MCT): **`ID` (1 MiB Section, `VA == PA`), `T0C0B0X0` -> Strongly-Ordered (`Shareable`, Non-cacheable, Executable)** (`[VERIFIED]` register bits + `[FROM SOURCE]` ARMv7-A ARM Table B3-10).
  - `57E05000` (framebuffer): **`ID` (1 MiB Section), `T0C1B0X0` -> Normal Outer/Inner Write-Through, no Write-Allocate, Executable**.
  - **Consequences (`[FROM SOURCE]` ARMv7-A ARM A3.2.1 / B3.2.1 / B3.8.2):**
    1. *Ordinary RAM (`20008000..`):* Mapped **Strongly-Ordered** (NOT merely Normal Non-cacheable)!
    2. *Cache maintenance:* Writes to Strongly-Ordered RAM bypass D-cache; `57E05000` WT reads can allocate in L1 D-cache (`DCCMVAC` unnecessary on `20008000`, harmless on `57E05000`; other `0x58000000+` sections mapped WB in `sboot.bin` need full `DCCISW` clean+invalidate!).
    3. *Unaligned accesses (`ARMv7-A ARM A3.2.1` Unaligned data access restrictions):* Strongly-Ordered and Device regions **ALWAYS trigger an Alignment Fault Data Abort on unaligned accesses even when `SCTLR.A == 0`**! Thus clearing `SCTLR.A` alone does NOT permit unaligned access in `20008000`; compiling with **`-mno-unaligned-access`** is our real architectural protection (`m1.disasm` & `m1b.disasm` both audited: `0` Thumb/unaligned ops).
    4. *Turning MMU off:* All code/stack at `20008000..` is `1:1` identity mapped; clean+invalidate caches to LoC (`DCCISW`), `dsb`, clear `SCTLR.M/C/I/Z`, `isb`, `ICIALLU`/`BPIALL`/`TLBIALL`, `dsb`, `isb`.
- **CP15 Decode (`[VERIFIED]` values / `[FROM SOURCE]` ARMv7-A ARM B4.1 & Cortex-A7 MPCore TRM 4.3):**
  - `ACTLR = 0x00006040`: Bit `6` = **`SMP = 1`** (core participates in SMP cache coherency); Bits `[14:13] = 0b11` = **`L1PCTL`** (L1 Data Prefetch Control: max 3 outstanding prefetches); all other bits `0`. Leave `SMP = 1` intact during MMU-off (single running core, clearing `SCTLR.M/C` already disables D-cache; XNU `start.s:325` expects `SMP=1`; Non-Secure `ACTLR` writes may trap under TrustZone).
  - `CPACR = 0x00000000`: All coprocessors (`cp0..cp13`, notably **`cp10`/`cp11` VFP/NEON**) have **Access Denied** (PL1 & PL0); VFP/NEON instructions will trigger Undefined Instruction until CP10/11 are enabled; `cp14`/`cp15` stay accessible (note `ASEDIS=0, D32DIS=0`).
  - `DACR = 0x0000FFFF`: Domains `0..7 = 0b11 (Manager)` (page/section `AP` permissions ignored, no permission faults in domains 0–7), Domains `8..15 = 0b00 (No Access)` (any descriptor using domain 8–15 faults).
  - `TTBR1 = 0x2000406A` when `TTBCR.N = 0`: Per ARMv7-A ARM B4.1 (`TTBCR`), when `N == 0`, hardware **always uses `TTBR0`** (`0x240FC000`) for all virtual addresses `0x00000000..0xFFFFFFFF`; `TTBR1` is never consulted and holds a stale warm-reset/BL2 value (`0x20004000` base + inner/outer WB cacheable + S walk bits `0x6A`).

### 2. Design Docs Created (PC-Only)
- **`j2-xnu/notes/RAM_MAP.md`:** Full PA map (`0x20000000..0x5FFFFFFF`), TrustZone `0x5F500000..0x5FFFFFFF` (`11 MiB` BL2 TZASC `0x10410000` + `t-base` binary in `mmcblk0boot0.img`), `shmem@50000000` (`92 MiB` `0x50000000..0x55BFFFFF` inside user's `0x57E04FFF` bound -> safer XNU window **`[0x30000000, 0x50000000)`** = `512 MiB`), S-Boot single-buffer DECON Window 0 proof (`0x57E05000..0x57FFF3FF`, exclusive `0x57FFF400`).
- **`j2-xnu/notes/M2_DESIGN.md`:** Full XNU `xnu-4570.71.2` entry/VM/DT analysis (`cpu.c:562` `ml_vtophys(gPhysBase)` bug caught! `deviceTreeP` MUST be VA!), `[0x30000000, 0x50000000)` layout table, ramdisk-slot delivery (`0x22000000`, `<=30 MiB` S-Boot cap, `<=13 MiB` `BOOT` flash), host `device_tree.c` test plan, M2 test kernel stub, and ranked open questions.

### 3. M1b Build, Verification & Fault-Test Hashes (PC-Only)
- **M1b implemented & tested (`j2-xnu/src/m1/`, `build_m1b.sh`):**
  - Added run-length `m1_mmu_dump_full_map()` (`m1_mmu.c`), `/reserved-memory/*` dynamic-node support (`size`/`alignment`/`id`) + `DT1(109)` compact 1x list (`m1_fdt_dump_m1b()` in `m1_fdt.c`), and ARMv7-A `m1b_disable_mmu_and_caches()` (`CLIDR`/`CCSIDR` `DCCISW` to LoC, `dsb sy`, clear `SCTLR.M/C/I/Z`, `isb`, `ICIALLU`/`BPIALL`/`TLBIALL`, `dsb sy; isb`) -> Stage Marker `10` (`COL_STAGE10 = #FF2070` Ruby-Pink) + `"MMU OFF OK SCTLR=..."`.
  - **Tests (`VERIFIED`):**
    - `test_m1_host`: `ALL M1 HOST UNIT TESTS PASSED` (includes dynamic `mfc_nfw`, `DT1`, full `TTBR0` run-length map).
    - `m1-qemu.elf` (`qemu-system-arm -M virt -cpu cortex-a7`): `QEMU_BORDER_AND_MARKERS_OK=1`, `QEMU_PANIC EXC=1`.
    - `m1b-qemu.elf` (`qemu-system-arm -M virt -cpu cortex-a7` with real ARMv7 Short-Descriptor MMU ON `SCTLR=00C5187D`, mixed SO/WT/WB sections + real `87,055`-B J2 FDT): `TTBR0 MAP`, `RESV[0] mfc_nfw`, `DT1(109)`, **`MMU OFF OK SCTLR=00C50078` (`M=0 C=0 I=0 Z=0`)**, **`CHECKS: M10=1 WB=1 OFF=1`**.
  - **Disassembly audit (`m1b.disasm`):** `3,898` ARM insns, `0` halfword/Thumb insns, `0` unaligned accesses, `0` ELF relocations.
- **Checksums & Recomputed Expected Full-Partition Hashes (against `BOOT_m1_readback.img`, identical tail `[135168:]` to `BOOT_post_step5_m1pre.img`):**
  - `boot-m1-fault-dabt.img` (`131,072` B, untouched): SHA-256 `5705aa1426aaf458ca6b123751a84c43d337c09529c5bd7c4d48bb2601dd93fc`, full-partition over `BOOT_m1_readback.img`: **`1c81f72f8bfbfc4e435b5f94aae789e34ce3b9b59bfdec7a8a2c26c3260b8b9e`** (`LR` expected `0x2000A634`, `DFAR=F0000000`, `DFSR=00000005`; clears prior text lines `y>=22`, keeps 9 Stage Markers intact).
  - `boot-m1b.img` (`135,168` B; `m1b.bin` `40,800` B `a7ee8134758a0df2b460f3ff59f84c4b34f76682ddcbffb04051522b1f0e5710`): SHA-256 `f51a87600ba7257d7658c87542496717968705dd0609c5ac380211728f2dd4d8`, full-partition over `BOOT_m1_readback.img`: **`b6c50e2ab08d3e4638a558cef83f1f7a7ffa8a6f13b23ec5d8c245c3850da172`**.
  - `boot-m1-fault-pabt.img` / `-undef.img` stay unscheduled (`-dabt` alone suffices unless it uncovers an issue).
- **Next TWRP Session Read-Only Plan:** Before any write, verify live `BOOT` read-only (`BOOT_m1_readback.img` check) and read `/proc/iomem`, `/proc/cmdline`, `/proc/device-tree/memory*`, `/proc/device-tree/reserved-memory*` (noting these reflect **TWRP's recovery kernel & TWRP's bundled DTB**, not `boot-m1`'s stock DTB). Always photograph M1/M1b screens and force off (`Vol Down + Power` ~10 s) so static screens don't linger.

---

## TWRP Read-Only Collection & `boot-m1-fault-dabt.img` Preflight (2026-12-06)
- **[VERIFIED] TWRP Read-Only Device & Mount State:**
  - `adb devices -l`: `<DEVICE_SERIAL> recovery product:omni_j2lte model:j2lte device:j2lte`.
  - `/system` is **NOT** mounted (`/cache`, `/data`, `/sdcard` only).
  - `/dev/block/platform/13540000.dwmmc0/by-name/BOOT -> /dev/block/mmcblk0p10`, size `13,631,488` bytes.
- **[VERIFIED] Read-Only `BOOT` Verification:**
  - Full `/dev/block/mmcblk0p10` SHA-256 = `8c05bb5edc4c7e74c5f36b4143fbfc6a1e50f5d3a32137dfe71eca123d7a825c` (matches `BOOT_m1_readback.img`).
  - First `131,072` bytes SHA-256 = `b894e491decb9ef0c133ce7b428773e433f821df6e06824960516fbe0ec25b01` (matches `boot-m1.img`).
- **[VERIFIED] TWRP `/proc` & `/proc/device-tree` Snapshot (`j2-xnu/device-info/twrp_*.txt`, TWRP kernel/DTB):**
  - `twrp_iomem.txt`: `20000000-5f4fffff : System RAM` (`1013 MiB`, excluding `0x5F500000..0x5FFFFFFF`).
  - `twrp_cmdline.txt`: `console=ram 2oglevel=4 bootmode=2 ... s3cfb.bootloaderfb=0x57e05000 ...` (`bootmode=2` for recovery).
  - `twrp_dt_mem.txt` + `hexdump`: `/proc/device-tree/memory/reg` matches M1 (`20000000+10000000`, `30000000+10000000`, `40000000+10000000`, `50000000+0F500000`); `/proc/device-tree/reserved-memory/mfc_nfw` has `alignment=0x100000`, `size=0x100000`, `id=0x0c` (`12`), `compatible="exynos5433-ion,mfc_nfw"`.
- **[VERIFIED] Pre-staged RAM Preflight for Fault Test (`-dabt`):**
  - Pushed `j2-xnu/src/m1/build/boot-m1-fault-dabt.img` (`131,072` B) to `/tmp/boot-m1-fault-dabt.img` (RAM only; no flash write yet).
  - Phone `sha256sum /tmp/boot-m1-fault-dabt.img` = `5705aa1426aaf458ca6b123751a84c43d337c09529c5bd7c4d48bb2601dd93fc` (`[MATCH]`).
  - Expected full `mmcblk0p10` SHA-256 after flashing `-dabt` = `1c81f72f8bfbfc4e435b5f94aae789e34ce3b9b59bfdec7a8a2c26c3260b8b9e`. Waiting at **GATE**.

## M1 Fault Test (`-dabt`) Flash Completed & Verified (2026-12-06)
- **[VERIFIED] Re-verified Preflight & Write:**
  - `by-name/BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B), `/tmp/boot-m1-fault-dabt.img` SHA-256 `5705aa1426aaf458ca6b123751a84c43d337c09529c5bd7c4d48bb2601dd93fc`.
  - `dd if=/tmp/boot-m1-fault-dabt.img of=/dev/block/mmcblk0p10 bs=65536; sync` wrote `131,072` bytes.
- **[VERIFIED] Three-Way Verification (`BOOT_m1_fault_dabt_readback.img`):**
  - First `131,072` bytes (phone & PC read-back): `5705aa1426aaf458ca6b123751a84c43d337c09529c5bd7c4d48bb2601dd93fc` (`match: True`).
  - Full `13,631,488`-byte partition (phone & PC read-back): `1c81f72f8bfbfc4e435b5f94aae789e34ce3b9b59bfdec7a8a2c26c3260b8b9e` (`expected_match: True`).
  - Tail (`131,072..13,631,488`) vs `BOOT_m1_readback.img`: `tail_unchanged: True`.
  - Ready for reboot & panic screen verification (then force off with `Volume Down + Power` ~10 s).

## M1 Fault Test (`-dabt`) Result: SUCCESS & M1b Preflight (2026-12-06)
- **[VERIFIED] Crash-Screen Video/Frame Decode (`media_1796557544089_c6b5a82f.mp4`, `dabt_text_zoom.png`):**
  - Top bar preserves all 9 `16x16` stage markers (`White..Lime`), straight white border, grid, and cyan stripe; all prior M1 text (`y>=22`) cleared and replaced by dark-red (`#7A0808`) panic cells:
    - `!!! M1 PANIC: DATA ABORT !!!` (`exc_type = 4`)
    - `LR=2000A634 SPSR=600001D3` (`0x2000A62C` `ldr r3, [r3]` + `8` per ARMv7-A Data Abort return offset; SVC mode `0x13`, `I=1 F=1`, `Z=1 C=1`)
    - `DFSR=00000005 DFAR=F0000000` (`WnR=0` read, `FS=0b00101` Section Translation Fault, fault VA `0xF0000000`)
    - `IFSR=00001005 IFAR=D58D480A` (stale instruction fault state; ignored for Data Abort)
    - `SCTL=00C5187D SP_E=20010E88` (`L_panic_top = 0x8E88` -> `0x20008000 + 0x8E88 = 0x20010E88`)
    - `R0=57E0F8C0 R1=57E0F8C0 R2=57E0FB58 R3=F0000000`
    - `R4=2000EDE8 R5=2000EE48 R6=200083C0 R7=00000000`
    - `R8=240FC000 R9=2000AE74 RA=0091AA78 RB=00000000 RC=57E05000`
  - **Conclusion:** Hardware `VBAR` installation and ARMv7 exception dispatch + `m1_panic()` framebuffer output are **proven on real Exynos 3475 silicon**. Skipping `-undef` and `-pabt` per plan; advancing directly to **M1b** (`boot-m1b.img`).
- **[VERIFIED] Pre-M1b TWRP Return Check & RAM Staging:**
  - `adb devices -l`: `<DEVICE_SERIAL> recovery` (`j2lte`), `/system` unmounted, `by-name/BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B).
  - Live `sha256sum /dev/block/mmcblk0p10` = `1c81f72f8bfbfc4e435b5f94aae789e34ce3b9b59bfdec7a8a2c26c3260b8b9e` (matches `BOOT_m1_fault_dabt_readback.img`).
  - Staged `j2-xnu/src/m1/build/boot-m1b.img` (`135,168` B = `33 * 4096`) to `/tmp/boot-m1b.img` (RAM only): SHA-256 = `f51a87600ba7257d7658c87542496717968705dd0609c5ac380211728f2dd4d8`.
  - Expected full `mmcblk0p10` SHA-256 after flashing `boot-m1b.img`: `b6c50e2ab08d3e4638a558cef83f1f7a7ffa8a6f13b23ec5d8c245c3850da172` (verified `BOOT_m1_fault_dabt_readback.img[135168:] == BOOT_m1_readback.img[135168:]`). Waiting at **M1b GATE**.

## M1b (`boot-m1b.img`) Pre-Write Audit, Flash & Three-Way Verification (2026-12-06)
- **[VERIFIED] + `[FROM SOURCE]` Pre-Write Condition 0 Checks (all clear, zero `UNKNOWN`/blocking hazards):**
  - `0.a` Virtual == Physical: `m1b.readelf` + `m1b.bin` (`40,800` B = `0x9F60`) span `0x20008000..0x20011F5F` (code, stacks, `.got`, and MMU-off locals all inside 1 MiB section `0x20000000`, verified `ID->200 T0C0B0X0` in M1 marker 7). FB `0x57E05000..0x57FFF3FF` verified `57E05000: ID->57E T0C1B0X0` and full-screen writes up to `y=959` (`0x57FFF3FC`) worked live in M1/`-dabt`.
  - `0.b` Cache/MMU-off sequence (`m1b.disasm` `0x3e0..0x4ac` vs ARMv7-A ARM B2.2.7/B3.2.1): `dsb sy` -> `CLIDR`/`CCSIDR` `DCCISW` to LoC -> `CSSELR=0`, `dsb sy`, `isb` -> clear `SCTLR.M/C/Z/I` -> `isb` -> `ICIALLU`, `BPIALL`, `TLBIALL`, `dsb sy`, `isb`. Minor note: `SCTLR.C` is cleared with `SCTLR.M` after `DCCISW` instead of before `DCCISW`; safe in M1b because zero stores run between `DCCISW` and `SCTLR=0` and `0x20008000` is Strongly-Ordered (for M2 with WB kernel RAM, clear `SCTLR.C` before `DCCISW`).
  - `0.c` Post-MMU-off memory types: zero loads/stores rely on cached/Normal mappings (`M=0` makes data Strongly-Ordered, instruction fetches Normal Non-cacheable; `con.cache_clean = NULL`; FB stores bypass D-cache).
  - `0.d` `ACTLR.SMP`: untouched by M1b (read-only after `VBAR`), preventing Non-Secure TrustZone `NSACR` trap while preserving `SMP=1` (`0x00006040`) for `DCCISW` and XNU `start.s:325`.
- **[VERIFIED] Re-verified Preflight, Write & Three-Way Verification (`BOOT_m1b_readback.img`):**
  - `by-name/BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B), `/tmp/boot-m1b.img` SHA-256 `f51a87600ba7257d7658c87542496717968705dd0609c5ac380211728f2dd4d8`.
  - `dd if=/tmp/boot-m1b.img of=/dev/block/mmcblk0p10 bs=65536; sync` wrote `135,168` bytes (`2+1 records out`).
  - First `135,168` bytes (`bs=4096 count=33` & PC read-back): `f51a87600ba7257d7658c87542496717968705dd0609c5ac380211728f2dd4d8` (`match: True`).
  - Full `13,631,488`-byte partition (phone & PC read-back): `b6c50e2ab08d3e4638a558cef83f1f7a7ffa8a6f13b23ec5d8c245c3850da172` (`expected_match: True`).
  - Tail (`135,168..13,631,488`) vs `BOOT_m1_fault_dabt_readback.img`: `tail_unchanged: True`.
- **[VERIFIED] Parallel PC Docs Updated:** Expanded [M2_DESIGN.md](../notes/M2_DESIGN.md) Section 0 with full `0x20000000..0x5F4FFFFF` map, `TTBR0` cacheability verdict, TWRP DT vs `r2` DT comparison, and stale `IFSR`/`IFAR` confirmation.

## M1b Live Phone Result: FULL SUCCESS (2026-12-06)
- **[VERIFIED] Screen & Scroll Decode (`media_1796560118674_6795a6c7.mp4`, `m1b_frames/final_screen.png`, `dt1_zoom3x.png`):**
  - **10/10 Stage Markers:** White, Yellow, Orange, Cyan, Green, Blue, Magenta, Teal, Lime, **Ruby-Pink (#10)**.
  - **Scrolled lines note:** Top lines (`M1 CONSOLE` through `sec_tima_log=` prefix) scrolled off top due to `TTBR0 MAP` + `DT1(109)` output (previously `[VERIFIED]` in M1). Visible from `ec_tima_log=...` through `M1 DONE FAULT_TEST=0` matches M1 100%.
  - **Full `TTBR0 MAP N=0 BASE=240FC000` (4096 entries, `[VERIFIED]`):**
    - `000-000`: `ID` `T1C1B1X0 A0S0D0` (`0x00000000..0x000FFFFF`, WB-WA; Domain 0 Manager).
    - `001-01F`: `FLT`.
    - `020-020`: `ID` `T1C1B1X0 A0S0D0` (`0x02000000..0x020FFFFF`, WB-WA iRAM/firmware).
    - `021-037`: `FLT`.
    - `038-038`: `SS>030` `T0C0B0X0 A0D0` (Supersection entry at index `0x038`, `pa_base=0x03000000`, Strongly-Ordered).
    - `039-0FF`: `FLT`.
    - `100-14F`: `ID` `T0C0B0X0 A0S0D0` (`0x10000000..0x14FFFFFF`, Exynos SoC MMIO, Strongly-Ordered).
    - `150-1FF`: `FLT`.
    - `200-23D`: `ID` `T0C0B0X0 A0S0D0` (`0x20000000..0x23DFFFFF`, `62 MiB`: payload/DTB/ramdisk -> **Strongly-Ordered, uncached**).
    - `23E-24E`: `ID` `T1C1B1X0 A0S0D0` (`0x23E00000..0x24EFFFFF`, `17 MiB`: S-Boot & `TTBR0` -> **Normal Write-Back Write-Allocate, cached**).
    - `24F-256`: `ID` `T0C0B0X0 A0S0D0` (`0x24F00000..0x256FFFFF`, `8 MiB` -> **Strongly-Ordered, uncached**).
    - `257-57F`: `ID` `T0C1B0X0 A0S0D0` (`0x25700000..0x57FFFFFF`, `809 MiB` covering **`[0x30000000, 0x50000000)`**, `0x50000000..`, and FB `0x57E05000` -> **Normal Write-Through, No Write-Allocate**, read-cached).
    - `580-5EF`: `ID` `T1C1B1X0 A0S0D0` (`0x58000000..0x5EFFFFFF`, `112 MiB` -> **Normal Write-Back Write-Allocate, cached**).
    - `5F0-7FF`: `ID` `T0C0B0X0 A0S0D0` (`0x5F000000..0x7FFFFFFF`, includes TZ `0x5F500000..` -> **Strongly-Ordered, uncached**).
    - `800-FFF`: `FLT` (`0x80000000..0xFFFFFFFF` unmapped).
  - **`RESV` & `DT1` (`[VERIFIED]`):**
    - `RESV[0] mfc_nfw` -> `R dyn sz=100000 al=100000 id=12` (proves `r2` DTB matches TWRP `/reserved-memory/mfc_nfw`!).
    - `DT1(109):` all 109 depth-1 nodes verified (incl. `cpus`, `firmware@02055000`, `interrupt-controller@10C00000`, `mct@100B0000`, `uart@13800000/13810000/13820000`, `decon_fb@14830000`, `shmem@50000000`, `reserved-memory`).
  - **MMU-OFF (`[VERIFIED]` + `[FROM SOURCE]`):**
    - Printed `MMU OFF: flushing...` -> Stage Marker `10` (Ruby-Pink) -> `MMU OFF OK SCTLR=00C50878`, `M=0 C=0 I=0 Z=1`.
    - **Why `00C50878` (`Z=1`) instead of QEMU's `00C50078`:** Per Cortex-A7 MPCore TRM (`SCTLR`), bit `[11]` (`Z`, branch prediction) is **`RAO/WI` (Read-As-One, Writes Ignored)**! Our code cleared bits `0` (`M`), `2` (`C`), `12` (`I`), and attempted bit `11` (`Z`) cleanly (`0x00C5187D -> 0x00C50878`), then ran `ICIALLU`, `BPIALL`, `TLBIALL`.
  - **M2 Impact:** Even though `[0x30000000, 0x50000000)` is `T0C1B0X0` Write-Through (`257-57F`) and `200-23D` is Strongly-Ordered, reads can allocate clean lines into D-cache (`C=1`) and S-Boot/high RAM (`23E-24E`, `580-5EF`) use Write-Back. Therefore M2 loader MUST clear `SCTLR.C` **before** running the `CLIDR`/`CCSIDR` `DCCISW` clean+invalidate loop and `SCTLR.M=0` + `ICIALLU`/`BPIALL`/`TLBIALL`!
  - **Restoration decision:** Stay in **TWRP** for `M2a` gated flash; restore `stock-boot.tar.md5` via Odin only when Android is needed.

## M2a Loader, Stub Mach-O, Host/QEMU Tests & XNU Spike (2026-12-06)
- **[VERIFIED] M2 Loader & Stub Implemented (`j2-xnu/src/m2/`):**
  - Loader (`m2_start.S`, `m2_main.c`, `m2_macho.c`, `m2_apple_dt.c`, `m2_bootargs.h`, `boot_args` verified `320` B via `_Static_assert`): locates Mach-O in S-Boot ramdisk slot (`0x20007800` header / `0x22000000`), unpacks `LC_SEGMENT` to `PA = VA - 0x80000000 + 0x30000000`, zeroes low vector page & BSS, builds `1628`-B Apple DeviceTree (`deviceTreeP = VIRTUAL dt_va`), builds `boot_args` + 16 KiB-aligned `topOfKernelData` + `40 KiB` zeroed pages, clears `SCTLR.C` **before** `CLIDR`/`CCSIDR` `DCCISW` clean+invalidate, turns `MMU/I/Z` off (`ICIALLU`/`BPIALL`/`TLBIALL`), and jumps `bx phys_entry` with `r0 = ba_pa`.
  - Stub (`stub/m2_stub_start.S`, `stub/m2_stub_main.c`): `armv7` Mach-O linked with `clang` (`-mllvm -arm-load-store-opt=false -fPIC -mno-unaligned-access -fno-stack-protector`) + `~/j2-xnu-tools/bin/arm-apple-darwin11-ld` (`-static -e __start -pagezero_size 0x0 -segaddr __TEXT 0x80001000`); catches/fixes `ldrd` +4 alignment hazard (`0` executable `ldrd`/`strd`, `0` `0x8000xxxx` absolute literals in `m2-stub.disasm`).
- **[VERIFIED] Host & QEMU Tests Passed:**
  - `test_m2_host` (compiling Apple's unmodified `xnu-4570.71.2/pexpert/gen/device_tree.c` + `m2_macho_load`): `APPLE_DT_TEST_OK len=1628 nodes=10 props=35`, `MACHO_HOST_TEST_OK entry_va=8000127C entry_pa=3000127C end_pa=30006000 seg=3`, `ALL M2 HOST TESTS PASSED`.
  - `m2-qemu.elf` (`qemu-system-arm -M virt -cpu cortex-a7 -m 256`): MMU-ON (`TTBR0` SO/WT/WB) -> unpack `m2-stub.macho` -> MMU-off -> execute Mach-O stub -> `QEMU_M2_CHECK off=00C50078 sctlr_ok=1 m10=1 text_px=1468 wb=1` -> `QEMU_M2_STUB_ALL_OK`.
  - `m2.disasm`: `2573` ARM insns, `0` Thumb, `0` relocations.
- **[VERIFIED] `boot-m2a.img` Packaged & Staged in TWRP RAM Only (GATE Active, No Write):**
  - `m2.bin`: `35,528` B (`0c1a62abae9b3371c7ce2144f2f132fd94094f16e7fb82f35d1a6205dea637c3`)
  - `m2-stub.macho`: `8,904` B (`15f9cd64d76b665635fd8c3378d4d2520e98709f99b0af3aa47d3934df3f5001`)
  - `boot-m2a.img`: `139,264` B (`34 * 4096`, SHA-256 `b116053e7cbaaa6b7be50b9b95a745d2c4f2f4682f256ff92512a6e6f6556795`)
  - Expected full `mmcblk0p10` over live `BOOT_m1b_readback.img` (`b6c50e2a...`): `46005b15a03fca3e0cc7579d78441ffb6a79d52cdac3fdc8635a4adddb00cc8d`.
  - TWRP verified read-only (`<DEVICE_SERIAL> recovery`, `/system` unmounted, `mmcblk0p10` = `b6c50e2a...a172`), `/tmp/boot-m2a.img` pushed & verified (`b116053e...56795`).
- **[VERIFIED] XNU Compile Spike (`xnu-4570.71.2`):** With `-DARM_BOARD_CONFIG_T8002` (`ARMA7` / `ARMv7k` / `__ARMA7_SMP__=1`!), `osfmk/arm/proc_reg.h` passes cleanly; blocked at `SETUP/config` generated headers (`mach_kdp.h`, `debug.h`, `mach_debug.h`, `assym.s`), exported `<string.h>` (`make installhdrs`), and missing `mig` host tool.

- **[VERIFIED] `boot-m2a.img` Live Phone Result (`media_1796579792364_b79cc2b5.mp4`): FULL M2a SUCCESS!**
  - Loader (`mid_text_zoom.png`, `t=5.60 s`): `M2 LOADER W=540 H=960 S=2160`, `PC=20008000 R1=00001F45 R2=21F00000`, `SCTLR 00C5187F->00C5187D VBAR=200081C0`, `RD rc=1 addr=22000000 sz=400000` (fallback `0x22000000 == 0xFEEDFACE`!), `MACHO rc=0 seg=3`, `VA=80001000..80006000 END_PA=30006000`, `ENT VA=8000127C PA=3000127C`, `DT PA=30006000 VA=80006000 LEN=1628`, `BA=30007000 TOP=30008000`, `HANDOFF -> PA=3000127C (MMU OFF)`.
  - Post-handoff Stub Mach-O (`final_best_text_zoom.png`, `t=7.10 s`): All 10 stage squares (`White..Ruby-Pink`), **`=== M2 REACHED KERNEL ===`** (green), `PC=3000127C SCTLR=00C50878`, `M=0 C=0 I=0 Z=1 CPSR=600001D3`, `R0=30007000 REV=2 VER=2`, `virtBase=80000000 physBase=30000000`, `memSize=20000000 Actual=20000000`, `topKern=30008000 mach=00001F45`, `dtP(VA)=80006000 dtLen=1628`, `dtP(PA)=30006000 root=4/4`, `FB base=57E05000 disp=1`, `FB 540x960 rb=2160 bpp=32`, `CMD: debug=0x14e serial=3 -v rd=md0`, `FLAGS=00000000 KERNEL OK`.
  - **Key M3 loader note:** Because `RD rc=1` took the `0x22000000` fallback (`0x400000` cap), M3 must dynamically determine Mach-O size from FDT `linux,initrd-end` or `mach_header`/load commands so `> 4 MiB` kernels unpack fully. Stay in **TWRP** (no flash/restore needed).

## `boot-m2a.img` Verified Flash & Parallel PC Architecture Study (2026-12-06)
- **[VERIFIED] `boot-m2a.img` Flashed & Three-Way Verified on `mmcblk0p10` (Phone stays in TWRP, not rebooted by agent):**
  - Preflight: `by-name/BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B), `/tmp/boot-m2a.img` SHA-256 `b116053e7cbaaa6b7be50b9b95a745d2c4f2f4682f256ff92512a6e6f6556795`.
  - Write: `dd if=/tmp/boot-m2a.img of=/dev/block/mmcblk0p10 bs=65536; sync` (`139,264` bytes / `2+1` records).
  - Three-way match (`BOOT_m2a_readback.img`, `13,631,488` B):
    - First `139,264` bytes (`bs=4096 count=34`): `b116053e7cbaaa6b7be50b9b95a745d2c4f2f4682f256ff92512a6e6f6556795` (`match: True`).
    - Full partition: `46005b15a03fca3e0cc7579d78441ffb6a79d52cdac3fdc8635a4adddb00cc8d` (`expected_match: True`).
    - Tail `[139264:]` vs `BOOT_m1b_readback.img`: `tail_unchanged: True`.
- **[FROM SOURCE] + [VERIFIED] ABI Verdict (`armv7k` vs `armv7s`/`armv7` for iOS 10.3.3 Userland):**
  - Stock `ARMA7` (`proc_reg.h:86` -> `cpuid.c:94` -> `cpu.c:252`) sets `CPU_SUBTYPE_ARM_V7K` (`12`), and `grade_binary()` (`bsd/dev/arm/kern_machdep.c:103-108`) rejects all non-`V7K` slices (`EBADARCH` at `bsd/kern/kern_exec.c:911-914`), while `pie_required()` (`kern_machdep.c:182`) enforces PIE on `V7K`.
  - Compiler/kernel ABI also differs deeply (`[VERIFIED]` via Clang `-dM -E`): `armv7k-apple-watchos3.0` uses `__BIGGEST_ALIGNMENT__=8`, hard-float `__ARM_PCS_VFP=1`, DWARF EH, WatchOS `SIXTEENK_PAGE_SHIFT` (`commpage.c:114-117`, `mach_loader.c:375-377`), and kernel syscall argument munging (`#if __BIGGEST_ALIGNMENT__ > 4` in `osfmk/arm/locore.s:631` & `bsd/dev/arm/munge.c:37`). Conversely `armv7s-apple-ios10.3` uses `__BIGGEST_ALIGNMENT__=4`, soft-float AAPCS, SJLJ EH, `IDIV+NEON+VFPv4`, 4 KiB pages (`commpage.c:119`), and `grade_binary()` (`kern_machdep.c:92-125`) natively runs both `V7S` (`6`) and `V7` (`5`).
  - Decision: Spoof an **iPhone 5 (`N41AP` / `armv7s`)** identity with `EXYNOS3475` overriding `__ARM_SUB_ARCH__` to `CPU_ARCH_ARMv7s` in [proc_reg.h](../src/xnu-4570.71.2/osfmk/arm/proc_reg.h#L86-L90) and `-target armv7s-apple-ios10.3`.
- **[VERIFIED] + [FROM SOURCE] XNU Linux Cross-Build Plumbing & First Blockers ([build_host_tools.sh](../src/tools/build_host_tools.sh), [xnu-build.sh](../src/tools/xnu-build.sh)):**
  - Built `mig`/`migcom` (`bootstrap_cmds` + `hostcompat.h`), `~/j2-xnu-tools/libexec/migcom`, all 6 `SETUP/` host binaries (`config`, `decomment`, `installfile` with heap-allocated `setmode()`, `replacecontents`, `setsegname`, `kextsymboltool`), Python `unifdef`, `xcrun`/`xnu-clang`/`xnu-host-cc`/`availability.pl`, and bash `SETUP/config/doconf`.
  - Added `ARM_BOARD_CONFIG_EXYNOS3475` ([Exynos3475.h](../src/xnu-4570.71.2/pexpert/pexpert/arm/Exynos3475.h), [board_config.h](../src/xnu-4570.71.2/pexpert/pexpert/arm/board_config.h)), fixed `osfmk/arm/cpu.c:562` `gPhysBase`, wired `ARM`/`EXYNOS3475` in [MakeInc.def](../src/xnu-4570.71.2/makedefs/MakeInc.def) (`-DCONFIG_EMBEDDED=1`, `-mfpu=vfpv4 -mfloat-abi=softfp -mno-implicit-float`), added `san/conf/{Makefile.arm,files.arm}`, and fixed `bsd/net/if_var.h:673` `aligned(8)` + `commpage.c:53` `#ifdef __arm64__`.
  - `xnu-build.sh installhdrs` **exited `0`** (all `exporthdrs`, `installhdrs`, `mig`, `sysproto.h`, `version.h`). `xnu-build.sh all` generated `assym.s` (`GENASSYM`) and built **`security.filelist`** and **`iokit.filelist`** completely; remaining blockers before final link are `osfmk/corecrypto/ccn/src/arm/ccn_set.s` (missing ARM32 corecrypto asm in OSS tarball) and `bsd/net/if_ipsec.c:388` (`ipsec_needs_netagent` unguarded when `IPSEC_NEXUS` unset).
- **[VERIFIED] + [FROM SOURCE] Persistent Log, UART2 MUIC & External Leads / M3 Plan:**
  - TWRP capabilities logged in [twrp_log_caps.txt](../device-info/twrp_log_caps.txt): `/dev/mem` & `/sbin/devmem` present; `/proc/last_kmsg` & `/sys/fs/pstore` absent.
  - Vendor `kernel_src/` (`common.c:1107-1147`, `map.h:93`, `regs-pmu.h:49,114`, `exynos3475-j2_common.dtsi:433-471`) proves `SM5703` MUIC requires **`523K`/`619K`** JIG resistor for `UART2` (`0x13820000`, `gpb1-0/1`), while `EXYNOS_INFORM4 = 0xF` (`0x10460810`) + `EXYNOS_SWRESET` (`0x10460400`) triggers warm reset straight to TWRP, letting XNU write persistent kprintf/panic logs into the `0x27402000` (`sec_tima_log=0x200000@0x27402000`) DRAM ring carveout and dump via TWRP `/dev/mem`.
  - Authored [LEADS.md](../notes/LEADS.md), [HACKIOS_STUDY.md](../notes/HACKIOS_STUDY.md), and [M3_PLAN.md](../notes/M3_PLAN.md).

## M3a Full XNU Link (`mach.development.exynos3475`), ABI Diff, Persistent Log Plan & Lead Verification (2026-12-06)
- **[VERIFIED] WSL Build Location Migration & Patch Export (`3a`, `3b`):**
  - Migrated XNU build to WSL ext4 (`~/xnu-build/{src,obj,dst,sym}`) via [sync_xnu_wsl.sh](../src/tools/sync_xnu_wsl.sh) (`1 s` LF export + clean replay of `0001`–`0015`), eliminating Windows DrvFs I/O lag: cold `installhdrs` `34,819 ms`, warm `installhdrs` **`3,652 ms`** (vs `~14 s` on DrvFs, **~3.8x faster**).
  - Exported 15 minimal unified patches under `j2-xnu/patches/` (`0001`–`0015`, documented in [patches/README.md](../patches/README.md) with `REAL FIX` vs `WORKAROUND`), keeping host shims/SDK outside source (`~/j2-xnu-tools/`).
- **[VERIFIED] `xnu-4570.71.2` Linked & Stripped for `EXYNOS3475` (`3c`, Blockers #13–#21 Resolved):**
  - Resolved `#13` (`ccn_set.c` in `osfmk/conf/files.arm` -> `0009`), `#14` (`if_ipsec.c:388` `#if IPSEC_NEXUS` -> `0010`), `#15` (`mach_msg_destroy_from_kernel` for `bootstrap_cmds-138` MIG stubs -> `0011`), `#16` (built real `os/firehose_buffer_private.h` + `libfirehose_kernel.a` from Apple OSS `libdispatch-913.60.2`), `#17` (`-mfpu=neon-vfpv4` for `WKdmDecompress_new.s` & `cpu_in_cksum.s` -> `0012`), `#18` (dropped omitted `libkern/zlib/arm/{inffastS.s,adler32vec.s}` -> `0013`), `#19` (`memcpy` in `vm_object.c:355` -> `0014`), `#20` (`libcc_kext.a` from LLVM 18 `compiler-rt/lib/builtins` + `__cxa_atexit`/`__llvm_profile_*` + explicit `.a` path + `-static`), and `#21` (`-segalign,0x1000` -> `0015`).
  - Linked & stripped `$HOME/xnu-build/obj/mach.development.exynos3475`: **`8,717,512` bytes (`8.31 MiB`)**, `arm-apple-darwin11-otool -hv`: `MH_MAGIC ARM V7S EXECUTE ncmds=18 NOUNDEFS`. `__TEXT vm=0x80001000..0x806ec000` (`fileoff=0`), `__DATA vm=0x806ec000..0x8078f000`, `__KLD`, `__LAST`, `__LINKEDIT`, `LC_UNIXTHREAD PC=0x8018e084` (`8018e084 T __start`, `801826cc T _arm_init`, `80637bd4 T _PE_init_platform`). Fits **raw** inside `13,631,488`-B `BOOT` (`4.68 MiB` headroom); `m2_main.c` `4 MiB` fallback cap (`RD rc=1`) noted for M3 fix.
- **[FROM SOURCE] iOS 10.3.3 (`xnu-3789.70.16`) vs `xnu-4570.71.2` Userland ABI Comparison (`3d`):**
  - BSD syscalls `0`–`521` (`bsd/kern/syscalls.master`), `bsd/sys/spawn.h`, `proc_info.h`, `kdebug.h`, and Mach traps `0`–`49` (`osfmk/kern/syscall_sw.c`) are backward compatible (additions only: BSD `522`–`531`, `#186`, `#375`, Mach `#50` `thread_get_special_reply_port`). `xnu-3789.70.16` lacks `osfmk/arm/` entirely. With `PLATFORM_iPhoneOS` + `-target armv7s-apple-ios10.3`, `osfmk/arm/commpage/commpage.c:119-123` exports `PAGE_SHIFT=12` (`4 KiB`) at `0xFFFF4000`. Ranked userland risks: (1) codesigning/`AMFI` (`CS_ENFORCEMENT`), (2) `CPUFAMILY_ARM_15` (`Cortex-A7`) vs iPhone 5 `SWIFT`, (3) `__CF_USER_TEXT_ENCODING` / private entitlements / `libxpc` / `dyld` shared-cache 4K rules, (4) `loader` `4 MiB` cap.
- **[FROM SOURCE] Persistent Log Caveat & TWRP-Only Test GATE (`3e`):**
  - `sec_tima_log=0x200000@0x27402000` belongs to Samsung TIMA (TrustZone risk); `sec_avc_log=0x40000@0x27604000` uses `LOG_MAGIC=0x4d474f4c` at `base-8` (`external/kernel_src/patches_export/0001-ARM-dts-exynos3475-j2lte-set-front_sensor_id-to-302-.patch`, git-excluded `kernel_src`); `ess_setup=0x26000000` (`exynos-snapshot`) reserves `16 MiB` (`0x26000000..0x26FFFFFF`) incl. `2 MiB` `log_radio` at `0x26E00000`. Designed non-destructive TWRP-only `/sbin/devmem` GATE across `0x26E00000`, `0x27620000`, `0x27800000`, and `0x4FF00000` before touching `PMU SWRESET`.
- **[FROM SOURCE] External Leads Cloned & Verified (`3f` -> [LEADS.md](../notes/LEADS.md)):**
  - `REAL`: `dipa-studio/ios-sweet` (`xnu-8796`), `oosexgang/hakios-xnu-kernel` (Linux XNU build), `Exynos3475/android_kernel_samsung_exynos3475`, `ignatiusmarcels/ios-j7prime` (ARM64 Exynos 8890/7580), `theatlasteam/ios-j5xnlte` (`lk2nd` + `xnu-4903` CI).
  - `CLAIMED ONLY`: `wardevsa/ios-a5xelte` (unmodified `ios-sweet` copy minus `/pram`), `Musicalista/sm-t530-xnu` (`11.7 KB` freestanding C stub, no real XNU source).

## TWRP Retention Test, `boot-m3a.img` Staged GATE & `M3b` Preparation (2026-12-06)
- **[VERIFIED] TWRP-Only Retention Test (`1a`–`1c` Done; `1d` Step B Prepped):**
  - Unmounted `/sdcard`, `/data`, `/cache` (`mount | grep ' rw,'` empty). `/proc/iomem`: `20000000-5f4fffff : System RAM`; `/proc/device-tree/reserved-memory/mfc_nfw` present.
  - Pre-write read-only probes: `0x26E00000=0xFFFFFFFF`, `0x27603FF8=0x4D474F4C` (`"LOGM"`, live `sec_avc_log`), `0x27603FFC=0x000015D7`, `0x27620000=0xFFFFFFFF`.
  - **Step A (`adb reboot recovery`):** Wrote `0x26E00000=0xCAFE2026`, `0x26E00004=0xBEEF0001`, `0x27620000=0xCAFE2026`, `0x27620004=0xBEEF0002`, synced, rebooted to TWRP. After reboot: **BOTH `0x26E00000..04` AND `0x27620000..04` SURVIVED 100%** (`0x27603FF8` stayed `LOGM`, `0x27603FFC` grew to `0x00002BAE`).
  - **Step B Prepped:** Wrote `0x26E00000=0xCAFE2027`, `0x26E00004=0xBEEF0011`, `0x27620000=0xCAFE2027`, `0x27620004=0xBEEF0012`, synced, verified on-device; awaiting user `Vol Down + Power` 10 s forced power-off.
  - **Step B Readback (`Vol Down + Power` 10 s -> `Vol Up + Home + Power` -> TWRP) (`[VERIFIED]`):** Unmounted `/sdcard`, `/data`, `/cache`. **`0x26E00000..04 = 0xCAFE2027 / 0xBEEF0011` (`SURVIVED`)**, **`0x27620000..04 = 0xCAFE2027 / 0xBEEF0012` (`SURVIVED`)**, `0x27603FF8 = 0x4D474F4C` (`"LOGM"` intact), `0x27603FFC = 0x00002BAE`.
- **[VERIFIED] `M3a` Loader & `boot-m3a.img` Built, QEMU-Verified & Staged in TWRP RAM (`2a`–`2d`, GATE Active, No Flash):**
  - Updated [m2_macho.c](../src/m2/m2_macho.c) (`m2_macho_scan_size`, `m2_crc32`, 32-bit 8-word burst `copy_bytes`/`zero_bytes`, `m2_macho_load_cb` progress callback) and [m2_main.c](../src/m2/m2_main.c) (`M3A_USE_EXPECTED`, `M3A_JUMP=0` default, per-segment `SEG n COPY/CRC...` progress).
  - Host tests (`test_m2_host`) passed on `m2-stub.macho` and `$HOME/xnu-build/obj/mach.development.exynos3475` (`APPLE_DT_TEST_OK len=1688 nodes=10 props=36`).
  - QEMU (`qemu-system-arm -M virt -cpu cortex-a7`, `m3a-qemu.elf`) unpacked real `mach.development.exynos3475` (`8,717,512` B) via `MACHO_SCAN`: all 5 non-empty segments (`__TEXT` `359B3AFE`, `__DATA` `A6B95445`, `__KLD` `2FA1850F`, `__LAST` `FBC37B42`, `__LINKEDIT` `BA273350`) printed `MATCH`, ending with `M3a PASS - NOT JUMPING`.
  - Packaged `boot-m3a.img` (`8,849,408` B, `4,782,080` B / `4.56 MiB` headroom in `13,631,488`-B `BOOT`; header `[0..2048)` identical to `boot-m2a.img` except bytes `[8, 9]` `k_sz` and `[17, 18]` `r_sz`, `page_sz=0x800`), SHA-256 `1883e346bd85a59979fd97a7864ec78acb8fdd9036d7a9fa45ccc2143b6023eb`, expected full `mmcblk0p10` over `BOOT_m2a_readback.img`: `59608168a9d4badd1f3baca9622a199dcd0340a75f719c105dd8052f924b6363`. Staged & verified at `/tmp/boot-m3a.img` in TWRP RAM.
- **[VERIFIED] + [FROM SOURCE] `M3b` Prep & Real-Kernel QEMU Dry Runs (`3a`–`3e`):**
  - **QEMU Run #1 (`m3b-qemu.elf`):** Jumped to `_start` (`0x4418E084`), turned MMU ON (`0x8018xxxx`), ran through `arm_init`, `PE_init_platform(FALSE)`, `DTInit()`, `pe_identify_machine()`, `arm_vm_init()`, `PE_init_kprintf(FALSE)`, and reached **`_serial_init()` (`pexpert/arm/pe_serial.c:790`, PC `0x80638e80`)**, taking Data Abort (`DFAR=0x0, DFSR=0x5`) on `strcmp(serial_compat, ...)` because `/arm-io/uart2` lacked `"compatible"`.
  - **QEMU Run #2 (after adding `compatible="uart-1,samsung"`, `model="iPhone5,1"`, `target-type="N41AP"` in [m2_apple_dt.c](../src/m2/m2_apple_dt.c)):** Passed `_serial_init()`, `PE_create_console()`, `PE_init_printf()`, `cpu_machine_idle_init()`, and reached **`_early_random()` (`0x8016a820` -> `_panic` -> `_DebuggerTrapWithState` `0x80046fa4` `trap`)** because `/chosen` lacked a 64-byte `"random-seed"` property for `PE_get_random_seed()`.
  - Verified `pexpert/arm/pe_serial.c:816` has unbounded `while (!gPESF->tr0());` (must be bounded + `serial=0` for first hardware bring-up). Documented small flashable `M3b` steps in [M3_PLAN.md](../notes/M3_PLAN.md).

## `boot-m3a.img` Verified Flash, `M3b` QEMU Trace & `M3b.1`/`M3b.2` Builds (2026-12-07)
- **[VERIFIED] `boot-m3a.img` Flashed & Three-Way Verified on `/dev/block/mmcblk0p10` (Phone stays in TWRP, not rebooted by agent):**
  - Preflight: `by-name/BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B), `/tmp/boot-m3a.img` = `1883e346bd85a59979fd97a7864ec78acb8fdd9036d7a9fa45ccc2143b6023eb`.
  - Write: `dd if=/tmp/boot-m3a.img of=/dev/block/mmcblk0p10 bs=65536; sync` (`8,849,408` B / `135+1` records).
  - Three-way verification (`BOOT_m3a_readback.img`, `13,631,488` B): prefix `1883e346...` (`True`), full `59608168a9d4badd1f3baca9622a199dcd0340a75f719c105dd8052f924b6363` (`True`), tail `[8849408:]` unchanged vs `BOOT_m2a_readback.img` (`True`).
  - `m2_crc32` (`m3a.disasm` `0xe30..0xe70`): 16-entry nibble table, `11` instructions/byte (`~95.8M` fetches across `8.71` MB -> `[GUESS]` `~9.6–19.2` s at `100–200` ns/uncached fetch).
- **[VERIFIED] QEMU Run #3 (`TEST-ONLY` `/chosen/random-seed` + bounded `pe_serial.c:816`, [0016](../patches/0016-pexpert-pe_serial-bound-uart-wait.patch)):**
  - Zero exceptions! Passed `_early_random()`, `kernel_bootstrap()`, `PE_init_platform(TRUE)`, and reached IOKit (`0x805a9050..0x805a9098`, `IOConditionLock`/service init waiting on real timer/GIC hardware).
- **[VERIFIED] `M3b.1` & `M3b.2` Built & QEMU-Verified (Not Staged in TWRP, [0017](../patches/0017-arm-start-m3b-fb-canaries.patch)):**
  - `m3b-loader.bin` (`M3A_JUMP=1`, `serial=0`): `37,248` B (`dd351b7e...`). Both `start.o` builds have `0` `ldrd`/`strd` insns.
  - `boot-m3b1.img` (`M3B_CANARY=1`): `8,849,408` B, SHA-256 `57261214ea66c3cca3083be44a0f06ee4b16145cb73b65d0c6fe0e500cd65746`, expected full `fe5fe11b703dbbaf97a538faace55872c0581bc14d706bd1cdfcae46101986bd`; QEMU FB `0x57E05000`: Canary 1 Green (`0xFF00FF00`) = `True`.
  - `boot-m3b2.img` (`M3B_CANARY=2`): `8,849,408` B, SHA-256 `5deb91cf2f9f2e2cd1fb98bca50d58b4d0596b7dec85dc4c05a9a467eea9c036`, expected full `f9ca467fb098504141c5f3e73651a9337fdd172cab1a59c9ccf1c14a5bce2f55`; QEMU FB `0x57E05000`: Canary 1 Green (`0xFF00FF00`) = `True` + Canary 2 Cyan (`0xFF00FFFF`) = `True`.

## `M3a` Panic Decode, PIC Audit Fix, Relocated QEMU Test & `M3b.1`/`M3b.2` Rebuild (2026-12-07)
- **[VERIFIED] `M3a` Phone Video (`media_1796615910803_bf5517ea.mp4`, `16.53 s` @ `30.000 fps`, continuous unedited):**
  - Timeline: TWRP System tap `t=2.10 s` -> splash `2.13..6.73 s` -> loader `t=6.83 s` (`SEG 0 COPY/CRC __TEXT` took `~3.8 s`, `t=6.83..10.63 s`; `SEG 1..4` took `~0.6 s`, `t=10.63..11.23 s`; **`~4.4 s` total**) -> `MACHO rc=0 seg=5`, `VA=80001000..808A64C8`, `ENT VA=8018E084 PA=` (cut off by rolling shutter at `t=11.27 s`) -> Stages `1..7` + `!!! M2 PANIC: DATA ABORT !!!`:
    `LR=20009EF0 SPSR=800001D3 DFSR=00000008 DFAR=00002B97 IFSR=00000000 IFAR=00050000 SCTL=00C5187D SP_E=20011178 R0=2000EE98 R1=00002B96 R2=0000005F R3=2000EE98`.
  - **Root Cause (`[VERIFIED]`):** `LR - 8 = 0x20009EE8` (`m3a.elf` `0x1EE8` inside `m1_strcmp`: `ldrb r0, [r1, #1]!`). `m3a_expected_segs` in `.data` (`0x3100..0x3164`) held 5 unrelocated `const char *name` link-time offsets (`0x00002B97` = `"__TEXT"`, `0x2B9E`, `0x2BA5`, `0x2BAB`, `0x2BB2`) because `m2_start.S` only relocates `.got`. `DFSR=0x8` = Synchronous External Abort on `0x00002B97`. Previous QEMU missed it because `m3a_qemu.c` ran linked at its load address without running `m3a.bin` from `0x20008000`.
  - **Lesson (`[VERIFIED]`):** **QEMU tests MUST load `-fPIC` binaries at `load_addr != link_addr` (`0x20008000` / `0x40008000 != 0x0`) and fault-map `[0x0..0x100000)`.**
- **[VERIFIED] Fix, Build Check & Relocated QEMU Verification (`M3a` Re-Staged at `/tmp/boot-m3a.img`, No Flash):**
  - Replaced `const char *name` with inline `char name[16]` in [m3a_expected.h](../src/m2/m3a_expected.h); aligned header/RD prints to `<= 32` cols and added `m1_console_flush` per segment in [m2_main.c](../src/m2/m2_main.c).
  - Build check (`readelf -S -r` + `-Wl,-q` `m3a.check.elf`): **`0` `.data` bytes**, **`0` `R_ARM_ABS32` outside `.got`** across `m3a.elf`, `m2.elf`, `m1b.elf`, and `m1.elf`.
  - Relocated QEMU (`load_addr = 0x20008000 != 0x0`): old `m3a_old_buggy.bin` reproduced exact `DFSR=0x5 DFAR=0x2b97` panic; fixed `m3a.bin` passed with `0` exceptions, Stages `1..10`, all `5` `MATCH` lines, `CRC 5/5 PASS`, and `M3a PASS - NOT JUMPING` decoded directly from `0x57E05000`.
  - Fixed `boot-m3a.img`: `8,849,408` B, SHA-256 `29908294207903823b1ec7fd3b348a76bb655f1e0608e62baefcbe412e95a795`, expected full `dbd6cf7cd97d32c19830ba967c7fdefbc66045b4c7c8c07172459dae02506159`. Staged at `/tmp/boot-m3a.img` in TWRP RAM (`<DEVICE_SERIAL>`).
- **[VERIFIED] `M3b.1` & `M3b.2` Rebuilt on Fixed Loader (Not Staged in TWRP):**
  - Added `wdt@101C0000` read + vendor `s3c2410wdt_stop_intclear` sequence (`WTCON &= ~(1<<5 | 1<<2 | 1)`, `WTCLRINT = 1`), full black `0xFF000000` screen clear + `"JUMP"` before jump (`m3b-loader.bin` `37,440` B, `ZERO .data`, `ZERO R_ARM_ABS32` outside `.got`).
  - Updated [start.s](../src/xnu-4570.71.2/osfmk/arm/start.s) ([0017](../patches/0017-arm-start-m3b-fb-canaries.patch)): `540x60` Vivid Violet bar (`0xFF8000FF`, `y=100..159`) before MMU (`M3b.1`) + `540x60` Bright Coral bar (`0xFFFF4500`, `y=200..259`) after MMU ON via `0x57E00000` 1 MiB IO section (`M3b.2`), zero `ldrd`/`strd`.
  - Relocated QEMU (`0x40008000 V=P` != link `0x0`, `WTCON=0x8025` -> `0x8000`, `WTCLRINT=1`): `boot-m3b1.img` (`8,849,408` B, `8408e344...`, exp full `26e10a39...`, `bar1_violet=2607/3240`); `boot-m3b2.img` (`8,849,408` B, `417d937f...`, exp full `d12c10f2...`, `bar1_violet=2606/3240`, `bar2_coral=2607/3240`). Note: QEMU also revealed XNU `gPanicBase` (`pe_init.c`) writes `0x170`-byte panic records into `FB_ADDR` (`0x57E050C0..`) if `IOPlatformExpert` panics after `arm_vm_init`, leaving >80% of both `540x60` bars clearly visible.

## Fixed `boot-m3a.img` Verified Flash, `0xC0000000` FB Overlap Proof & `M3b` Breadcrumbs/Pause (2026-12-07)
- **[VERIFIED] Fixed `boot-m3a.img` Flashed & Three-Way Verified on `/dev/block/mmcblk0p10` (Phone stays in TWRP):**
  - Preflight (`<DEVICE_SERIAL>` TWRP): `by-name/BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B); `/tmp/boot-m3a.img` = `29908294207903823b1ec7fd3b348a76bb655f1e0608e62baefcbe412e95a795`.
  - Write: `dd if=/tmp/boot-m3a.img of=/dev/block/mmcblk0p10 bs=65536; sync` (`8,849,408` B / `135+1` records, `0.595 s`), pulled `BOOT_m3a_fixed_readback.img` (`13,631,488` B).
  - Three-way verification: prefix (`8,849,408` B) = `29908294...` (`True`), full (`13,631,488` B) = `dbd6cf7cd97d32c19830ba967c7fdefbc66045b4c7c8c07172459dae02506159` (`True`), tail (`[8849408:]` vs `BOOT_m3a_readback.img`) = `True`.
- **[VERIFIED] + [INFERRED] Framebuffer Overlap (`0x57E050C0..`) Root Cause:**
  - Neither QEMU RAM (`physBase=0x44000000, memSize=0x08000000 -> 0x4C000000`) nor phone RAM (`physBase=0x30000000, memSize=0x20000000 -> 0x50000000`) overlaps `0x57E05000` (`[VERIFIED]`). `check_for_panic_log()` (`pe_init.c:74-118`) returns early (`gPanicBase = 0`) (`[FROM SOURCE]`).
  - `arm_vm_init.c:505` calls `pmap_bootstrap((gVirtBase + MEM_SIZE_MAX + 0x3FFFFF) & 0xFFC00000)` -> `0xC0000000`. `video_console.c:2862` (`initialize_screen`) calls `io_map_spec(0x57E05000, round_page(960*2160), VM_WIMG_IO)`, mapping `VA 0xC0000000 -> PA 0x57E05000` (`[FROM SOURCE]`).
  - **QEMU `undef_from_kernel` (`0x8018c0fc`) gdbstub check (`[VERIFIED]` hits `0..2` + `[INFERRED]` continuation into `0xC0000000`):** At Hit 0 (`0x8018c0fc`), `SP = 0xC9CABE30` (`gva2gpa = 0x44B34E30`, normal kernel RAM, NOT FB), `LR = 0x80047114` (`_DebuggerSaveState`), `*(LR-4) = 0xeb04ea57`. Hits 1 and 2 show `SP` decrementing by `0x170` (`368` B) per trap (`0xC9CABCC0`, `0xC9CABB50`). `[INFERRED]` Continued recursion walks `SP` down into `VA 0xC0000000..0xC01FA400` (`PA 0x57E05000..0x57FFF400`), consistent with `0x57E39C60` in `m3b2_fb.bin` containing `0x806ca3e9`, `0x8018c7cc`, and `0xc0035f30` (`5,632 / 32,400` pixels lost in `y=100..159`, `96` px/row diagonal stripes).
- **[VERIFIED] `M3b` Breadcrumbs (`0x26E00000`), Bottom Status Block, ~3 s Pause & Conditional WDT (`m3b1`/`m3b2`, NOT Staged in TWRP):**
  - `0x26E00000` record (`24` B): `+0x00` magic `0x4A324243` (`"J2BC"`), `+0x04` `loader_stage` (`1..5`), `+0x08` `boot_count`, `+0x0C` `wdt_wtcon`, `+0x10` XNU canary 1 (`0xC0010001`, MMU off), `+0x14` XNU canary 2 (`0xC0020002`, MMU on via 1 MiB IO section `0x26E00000`).
  - `m2_main.c` clears `y=0..819` (`0xFF000000`) + `"JUMP"` at `(8, 8)`, renders bottom status block `y=820..959` (`0xFF101820`) with `BCNT`, `STG`, `WDT`, `DAT`/`CNT`, conditional WDT disable (only writes if `WTCON & (1<<5)`, else prints `"WDT ALREADY OFF (NO WRITE)"`), `PAUSE ~3s BEFORE JUMP...` (`60,000,000` iters; `100,000` under `-DQEMU_FAST_PAUSE=1`), `"JUMPING NOW"`.
  - `m3b-loader.bin`: `37,952` B (`6dfefb52...`, `ZERO .data`, `ZERO R_ARM_ABS32` outside `.got`). Both `start.o` builds: `0` `ldrd`/`strd`.
  - Relocated QEMU (`0x40008000 V=P` != `0x0`, `WTCON=0x8025` -> `0x8000`, `WTCLRINT=1`, `0x58200000` breadcrumbs `magic=0x4a324243, stage=5, count=1, saved_wtcon=0x8025`, `jump_txt=196`, `status_bg=0xff101820`, `status_txt>10000`):
    - `boot-m3b1.img` (`-DM3A_USE_EXPECTED=1`, `m3b-m3b1-loader.bin` `38,600` B `dc4be918...`): `8,849,408` B, SHA-256 `087be9b789b8820e161901869fcd2f0266462bb8ffd881b9c427e5da88a057ad`, expected full (over `BOOT_m3a_fixed_readback.img`) `56491011e081663b2e1fe7604f551a2f9216bbf862b8ef688654897cdf3619d2` (`bar1_violet=3240/3240`, `bar2_coral=0/3240`). Negative corrupted-`__TEXT` QEMU test stopped at `stage=2` (`M3a FAIL - HALTING`, `bar1_violet=0/3240`); all 4 `0x26E00000` record tests passed.
    - `boot-m3b2.img` (`-DM3A_USE_EXPECTED=1`, `m3b-m3b2-loader.bin` `38,600` B `60eb15e4...`): `8,849,408` B, SHA-256 `5d5006ef3b6682705525f81b529d5812075a78a801ffe9ea1782a2b378d86cd2`, expected full (over `BOOT_m3a_fixed_readback.img`) `18e765f1dc7044fef7e4a1f9112e7ca38a62f38d004f86eba53e277b2b5db359` (`bar1_violet=2606/3240`, `bar2_coral=2607/3240`).
- **[VERIFIED] `M3a` Hardware Pass (`media_1796670805901_290d2bdb.mp4`, `1920x1080 @ 30.000 fps`, `8.07 s`):**
  - Sharpest final frame (`idx=235`, `t=7.83 s`, zero panic): all 10 stage squares (`1..10`), `RD=MACHO 22000000 8717512`, `SEG 0..4 COPY/CRC`, `MACHO rc=0 seg=5`, `VA=80001000..808A64C8`, `ENT VA=8018E0B4 PA=3018E0B4`, all 5 green `MATCH` lines (`__TEXT` `25FA3EA6`, `__DATA` `E703AAFD`, `__KLD` `FA0A9C46`, `__LAST` `0B8CED35`, `__LINKEDIT` `58E1867A`), `CRC 5/5 PASS`, **`M3a PASS - NOT JUMPING`**. Real `xnu-4570.71.2` (`8,717,512` B) unpacked and CRC32-verified in DRAM at `0x30001000..0x308A64C8` on `SM-J200G`. Measured `SEG 0 COPY` (`t=1.63 s`) to `PASS` (`t=7.10 s`) = `5.47 s` (`164` frames).

## `boot-m3b1.img` Stage 2 Verified Flash & 16-Word Retention Zeroing (2026-12-08)
- **[VERIFIED] `LC_UNIXTHREAD` Entry PCs (from packaged image bytes):** `boot-m3a.img` = `0x8018E0B4` (included a `0x30`-byte pre-`_start` diagnostic block in `_start_cpu`); `boot-m3b1.img` = `0x8018E084` (`PA 0x3018E084`); `boot-m3b2.img` = `0x8018E0B8`.
- **[VERIFIED] QEMU Canary 1 Store (`PA 0x4418E094`):** Breakpoint hit with `R0=0x448A8000`, `R1=0x26E00010`, `R2=0xC0010001`, insn `0xE5812000` (`str r2, [r1]`).
- **[VERIFIED] `boot-m3b1.img` Flashed & Three-Way Verified on `/dev/block/mmcblk0p10`:**
  - Preflight: `BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B), prior `M3a` prefix `29908294...`, `/tmp/boot-m3b1.img` = `087be9b789b8820e161901869fcd2f0266462bb8ffd881b9c427e5da88a057ad`.
  - Write (`dd` + `sync`, pulled `BOOT_m3b1_readback.img`): prefix `087be9b789b8820e161901869fcd2f0266462bb8ffd881b9c427e5da88a057ad` (`True`), full `56491011e081663b2e1fe7604f551a2f9216bbf862b8ef688654897cdf3619d2` (`True`), tail vs `BOOT_m3a_fixed_readback.img` (`True`).
- **[VERIFIED] Full 16-Word Retention Test (`0x26E00000..0x26E0003C`) & Zero Reset:**
  - Wrote `0xCAFE0000..0xCAFE000F`, `adb reboot recovery`: **all 16/16 words `SURVIVED`**.
  - Zeroed all 16 words (`0x26E00000..0x26E0003C` = `0x00000000`), `sync`, read back: **all 16/16 words verified `0x00000000`**. Ready at GATE for user hardware test (nothing staged for `M3b.2`).

## `M3b.1` Hardware Pass: First Live Jump into Real `xnu-4570.71.2` `_start` (`SM-J200G`, 2026-12-08)
- **[VERIFIED] `M3b.1` Hardware Video (`Sequence_03.mp4` / `media_1796673827272_dbca9fb4.mp4`, `1280x720 @ 30.000 fps`, `32.60 s`):**
  - `idx=15` (`t=0.50 s`): splash / loader starts -> `idx=191` (`t=6.37 s`): `CRC 5/5 PASS` (`__TEXT` `47069535`, `__DATA` `CB753B7A`, `__KLD` `18846FD7`, `__LAST` `B767B376`, `__LINKEDIT` `BC584034`), `DT PA=308A7000 VA=808A7000 LEN=1788`, `BA=308A8000 TOP=308AC000`.
  - `idx=192` (`t=6.40 s`): top cleared to black + `"JUMP"`, bottom status block: `M3b JUMP -> PA=3018E084`, `BCNT=1 STG=4 WDT=00008021`, `DAT=8000 CNT=564B`, **`WDT DISABLED->00008000`** (`WTCON` bit 5 cleared!).
  - **`60,000,000` `nop` pause duration (`[VERIFIED]`):** `6.40 s -> 30.27 s` = **`23.87 s`** (`0.398 us`/iter in Strongly-Ordered `VA=PA` memory; prior `2–4 s` `[GUESS]` was off by `~8x`).
  - `idx=908` (`t=30.27 s` -> end `32.57 s`): `JUMPING NOW` printed, loader disabled MMU/caches and jumped to `PA 0x3018E084`, and **XNU `_start` drew a clean, full-width Vivid Violet bar (`y=100..159`, `8,023`–`8,218` violet px in 720p camera frame, zero diagonal stripes/noise)** across the `2.30 s` remaining in the video (`2.30 s` after the bar is **not** evidence of long-term stability).
- **[UNKNOWN] TWRP `0x26E00000..0x26E0003C` Readback (`0xFFFFFFFF`):**
  - All 16 words read `0xFFFFFFFF` (cause **`[UNKNOWN]`**: Step B used the same 10 s `Vol Down + Power`, 3 s wait, `Vol Up + Home + Power` and retained `0xCAFE2027`, so "cold wait wiped it" would contradict Step B). Read-only control check in TWRP: `/sbin/devmem 0x26E00000 32` -> `0x0` (`rc=0`), `/sbin/devmem 0x27603FF8 32` -> `0x4D474F4C` (`"LOGM"`, `rc=0`), `/sbin/devmem 0x26E00040 32` -> `0xFFFFFFFF`. Source check (`kernel_src/patches_export/0001-*.patch`): `exynos_ss_fixmap()` writes `0x00` (never `0xFF`) to enabled `ess_items`, and `/proc/iomem` lists `20000000-5f4fffff : System RAM` with only `mfc_nfw` in `/proc/device-tree/reserved-memory`. Zeroed all 16 words (`0x00000000` verified).
- **[VERIFIED] `boot-m3b1.img` Image Audit (`__start` -> `arm_init`):** Zero banked-register `mrs`/`msr` (`mrs fp, CPSR` / `msr CPSR_x, fp` only), zero `c15` CP15 accesses; all `mrc`/`mcr p15` accesses are standard ARMv7-A VMSA/Cortex-A7 r0p3 (`0x410FC073`) registers.
- **[VERIFIED] Rebuilt `M3b.2` (`boot-m3b2.img`, NOT Staged in TWRP):**
  - `start.s` ([0017](../patches/0017-arm-start-m3b-fb-canaries.patch)): removed duplicate pre-MMU `M3B_CANARY >= 2` blocks so Canary 2 runs **only** after `SCTLR.M = 1` in `join_start` (lines `401..418` after edit).
  - `m2_main.c`: `M3B_PAUSE_ITERS = 8,000,000` (`~3.18 s` at measured `0.398 us`/iter), double `WTCNT` readback (`CNT=%04X->%04X`), `PFR1`/`ISAR0` line (`7`-line status block in `y=820..959`).
  - `boot-m3b2.img`: `8,849,408` B, SHA-256 `c79d2545500396dedc3ce6356f9b4a166fc4b7693c28a2a2928ff24df65b67c4`, expected full (over `BOOT_m3a_fixed_readback.img`) `e18fceb8ca3111d325f4f45591a175ac38fe453a1f3e25adc677a61fab64a344`. Relocated QEMU: `bar1_violet=2607/3240`, `bar2_coral=2606/3240`, `WDT=0x8000`, `WTCLRINT=1`; negative corrupt-`__TEXT` test stopped at `stage=2` (`fail_bg=138`, `bar1=0`, `bar2=0`).
- **[VERIFIED] + [FROM SOURCE] Pre-Run-A Memory/Source Audit & Run A Setup (`2026-12-08`):**
  - `1a` (`0x26E00000..0x26E00400` + 64 KiB steps to `0x26EFFFFF` + `0x26DFFFF0`, `0x27620000`): `0x26E00000..0x26E0003C` = `0x00000000`, all remaining sampled words = `0xFFFFFFFF`. `/proc/config.gz` absent in TWRP; `/proc/kallsyms` has `exynos_ss_*` symbols, `/proc/cmdline` has `sec_debug.level=0 ess_setup=0x26000000 sec_debug.reset_reason=5`, `dmesg` has no `exynos-snapshot` lines (`sec_debug_init()` disables `exynos_ss_setup()` at `drivers/trace/exynos-ss.c:1721-1725`; `ess_items[3]` = `log_pstore` / `log_radio` `SZ_2M` `0x26E00000..0x26FFFFFF`).
  - `3a` (`start.s:211-240, 395-418`, `proc_reg.h:549, 569, 652, 828`): `PRRR_SETUP = 0x1F08022A`, `NMRR_SETUP = 0x01210121`, `CACHE_ATTRINDX_DISABLE = 0x3` -> `PRRR.TR3 = 0b00` (**Strongly-Ordered, Non-cacheable** under `TRE=1`) for both `0x57E00000` and `0x26E00000` sections -> no `DCCMVAC` needed (`boot-m3b2.img` `c79d2545...` unchanged).
  - Run A staged in TWRP: `0x26E00000..0x26E0003C` zeroed (`0x0`), `0x26E00040..0x26E0007C` = `0xCAFEA000..0xCAFEA00F`, `0x26EFFFFC` = `0xCAFEA0EE`, `0x27620000` = `0xCAFEA0FF`, synced and read back. Ready for Run A.
- **[VERIFIED] Post-Violet-Bar Retention Check (`2026-12-08`, user ran full boot past Violet bar -> 10 s Vol Down + Power -> 3 s wait -> TWRP):**
  - Read before zeroing: `0x26E00000..0x26E0003C` (16 words) = ALL `0xFFFFFFFF`; `0x26E00040..0x26E0007C` (`0xCAFEA000..0F` patterns) = ALL `0xFFFFFFFF`; `0x26EFFFFC` = `0xFFFFFFFF`; `0x27620000` = `0xFFFFFFFF`; `0x27603FF8` = `0x4D474F4C` (`"LOGM"` — rewritten by TWRP at boot, not a retention control).
  - **Interpretation:** Record all-ones **and** patterns all-ones -> **something scrubbed or lost the entire region (`0x26E00000`–`0x27620000`), not specific to the 16 record words**. Still `[UNKNOWN]` whether the force-off/reboot path or XNU after the Violet bar caused it (real Run A needed: cut power during pause *before* XNU runs).
  - Re-staged fresh patterns for REAL Run A: `0x26E00000..0x26E0003C` = `0x00000000`, `0x26E00040..0x26E0007C` = `0xCAFEB000..0xCAFEB00F`, `0x26EFFFFC` = `0xCAFEB0EE`, `0x27620000` = `0xCAFEB0FF`, synced and read back. Waiting for user before starting.
- **[VERIFIED] REAL Run A Result (`2026-12-08`, user cut power during loader pause before XNU ran -> TWRP):**
  - Read before zeroing: `0x26E00000..0x26E0003C` (16 words) = ALL `0xFFFFFFFF`; `0x26E00040..0x26E0007C` (`0xCAFEB000..0F`) = ALL `0xFFFFFFFF`; `0x26EFFFFC` = `0xFFFFFFFF`; `0x27620000` = `0xFFFFFFFF`; `0x27603FF8` = `0x4D474F4C` (`"LOGM"` — TWRP rewrites at boot, not a retention control).
- **[INCOMPLETE-ISOLATION -> UPDATED]** Run A (`2026-12-08`): User later clarified **`XNU DID run`** in that run (let it reach the Violet bar before cutting power). Therefore, **retention loss to `0xFFFFFFFF` is NOT isolated to the force-off path — it may be caused by XNU or by the force-off/reboot path.** Plainly: the record does not survive that sequence, so for `M3b.2`/`M3b.3` the screen is the evidence.

## `boot-m3b2.img` Flashed & Verified + Warm-Reset WDT Self-Test Design (`2026-12-08`)
- **[VERIFIED] `boot-m3b2.img` Flashed & Three-Way Verified on `/dev/block/mmcblk0p10` (Phone stays in TWRP):**
  - Preflight (`<DEVICE_SERIAL>` TWRP): `BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B), prior `M3b.1` prefix `087be9b7...`, `/tmp/boot-m3b2.img` = `c79d2545500396dedc3ce6356f9b4a166fc4b7693c28a2a2928ff24df65b67c4`.
  - Write (`dd` + `sync`, pulled `BOOT_m3b2_readback.img`): prefix `c79d2545500396dedc3ce6356f9b4a166fc4b7693c28a2a2928ff24df65b67c4` (`True`), full `e18fceb8ca3111d325f4f45591a175ac38fe453a1f3e25adc677a61fab64a344` (`True`), tail vs `BOOT_m3b1_readback.img` (`True`).
- **[FROM SOURCE] `sec_debug.reset_reason=5` (`drivers/staging/samsung/sec_debug.c:570-599`):** `enum sec_debug_reset_reason_t`: `RR_S=1` (`SPON`), `RR_W=2` (`WPON` WDT), `RR_K=4` (`KPON` panic), **`RR_M=5` (`MPON` manual/power-key reset)**, `RR_P=6` (`PPON`). S-Boot `RST_STAT` / `INFORM` strings (`sboot_strings.log:657-686`): `ani_upload_4_watchdog_reset.jpg` exists in S-Boot (`debug level` gated). PMU citations (`[FROM SOURCE]`): `EXYNOS3475_PA_PMU = 0x10460000` (`mach/map.h:93`), `RST_STAT = +0x0404` (`pmu_cal_sys_exynos3475.h:109`), `SYSIP_DAT0/INFORM4 = +0x0810` (`pmu_cal_sys_exynos3475.h:149`, `common.c:1141`).

## `M3b.2` Hardware Pass: XNU `TTBR0`/`TTBR1` MMU Enabled on `SM-J200G` (`2026-12-08`)
- **[VERIFIED] `M3b.2` Hardware Video (`LMC_20261208_101328887.mp4`, `1080x1920 @ 30.000 fps`, `62.07 s`):**
  - `t=10.00 s` (`idx=300`): loader start -> `t=15.33..15.50 s` (`idx=460..465`): `CRC 5/5 PASS` (`__TEXT` `43C9CE8E`, `__DATA` `6CA621FA`, `__KLD` `A749DCC0`, `__LAST` `D169E3EA`, `__LINKEDIT` `42431CD3`), `DT PA=308A7000 VA=808A7000 LEN=1788`, `BA=308A8000 TOP=308AC000`.
  - `t=15.53 s` (`idx=466`): `JUMP` + bottom status block (`BCNT=1 STG=4 WDT=00008021`, `DAT=8000 CNT=0040->0040` frozen WDT, `WDT DISABLED->00008000`, `PFR1=00011011` `[19:16]=1` Generic Timer, `[15:12]=1` Virt Ext, `[7:4]=1` Security Ext, `[3:0]=1` ARM/Thumb per `ARMv7-A ARM B4.1.90`, `ISAR0=02101110`, `PAUSE ~3s BEFORE JUMP...`).
  - `t=18.03 s` (`idx=541`, `2.50 s` pause): `JUMPING NOW`, **BOTH Vivid Violet (`y=100..159`, `71,734` px, ~90% of camera bbox; bbox counts do not measure completeness) AND Bright Coral (`y=200..259`, `70,666` px) bars appear cleanly on camera** (zero stripes, zero noise), remaining visible for `44.00 s` (`t=18.03 s -> 62.03 s`; note: `44.00 s` with no change does NOT show XNU is running — a silent hang looks identical).
- **[VERIFIED] TWRP `0x26E00000..0x26E0003C` Readback:** All 16 words `0xFFFFFFFF` (expected after force-off); zeroed and verified `0x00000000`.

## `M3b.3` Built & QEMU-Verified (Multi-Canary + Exception Bars + `CNTFRQ`/`CNTPCT`, NOT Staged) (`2026-12-08`)
- **[VERIFIED] Loader (`m2_main.c`, `m3b-m3b3-loader.bin` `38,864` B, `c29fe948...`, `ZERO .data`, `ZERO R_ARM_ABS32` outside `.got`):**
  - Expanded bottom status block (`y=764..959`, `origin_y=770`, all 8 lines visible without scrolling), adding `FQ=%X T=%08X->%08X` (`CNTFRQ` + double 64-bit `CNTPCT` read behind `VBAR` `m2_panic`).
- **[VERIFIED] XNU `M3B_CANARY=3` (`boot-m3b3.img`, `8,849,408` B, SHA-256 `14364f7b66481552019c74371617bb3c97c2391cfcef3507b16709af48c06556`, expected full over `BOOT_m3b2_readback.img` `0b24ec569396d746c9097deb449f05f841a9e0ac3fbdf08c7b17adea29faa528`):**
  - Progress bars (rows `100..409`): Violet (`100..159`), Coral (`200..259`), Royal Blue (`270..289`, `join_start_1` pre-`arm_init`), Gold (`300..319`, `arm_init` entry), Hot Pink (`330..349`, after `PE_init_platform(FALSE)`), Turquoise (`360..379`, after `arm_vm_init()` + `ml_io_map` -> `m3b_fb_va`), Bright Mint (`390..409`, `machine_startup()`/`kernel_bootstrap()` entry).
  - Exception bars (rows `435..474`): Orchid (`435..449`, `DebuggerWithContext()` / `panic_trap_to_debugger()`), stackless vector bands (`locore.s`): Crimson (`460..464`, `fleh_undef`), Chartreuse (`465..469`, `fleh_prefabt`), Sky Blue (`470..474`, `fleh_dataabt`).
  - Relocated QEMU (`0x40008000`): all 7 progress bars `100.0%` + `Orchid` (`8100/8100`), `fleh_undef` `Crimson` (`2700/2700`), `fleh_dataabt` `Sky Blue` (`2700/2700`) all `100.0%`; negative corrupt-`__TEXT` test stopped at `stage=2` (`bar1=0`, `fail_bg=138`).

## `M3b.3` Stage 1 Audit & Stage 2 Verified Flash (`2026-12-09`)
- **[FROM SOURCE] Stage 1 Pre-Flash Source & Binary Audit (All 6 Checks PASS):**
  1. **`TTBCR` (`start.s:75,172`, `proc_reg.h:614`):** `TTBCR = TTBCR_N_1GB_TTB0 = 0x2` (`[0x00000000..0x3FFFFFFF]` -> `TTBR0`; `[0x40000000..0xFFFFFFFF]` -> **`TTBR1`**). `VA 0x57E93620` (`bits[31:30] = 0b01 != 0`) translates via **`TTBR1`** (`boot_ttep` in `start.s:171`, `boot_tte[0x57E]` at `start.s:213-225`) at canaries (a), (b), and (c).
  2. **Identity Map & `ml_io_map()` (`arm_vm_init.c:376-530`, `io_map.c:71-104`, `pmap.c:2586-2625`):** `arm_vm_init()` copies all `boot_tte` -> `cpu_tte` (`line 376`) and clears only `[ttenum(gPhysBase), ttenum(gPhysBase+gPhysSize))` = `[0x300, 0x500)` (`lines 381-396`), so `cpu_tte[0x57E]` remains valid after `arm_vm_init()` (`[FROM SOURCE]`). At `arm_init.c:341`, `kernel_map == VM_MAP_NULL` (`osfmk/vm/vm_kern.c:1286` creates it later inside `kernel_bootstrap()`), `vm_initialized == FALSE`, and `pmap_bootstrap(0xC0000000)` (`arm_vm_init.c:505`, `pmap.c:2935`) + pre-allocated L2 tables for `12 MiB` `[0xC0000000..0xC0BFFFFF)` (`arm_vm_init.c:514-530`) guarantee `pmap_map_bd` cannot panic (`pmap.c:2610`). Being the first `ml_io_map()` call after `arm_vm_init()`, `m3b_fb_va = 0xC0000000` (`[INFERRED]` exact VA from call order).
  3. **Exception Macro (`locore.s:327-359,864-874,1010-1019`, `m3b3.macho`):** Clobbered banked `sp` (`sp_und`/`sp_abt`) is immediately overwritten on the next instruction by `VERIFY_EXCEPTION_MODE` (`locore.s:280`: `mrs sp, cpsr`) and `mrs sp, spsr` before any memory use; `r0-r3` are saved/restored via `m3b_exc_save` (`0x807100bc`, `4`-byte aligned); `r4-r12` and `lr` are untouched; zero `ldrd`/`strd` insns (`SCTLR.A` also cleared at `start.s:407`). Note on 3(c): if *both* `m3b_fb_va == 0` and `0x57E00000` identity map were gone, `str r1, [r0], #4` at `0x57E05000` would take a recursive Data Abort — impossible here because `boot_tte[0x57E]` -> `cpu_tte[0x57E]` is already mapped when `SCTLR.M|HIGHVEC` enables (`start.s:415`) and is never unmapped.
  4. **Image Header (`boot-m3b2.img` vs `boot-m3b3.img`):** Loader = `38,864` B (`0x97d0`, `48` B headroom before `r_off = 0xA000`); header diffs (`0..2048`) are ONLY `kernel_size` (`0x9758 -> 0x97d0`) and `ramdisk_size` (`0x8504c8 -> 0x850518`, `+80` B from `m3b3.macho`).
  5. **Timer Read & Trap (`m2_main.c:384-391`, `m2_apple_dt.c:136,169`):** `CNTFRQ`/`CNTPCT` reads run behind loader `VBAR` (`m2_vectors` -> `m2_panic`), catching `UNDEF` exceptions for Non-Secure SVC; however if Hyp firmware explicitly cleared `CNTHCTL.PL1PCTEN = 0` (`ARMv7-A ARM B4.1.27`, resets to `1`), `CNTPCT` (`mrrc ..., c14`) traps to Hyp (`HVBAR + 0x14`), bypassing loader `VBAR`. DT has `/cpus/cpu0/timebase-frequency = 24000000` (`24 MHz`) vs `/arm-io/timer/clock-frequency = 26000000` (`26 MHz` MCT); hardware `CNTFRQ`/`CNTPCT` behavior is `[UNKNOWN]` until phone test.
  6. **Post-`N41AP`-Panic XNU Path (`IOPlatformExpert.cpp:1782`, `debug.c:638-935`, `trap.c:219-240`, `kdp_core.c:1388-1413`):** `IOPanicPlatform::start()` -> `panic()` -> `Orchid` (`y=435..449`) -> `DebuggerTrapWithState()` (`TRAP_DEBUGGER 0xe7ffdeff`) -> **`fleh_undef` (`Crimson`, `y=460..464`)** -> `sleh_undef` (`EXC_BREAKPOINT`) -> `DebuggerCall` -> `handle_debugger_trap()` -> `debugger_collect_diagnostics()` (`consdebug_putc`: FB `cnputc` + bounded `serial_putc`; `paniclog` no-op without `pram`). With `debug=0x14e` (`DB_NMI 0x4`), `panicDebugging = TRUE` -> enters `panic_spin_shmcon()`, hits `assert(hwsd_info != NULL)` (`hwsd_info == NULL` without `/chosen/consistent-debug-root`) -> nested `panic()` up to `NESTEDDEBUGGERENTRYMAX=5` -> **`panic_spin_forever()` (`for (;;) {}`, no reboot)** while hardware WDT stays stopped (`WTCON = 0x00008000`).
- **[VERIFIED] Stage 2 Flash & Three-Way Verification (`<DEVICE_SERIAL>` TWRP, phone stays in TWRP):**
  - Preflight: `BOOT -> /dev/block/mmcblk0p10` (`13,631,488` B), prior `M3b.2` prefix `c79d2545500396dedc3ce6356f9b4a166fc4b7693c28a2a2928ff24df65b67c4`, pushed `/tmp/boot-m3b3.img` (`14364f7b66481552019c74371617bb3c97c2391cfcef3507b16709af48c06556`).
  - Write (`dd` + `sync`, pulled `j2-xnu/backups/BOOT_m3b3_readback.img`): prefix `14364f7b66481552019c74371617bb3c97c2391cfcef3507b16709af48c06556` (`True`), full `0b24ec569396d746c9097deb449f05f841a9e0ac3fbdf08c7b17adea29faa528` (`True`), tail `[8849408:]` unchanged vs `BOOT_m3b2_readback.img` (`True`, tail SHA-256 `4f74c2aa4a51486777f3ef1ea1dfc211b9b1c248084dac24c3d099d49378583a`).
- **[DESIGN ONLY] Binary-Cell `LR`/`DFAR`/`DFSR` Exception Display (Not Built):**
  - Proposed `3` rows (`y=485..539`, height `12` px per row + `9` px vertical gap = `54` px, strictly between Sky Blue `y=474` and bottom block `y=764`): `32` MSB-first bit cells per row (`14x12` px cell, `15` px pitch + `3` px extra per `4`-bit nibble gap -> `32*15 + 7*3 = 501` px width, centered at `x=19`), encoding **Row 0 = `LR` (`lr_und`/`lr_abt`)**, **Row 1 = `DFAR`/`IFAR`**, **Row 2 = `DFSR`/`IFSR`** (`Bright Cyan` `0xFF00FFFF` = `1`, `Dark Slate` `0xFF283038` = `0`), requiring `0` heap/stack/font.

## `M3b.3` Hardware Pass: XNU Reaches `kernel_bootstrap()` & `IOPanicPlatform` on `SM-J200G` (`2026-12-09`)
- **[VERIFIED] Hardware Video (`media_1796764260316_e2575466.mp4` / `LMC_20261209_023532475.mp4`, `1080x1920 @ 30.000 fps`, `2118` frames / `70.60 s`; no separate stills attached):**
  - Timeline: loader start `t=16.367 s` (`idx=491`, test grid; text `t=16.400 s` `idx=492`) -> `CRC 5/5 PASS` (`t=20.900..20.933 s`, `idx=627..628`: `__TEXT` `8D07272D`, `__DATA` `9390CE81`, `__KLD` `4D0B66E2`, `__LAST` `D169E3EA`, `__LINKEDIT` `7617D6F3`) -> `JUMP` + 7 status lines (`t=21.033 s`, `idx=631`) -> `3.23 s` pause -> `JUMPING NOW` + **Violet..Turquoise + Bright Mint (mid-scan)** (`t=24.267 s`, `idx=728`) -> all 7 progress bars **Violet..Bright Mint complete** (`t=24.300 s`, `idx=729..730`) -> **`Orchid` (`DebuggerTrapWithState`) + `Crimson` (`fleh_undef` `TRAP_DEBUGGER`)** mid-scan (`t=24.367 s`, `idx=731`, `Sky Blue` absent) -> **`Orchid + Crimson + Sky Blue` (`fleh_dataabt`)** all complete (`t=24.400 s`, `idx=732`) -> **no change for `46.17 s`** through end of video (`t=70.567 s`, `idx=2117`, zero text/stripes/noise/reset).
  - Bottom Status Block (`idx=632..2100`): `M3b JUMP -> PA=3018E084`, `BCNT=1 STG=4 WDT=00008021`, `DAT=8000 CNT=7780->7780`, `WDT DISABLED->00008000`, `PFR1=00011011 ISAR0=02101110`, **`FQ=0 T=00000000->00000000`**, `PAUSE ~3s BEFORE JUMP...`, `JUMPING NOW`.
  - **CP15 Generic Timer Result (`[VERIFIED]` / `[GUESS]`):** `CNTFRQ = 0`, `CNTPCT = 0x00000000 -> 0x00000000` over `50,000` `nop` loop iterations (`~16–20 ms` `[GUESS]`, calibrated from `8M` pause `3.23 s` = `0.404 us/iter`), giving **0 Hz** tick rate (stopped/disabled on S-Boot NWd SVC). Confirms `/cpus/cpu0/timebase-frequency = 24000000` is unrelated to CP15 `CNTFRQ` and XNU must use **Exynos MCT (`mct@100B0000`, `clock-frequency = 26000000`)**.
  - **Why `Orchid`, `Crimson`, and `Sky Blue` lit on hardware (`[INFERRED]` from QEMU + `[FROM SOURCE]`):** On `SM-J200G`, `IOPanicPlatform::start()` -> `N41AP` panic (`Orchid`) and `SavePanicInfo(NULL)` (`Sky Blue`, [model_dep.c:603](../src/xnu-4570.71.2/osfmk/arm/model_dep.c#L603), no `"pram"` node in DT -> `DFAR = 0x00000014`) are **`[INFERRED]`** (same bar pattern as QEMU, before console text was enabled). **Correction:** `"Crimson on hardware proves mrs lr_und runs cleanly"` was WRONG because `Crimson` is drawn at `fleh_undef` entry ([locore.s:352](../src/xnu-4570.71.2/osfmk/arm/locore.s#L352)), *before* `undef_from_kernel` (`mrs r4, lr_und` at [locore.s:435](../src/xnu-4570.71.2/osfmk/arm/locore.s#L435)); absence of stack-corruption recursion on hardware is `[INFERRED]` from clean non-striped `Crimson` and `Sky Blue` bands, not directly proven by `Crimson` entry alone.
- **[VERIFIED] TWRP `0x26E00000..0x26E0003C` Readback:** All 16 words read `0xFFFFFFFF` (`rc=0`), then zeroed to `0x00000000` and verified (`rc=0`).
- **[VERIFIED] PC-Only Checks (`boot-m3b3.img` & `locore.s`):**
  - Recomputed segment CRC32s from `boot-m3b3.img` bytes: `__TEXT = 8D07272D`, `__DATA = 9390CE81`, `__KLD = 4D0B66E2`, `__LAST = D169E3EA`, `__LINKEDIT = 7617D6F3` — 5/5 exact match vs [m3b3_expected.h](../src/m2/build/m3b3_expected.h) and on-screen loader output.
  - `mrs r4, lr_und` (`0xE1064300`) in `undef_from_kernel` ([locore.s:435](../src/xnu-4570.71.2/osfmk/arm/locore.s#L435)) runs in **`SVC` (`0x13`) / `IRQ` (`0x12`) / `FIQ` (`0x11`)** mode via `ELSE_IF_KERNELMODE_EXCEPTION`, **never** `UND` (`0x1b`), so per `ARMv7-A ARM B9.3.10` it is **legal** on Cortex-A7 (`PFR1[15:12] = 1`).
  - **QEMU `virtualization=on` vs `virtualization=off` Check (`[VERIFIED]` on `m3b3-reloc-qemu.elf`):** With `virtualization=off` (`ID_PFR1[15:12]=0`), `mrs r4, lr_und` trapped recursively `44` times (`132` Undefs + `106,780` guard-page Data Aborts starting at `DFAR=0xca067ef0, DFSR=0x807` = **`106,912` total exceptions**). With `-M virt,virtualization=on` (`ID_PFR1[15:12]=1`, dropped from `HYP` to Non-Secure `SVC` via `eret`), the recursive `mrs` trap **completely disappeared**: only **`6` exceptions total** (`1` Undef = `TRAP_DEBUGGER`, `5` Data Aborts = `SavePanicInfo(NULL)` `DFAR=0x14, DFSR=0x5` hitting `NESTEDDEBUGGERENTRYMAX=5` -> `panic_spin_forever()`).
- **[VERIFIED] Timestamped `M3b3-pass` Backup (`j2-xnu` entire tree including all `BOOT*_readback.img`):**
  - Path: `backups/j2-xnu-M3b3-pass-20261210-194632.tar.gz` (git-excluded backup archive), size: **`279,724,715` B (`~267 MiB`)**.

## `M3b.4` Built & QEMU-Verified (Visible Text Console + `SavePanicInfo` Guard + Binary Exception Cells, NOT Staged) (`2026-12-11`)
- **[FROM SOURCE] `SavePanicInfo()` Guard (`osfmk/arm/model_dep.c:598-605`):** Added `if (panic_info == NULL) { return; }` before `assert(panic_info->eph_panic_log_offset != 0)` (`[0018]`), eliminating the `Sky Blue` `DFAR=0x14` Data Abort cleanly while keeping all progress/exception bars (`y=100..474`).
- **[FROM SOURCE] Video Console Root Cause & Fix (`[0018]`, `[0017]`):**
  - Why XNU text was off previously: (1) `PE_create_console()` ([pe_init.c:386-387](../src/xnu-4570.71.2/pexpert/arm/pe_init.c#L386-L387)) unconditionally passed `kPEGraphicsMode` (`video_console.c:2926-2928` -> `gc_graphics_boot = TRUE`), ignoring `-v`; (2) `initialize_screen()` -> `gc_pause(FALSE, TRUE)` ([video_console.c:2733](../src/xnu-4570.71.2/osfmk/console/video_console.c#L2733)) -> `gc_enable(FALSE)` (`385-386`) set `gc_enabled = FALSE` and `disableConsoleOutput = TRUE`; (3) `PE_init_printf(FALSE)` ([arm_init.c:395](../src/xnu-4570.71.2/osfmk/arm/arm_init.c#L395), `pe_gen.c:111-112`) skipped `vcattach()` (`kPEAcquireScreen`), while `kPETextScreen` (`km.c:118`, `bsd_init()`) is never reached before `IOPanicPlatform`; (4) `PE_init_kprintf()` (`pe_kprintf.c:38-39`) bound `PE_kputc = serial_putc`, bypassing `vcputc`, and `video_scroll_up`/`down` ([video_scroll.c:35,42](../src/xnu-4570.71.2/osfmk/console/video_scroll.c#L35-L42)) had a `<< 2` 4x copy bug that would fault past the 400-row framebuffer on scroll.
  - Fix: `PE_create_console()` checks `-v` -> `kPETextMode` + `kPEAcquireScreen`; `m3b_kputc` mirrors `kprintf()` to `serial_putc` + `vcputc` when `not_in_kdp && !console_is_serial()`; `video_scroll.c` copies `(char*)end - (char*)start` bytes; `arm_init.c` prints `"M3b.4 console up\n"` right after `PE_init_printf(FALSE)`.
- **[FROM SOURCE] Split Framebuffer (`m2_main.c` `M3B4_SPLIT_VIDEO=1`, `arm_init.c:340`, `locore.s:326-530`):**
  - Loader sets `boot_args.Video` to `v_baseAddr = 0x57E05000 + 560 * 2160 = 0x57F2C500`, `v_height = 400`, `v_width = 540`, `v_rowBytes = 2160` (`y=560..959`, `67x25` chars), clearing the loader's bottom block cleanly at `PE_create_console()` without touching `y=0..559`.
  - XNU `m3b_fb_va` independently maps fixed `ml_io_map(0x57E05000u, round_page(960u * 2160u))` (`0x1FB000` B; pre-`arm_vm_init()` uses `boot_tte[0x57E]`).
  - Stackless, recursion-safe (`m3b_exc_in_draw`, `m3b_exc_save[16]`) binary cells in `y=485..539` (`3` x `32` cells, `16` px pitch = `512` px at `x=14..525`, `14x14` cell, alternating nibble slate `0xFF343E4A`/`0xFF1A2028`): Row 0 = `LR`, Row 1 = `DFAR`/`IFAR`/`0`, Row 2 = `DFSR`/`IFSR`/`SPSR_und`, plus type marker in `y=535..539` (`x=14..523`: Left 1/3 Coral-Red `0xFFFF2244` = `UNDEF`, Middle 1/3 Chartreuse `0xFFCCFF00` = `PREFABT`, Right 1/3 Bright Cyan `0xFF00EEFF` = `DATAABT`).
- **[VERIFIED] Relocated QEMU Suite (`boot-m3b4.img` NOT Staged):**
  - **Artifacts:** `m3b4.macho` (`8,717,648` B, entry `0x8018e084`, `start.o ldrd/strd = 0`), `m3b-m3b4-loader.bin` (`38,872` B `< 0xA000`, ZERO `.data`, ZERO `R_ARM_ABS32` outside `.got`, SHA-256 `4f207572a6a3ad0996448eafb205ee07ff371bd820e2f23d1629eaa107a29db7`), **`boot-m3b4.img`** (`8,849,408` B, SHA-256 **`0c8fbc9b08a932b73e84b539611e5f857014be5291485550b551dda26ebb1c28`**, expected full over `BOOT_m3b3_readback.img` = **`42215c0da0103c6d5bf2635c8cb81c316dd15c9346ba1c044e868188004ef218`**).
  - **Normal QEMU (`virt,virtualization=on` NS SVC):** `WDT=0x8000`, `WTCLRINT=1`, `BC` (`stage=5`, `count=1`), all 7 progress bars + `Orchid` (`8100/8100`) + `Crimson` (`2700/2700`) = `100%`, **`Chartreuse = 0/2700`, `Sky Blue = 0/2700`** (`Undef=1, DataAbort=0`); binary cells (`red_1_px=3528`, `slate_0_px=15288`, marker=`['0xffff2244','0xff202020','0xff202020']`) decode `LR=0x80046fa8, DFAR=0x00000000, SPSR=0x600000d3`; console `y=560..959` has `fg_px=22068` (`M3b.4 console up` verified on row `[00]` via early RSP at `_kernel_bootstrap` `0x800710c8`, then `zalloc`..`panic(cpu 0 caller 0x805f9bc0): "Unable to find driver for this platform: \"N41AP\".\n"`..`Please go to https://panic.apple.com to report this panic`).
  - **Negative Corrupt-`__TEXT` Test:** `stage=2`, `bar1=0/3240`, `fail_bg=138`.
  - **Forced Data Abort Test (QEMU-only store to `0x12345000` in `IOPanicPlatform::start`):** `Sky Blue=2700/2700`, `cyan_1_px=5096`, decoded `LR=0x805f9bcc, DFAR=0x12345000, DFSR=0x00000805`, marker=`['0xff202020','0xff202020','0xff00eeff']`. Ready at GATE for Stage-2 flash approval.

## Standalone Repository Move & Private GitHub Initialization (`j2-ios-port`, `2026-12-11`)
- **[VERIFIED] Motivation & Separation:** Separated the XNU-on-`SM-J200G` bring-up workspace out of the old LineageOS repository (`j2-xnu/` had `0` commits in parent `git log`) into a standalone Git repository `j2-ios-port` (`main` branch), without deleting or modifying any file in the legacy workspace and without touching the device (kept idle in TWRP).
- **[VERIFIED] Repository Structure:**
  - Commit 1: Pristine `apple-oss-distributions/xnu` tag `xnu-4570.71.2` (`925687e1592f2ca08052622e35d1f61df4ad3c85`) imported at `src/xnu-4570.71.2/` (`3,893` files).
  - Commit 2: Only our `27` modified + `3` new XNU files (`EXYNOS3475` board config, cross-build fixes including `0009`/`0010`, `M3b.1`–`M3b.4` diagnostics under `M3B_CANARY`).
  - Subsequent logical commits: bare-metal PIC bootloader + Apple DT builder (`src/milestone0/`, `src/m1/`, `src/m2/`, `src/tools/`), location-independent build & QEMU harnesses (`tools/`), exported unified patches (`patches/0001`..`0018`), sanitized bring-up notes/logs/device-info (`notes/`, `logs/`, `device-info/`), and repository documentation (`README.md`, `LICENSE-NOTICE.md`, `CONTRIBUTING-lite.md`, `docs/HASHES.md`).
  - Annotated milestone tags (`M1`, `M2`, `M3a-pass`, `M3b1-pass`, `M3b2-pass`, `M3b3-pass`) record verified hardware image SHA-256 digests and on-screen proof (historical tags `M1`..`M3b2-pass` explicitly note where the committed tree includes later `M3b.3`/`M3b.4` code and reference the exported patch/diff milestones).
- **[VERIFIED] Exclusions & Sanitization:** `.gitignore` keeps all `.img` / `BOOT_*` / `stock-boot*` / `*.tar.md5` backups, `sboot.bin` / `logs/sboot_*` dumps, Apple firmware/userland, compiled build outputs (`src/*/build/`, `*.o`, `*.elf`, `*.macho`, `*.bin`), media captures, Samsung `kernel_src`, toolchain binaries, third-party tool clones (`apple-libdispatch`, `cctools-port`, `ld64`), and personal workspace audit logs out of version control; private serials and local user paths were redacted across `notes/`, `logs/`, `device-info/`, and `tools/`.
- **[VERIFIED] Workflow Rule Added (`CONTRIBUTING-lite.md`):** Every GATE or hardware result commit uses `"M3bX: <what> | image sha256 <first 12> | result <on-screen proof>"` alongside annotated milestone tags and three-way flash verification (`docs/HASHES.md`).

---

## 2026-12-11 — `M3b.4` Stage 1 Audit, Reproducible Build, Fresh-Clone Verification & `M3c.1`/`M3c.2` Plan (STOP at GATE)

- **Milestone / Tag:** `M3b4-built` (unflashed) tagged on `a26996b`; `M3b.4` rebuilt deterministically through `8acfa01` / `255c5f0`.
- **Stage 2 Status:** **STOPPED AT GATE — NOT FLASHED.** Stage 1 item 2 required modifying `start.s` (`boot_tte[0x57F]`) and rebuilding, followed by `0e` deterministic build. Per policy, Stage 2 will only flash the rebuilt image after explicit user `"go"`.

### Housekeeping (`0a`–`0e`)
- **[VERIFIED] `0a` Consolidated History Tag:** Annotated tag `M3b4-built` pushed to `a26996b` (original `0c8fbc9b08a9...` unflashed build), explicitly noting that `M1`, `M2`, `M3a-pass`, `M3b1-pass`, `M3b2-pass`, and `M3b3-pass` all point to consolidated commit `a26996b`.
- **[VERIFIED] `0c` Artifacts & Hashes:** `BOOT_m3b3_readback.img` (`13,631,488` B) prefix `8,849,408` B = `14364f7b66481552019c74371617bb3c97c2391cfcef3507b16709af48c06556`, full-file SHA-256 = `0b24ec569396d746c9097deb449f05f841a9e0ac3fbdf08c7b17adea29faa528`. Updated rebuilt `build/boot-m3b4.img` copied into `build/` (`9166bf6f6970...`).
- **[VERIFIED] `0d` Privacy Spot-Check (Tracked Tree + Full Git History):** `0` hits for Windows/WSL usernames, ADB serial, IMEI, personal colon-MACs, or personal emails. `ro.serialno` / `ro.boot.serialno` / `androidboot.serialno` / `ril.serialnumber` hold only redacted placeholders (`device-info/getprop.txt`, `device-info/dt_summary.txt`, `7` non-XNU files with `19` placeholders, commit `4247b7e`). `bdaddr` appears only as path `/efs/bluetooth/bt_addr` in `device-info/getprop.txt` (`pf.c` x16 and `pfvar.h` x1 are upstream BSD packet filter code in `b0cc75d`). Email search returned only `5` `@CS.CMU.EDU` Mach copyright headers in modified XNU files.
- **[VERIFIED] `0e` Deterministic Build (`8acfa01`, `patches/0019-reproducible-build.patch`):** Pinned `KERNEL_BUILD_DATE="Thu Jan  1 00:00:00 UTC 1970"`, `KERNEL_BUILDER="j2-ios-port"`, `ZERO_AR_DATE=1`, added `-Wl,-no_uuid` to `LDFLAGS_KERNEL_ARM`, and added `-ffile-prefix-map` for XNU/obj/loader sources. Two full builds under `$HOME` produced **bit-for-bit identical** hashes:
  - `m3b4.macho`: `19a1078f68cecb63f9e25fce575aa407cb143b04c40b473500124c5c21d1cc52` (`8,717,648` B, `0` `/home/` strings)
  - `m3b-m3b4-loader.bin`: `18c44e50cf0b1a6b255c4114de3cde7e6682c544925a5a0c95f1f6435b0b9462` (`38,872` B, `40` B headroom)
  - `boot-m3b4.img`: `9166bf6f6970e6bf8c2da091028a631ba6328f117e61d456bacac87c934b5b85` (`8,849,408` B)
  - `expected_full` (over `BOOT_m3b3_readback.img`): `6f480ebe1b4e05d4adc65d40f9f0c385d4fb6c13e984758ec7f9baae474c1f26` (`13,631,488` B)
- **[VERIFIED] `0b` Fresh-Clone Bootstrap (`255c5f0`, `tools/bootstrap_toolchain.sh`):** Cloned into `/tmp/fresh-j2-test` with isolated `HOME=/tmp/fresh-home` and `BOOT_TEMPLATE=/tmp/fresh-boot-template.img`. `bootstrap_toolchain.sh` fetched all pinned upstream repos (`tpoechtrager/apple-libdispatch`, `tpoechtrager/cctools-port`, `apple-oss-distributions/bootstrap_cmds`, `apple-oss-distributions/libdispatch`, `llvmorg-18.1.3` compiler-rt), built host tools and `libfirehose_kernel.a` (`c2e9490b...`) + `libcc_kext.a` (`f26b00ad...`), and `./tools/build_m3b4.sh` passed all `4` QEMU tests and packaged `boot-m3b4.img`. Repeated links under `/tmp/fresh-home` matched (`4c805284...`), differing from `$HOME` (`19a1078f...`) by `142` bytes across 6 `S_NON_LAZY_SYMBOL_POINTERS` GOT entries (`__TEXT,__text` and `nm -n` identical) because `$TOOLS/fake-sdk` in DWARF changes `.o` heap addresses in `ld64`'s `gotMap` comparator (`atom < other.atom` in `got.cpp:253-254`). `.gitignore`-excluded inputs documented in [README.md](../README.md).

### Stage 1 Verification & Forced Rebuild (`4dc3ffb`, `ab1b4d7`)
- **[VERIFIED] Item 1 — Headroom Audit (`4dc3ffb`):** Recomputed from image headers (`page_sz = 2048`, `kernel_size = 38,872` B = `0x97d8`, `ceil(38872/2048) = 19` pages = `38,912` B = `0x9800`, ramdisk offset `2048 + 38912 = 40,960` = `0xA000`): **`40` B headroom** is right (`1,088` B was wrong; `BOOT_m3b3_readback.img` has `38,864` B -> `48` B). `tools/build_m3b4.sh` now fails loudly if `sz > 38912` or `new_r_off != 0xA000`.
- **[VERIFIED] Item 2 — Early Exception Before `m3b_fb_va` (`ab1b4d7`):** Pre-fix QEMU forced DAbt at `0x12345000` right after `cpu_init()` in `arm_init()` (before `arm_vm_init()` / `ml_io_map`) drew Sky Blue (`y=470..474` inside `0x57E`, `2700/2700`) then faulted at `0x57F04C30` (`y=485..539` inside unmapped `0x57F`; `DFSR=0x805`), leaving recursion guard `m3b_exc_in_draw == 1` stuck and `y=485..539` blank (`clear_bg=0/29700, cyan_1=0, slate_0=0, right_marker=0xff000000`). Added `boot_tte[0x57F]` (`start.s`, `patches/0017`); all `4` QEMU tests (`virt=on` normal + corrupt-seg + forced `IOPlatformExpert` DAbt + forced early `arm_init` DAbt `SkyBlue=2700/2700 cyan_1_px=2940 slate_0_px=15876`) pass with `0` `0x57F04C30` faults.
- **[FROM SOURCE] Item 3 — Second-Order Panic/DT Checks:**
  - `pram` / `PE_save_buffer_to_vram()` / `paniclog_flush()`: `pram` is absent from `m2_apple_dt.c`, so `gPanicBase=0`, `panic_info=NULL`, `debug_buf_{base,ptr}=NULL`; `PE_save_buffer_to_vram()`, `PE_init_panicheader()`, `PE_update_panicheader_nestedpanic()`, `PE_sync_panic_buffers()`, and `debug_putc()` guard `NULL`/`0`. `paniclog_flush()` returns early when `debug_buf_ptr == gPanicBase == 0` (`model_dep.c:661`).
  - `hwsd_info` & `panic_spin_shmcon()`: `/chosen/consistent-debug-root` is absent, so `PE_consistent_debug_enabled()` is `FALSE`, `hwsd_info == NULL`, `gIOPolledCoreFileVars == NULL`. Under `debug=0x14e`, `kdp_init()` sets Serial KDP (`KDP_CUR_DB`), trapping in `kdp_connection_wait()` (`debug.c:912`) before `panic_spin_shmcon()` (`debug.c:928`); without Serial KDP (`NO_CUR_DB`), `panic_spin_shmcon()` would hit `assert(hwsd_info != NULL)` (`kdp_core.c:1395`), recurse up to `NESTEDDEBUGGERENTRYMAX=5`, and spin. QEMU exercises `pram` absent, `gPanicBase==0`, `SavePanicInfo(NULL)`, and Serial KDP wait, NOT `panic_spin_shmcon()` or non-zero `paniclog_flush()`.
- **[VERIFIED] Item 4 — Diff & Patches:** `git diff --stat M3b3-pass` is empty because `M3b3-pass` and `M3b4-built` share `a26996b`. `patches/0017` and `0018` matched `b0cc75d..f006ea8`; `0017` was updated for `boot_tte[0x57F]` (`ab1b4d7`) and `0019` added for reproducible build (`8acfa01`).

### PC-Only Plan Check: `M3c.2` (MCT) & `M3c.1` (`Exynos3475PE`)
- **[FROM SOURCE] `M3c.2` MCT Verification (`uniloader` `j1xlte`, `xnu-j1xlte` `xnu/j1xlte-source`, `kernel_src` `exynos_mct.c` + `exynos3475.dtsi`):**
  - Base/offsets (`0x100B0000`, size `0x800`): `G_CNT_L=0x100`, `G_CNT_U=0x104`, `G_CNT_WSTAT=0x110`, `G_COMP0_L=0x200`, `G_COMP0_U=0x204`, `G_COMP0_ADD_INCR=0x208`, `G_TCON=0x240` (`START=1<<8`, `COMP0_AUTO_INC=1<<1`, `COMP0_ENABLE=1<<0`), `G_INT_CSTAT=0x244`, `G_INT_ENB=0x248`, `G_WSTAT=0x24C` (`COMP0_L=1<<0`, `COMP0_U=1<<1`, `COMP0_ADD_INCR=1<<2`, `TCON=1<<16`; write reg -> poll `WSTAT` bit -> write bit to `WSTAT` to clear). `xnu-j1xlte` also sets `G_CTL=0x010 = 1`; 64-bit `G_CNT` reads must use a `hi/lo/hi2` loop.
  - Clock & IRQs: `26 MHz` (`fin_pll` / `oscclk = 26000000`; `m2_apple_dt.c` still advertises `24000000` and must update to `26000000` in `M3c.2`). Both `exynos3475.dtsi` and `device-info/interrupts.txt` confirm **`G_COMP0` = SPI `102` / GIC INTID `134`** and `L0` = SPI `106` / INTID `138`. Plan update: prefer `G_COMP0` (SPI `102`) with a `>= 68`-tick floor over `L0` (`M3_PLAN.md` draft). S-Boot `G_CNT` pre-running state on `SM-J200G` is **`[UNKNOWN]`** (loader can read `G_CNT_L` twice on screen).
- **[FROM SOURCE] `M3c.1` Minimal Platform Class (`Exynos3475PE`):**
  - Add `#if defined(ARM_BOARD_CONFIG_EXYNOS3475)` `Exynos3475PE : public IODTPlatformExpert` and register in `gIOKernelConfigTables` (`iokit/KernelConfigTables.cpp:35-42`: `IOClass = Exynos3475PE`, `IOProviderClass = IOPlatformExpertDevice`, `IONameMatch = 'ARM,Exynos3475'`, `IOProbeScore = 10000:32`, matching `m2_apple_dt.c`'s root `compatible`).
  - Minimal methods (`start()`, `deleteList()=""`, `excludeList()="'chosen', 'memory-map'"`, `registerNVRAMController()`), without registering real IRQ/MCT-dependent kexts yet.
  - **QEMU Proof ("no N41AP panic"):** Boot `virt,virtualization=on` in `build_m3b4.sh`'s `540x960` OCR harness; assert `Exynos3475PE` log line in `y=560..959`, assert `"Unable to find driver for this platform"` and `"N41AP"` panic text are **ABSENT**, and verify progression past `PE_init_iokit()` (`startup.c:551`).

### Stage 2 Flash (`M3b4-flashed`) & Pre-Flash `LC_UUID` Audit
- **[FROM SOURCE] `LC_UUID` Absence (`-Wl,-no_uuid`):** `getuuidfromheader()` (`libkern/kernel_mach_header.c:98-111`) returns `NULL` when `LC_UUID` is absent. `panic_init()` (`osfmk/kern/debug.c:251-255`) guards `uuid != NULL`, leaving `kernel_uuid = NULL` and `kernel_uuid_string[0] = '\0'`. `panic_display_kernel_uuid()` (`osfmk/kern/debug.c:1223-1231`) omits `"Kernel UUID:"` when `tmp_kernel_uuid[0] == '\0'`. `OSKext::initialize()` does not read `_mh_execute_header` `LC_UUID` (`OSKext::copyKextUUIDForAddress()` at `libkern/c++/OSKext.cpp:3379` is userland-query only); `kern_stackshot.c:1005` also guards `kernel_uuid`. Covered by all `4` QEMU tests (`panic_init`, `OSKext::initialize`, `panic_display_kernel_uuid`).
- **[VERIFIED] TWRP Preflight (`/dev/block/mmcblk0p10`):** `13,631,488` B; prefix (`4321 * 2048 = 8,849,408` B) `14364f7b66481552019c74371617bb3c97c2391cfcef3507b16709af48c06556`; full partition `0b24ec569396d746c9097deb449f05f841a9e0ac3fbdf08c7b17adea29faa528` (`M3b.3` intact).
- **[VERIFIED] Pushed & Flashed:** `build/boot-m3b4.img` pushed to `/tmp/boot-m3b4.img` (`9166bf6f6970e6bf8c2da091028a631ba6328f117e61d456bacac87c934b5b85`), written via `dd if=/tmp/boot-m3b4.img of=/dev/block/mmcblk0p10 bs=4096 conv=fsync && sync` (`2160+1 records`, `8,849,408` B). Phone **not rebooted**.
- **[VERIFIED] Three-Way Readback Verification:**
  - Prefix (`8,849,408` B): `9166bf6f6970e6bf8c2da091028a631ba6328f117e61d456bacac87c934b5b85` (MATCH)
  - Full (`13,631,488` B): `6f480ebe1b4e05d4adc65d40f9f0c385d4fb6c13e984758ec7f9baae474c1f26` (MATCH)
  - Tail (`4,782,080` B): `4f74c2aa4a51486777f3ef1ea1dfc211b9b1c248084dac24c3d099d49378583a` (UNCHANGED vs `BOOT_m3b3_readback.img`)
- **[VERIFIED] Tagged & Pushed:** Tag `M3b4-flashed` pushed; awaiting user hardware boot recording + 3 stills.

### `M3b.4` Hardware Test Result (`M3b4-pass`, 70.43 s Video Decode)
- **[CONFIRMED] Hardware Sequence (`media_1796962456723_3d75db18.mp4`, `540x960` @ `30.000 fps`):**
  - `12.00s..18.57s`: Loader printed `M3a LOADER W=540 H=960 S=2160`, verified `SEG 0..4`, then `M3b JUMP -> PA=3018E084`, `WDT DISABLED->00008000`, `PFR1=00011011 ISAR0=02101110`, `FQ=0 T=00000000->00000000`, `JUMPING NOW`.
  - `18.60s..70.43s`: Lit `Violet`, `Coral`, `Royal Blue`, `Gold Yellow`, `Hot Pink`, `Turquoise`, `Bright Mint`, `Orchid`, and `Crimson` (`y=460..464`, `fleh_undef` from `Debugger()`). **No Chartreuse** (Prefetch Abort) and **No Sky Blue** (Data Abort; `SavePanicInfo(NULL)` guard in `osfmk/arm/model_dep.c:602` worked).
  - **Scrolled-off lines (`18.67s..18.73s`):** `M3b.4 console up`, `pe_arm_init_interrupts: args: 0x8070a000`, `pe_arm_map_interrupt_controller: soc_phys: 0x10000000`, `found interrupt-controller`, `gPicBase: 0xc02d1000`, `found timer`, `gTimerBase: 0xc02d2000`, `pe_arm_init_debug: failed to find cpu-debug-interface`, `Darwin Kernel Version 17.7.0: Thu Jan  1 00:00:00 UTC 1970; j2-ios-port:~/DEVELOPMENT_ARM_EXYNOS3475`, `vm_page_bootstrap: 127193 free pages and 3879 wired pages`, `zone leak detection disabled`, `oslog_init completed`, `Telemetry: Sampling all tasks once per 1 second`, `Scheduler: Default of multiq`, `Setting scheduler priority decay band limit 18` (Part B QEMU dump proved the final digits were `18`, earlier misread mid-burst on video as `10`; these 4 `kprintf()` lines were absent from the settled screen).
  - **Settled console (`18.83s..69.00s`):** `zalloc: allocating memory for zone names buffer` through `panic(cpu 0 caller 0x805f9ac0): "Unable to find driver for this platform: \"N41AP\",\n"`, `Using serial KDP,`, `Waiting for remote debugger connection.`, `Please go to https://panic.apple.com to report this panic`.
  - **Cells & Symbols (`m3b4.macho`):** Row 0 (`LR`) = `0x80046fa8` (`_DebuggerTrapWithState + 0x60`, right after `0x80046fa4: e7ffdefe trap`), Row 1 = `0x00000000`, Row 2 (`SPSR`) = `0x600000d3` (`SVC`, IRQ+FIQ masked), marker `L` = Coral-Red (`exc_type = 0`). Panic caller `0x805f9ac0` = `IOPanicPlatform::start(IOService*) + 0x40`.

### `M3c.1` Console Preservation (`vcattach`) & Minimal `J2PE` Platform Expert (PC-Only GATE)
- **[CONFIRMED] Part A (`M3b4-pass`):** Recorded M3b.4 hardware decode in `HASHES.md`/`JOURNAL.md` (`57c4c96`) and pushed tag `M3b4-pass`.
- **[CONFIRMED] Part B (Early `kprintf` Missing Lines Root Cause & Fix, commit `8765830`):**
  - QEMU `-M virt` serial output is `0` B because the DT binds Samsung `S3CUART` (`uart-1,samsung` at `0x13820000` in `pexpert/arm/pe_serial.c`), which QEMU `-M virt` does not emulate. Comparing QEMU's `msgbufp->msg_bufc` dump (`1027` B) against the settled `vc` framebuffer dump proved why `oslog_init completed`, `Telemetry: Sampling all tasks once per 1 second`, `Scheduler: Default of multiq`, and `Setting scheduler priority decay band limit 18` disappeared: before `vcattach()`, `m3b_kputc()` sends `kprintf()` straight to `vcputc()` without writing `msgbufp`, whereas `PE_init_printf(TRUE)` -> `vcattach()` (`osfmk/console/video_console.c`) calls `initialize_screen()` -> `gc_enable(TRUE)`, clearing rows `560..959` and replaying only `msgbufp->msg_bufc`.
  - Fixed in `patches/0020-vcattach-preserve-early-kprintf.patch` (`M3B_CANARY >= 4`): an `8192`-byte circular ring (`m3b_early_buf`) records pre-`vm_initialized` `vcputc()` bytes and replays them in `vcattach()`. Verified in QEMU: all `1591` early bytes replayed cleanly (`Scheduler`/`decay limit 18` preserved and naturally scrolled as `ATM`/`BANK`/`IPC_PTHREAD_PRIORITY`/`Initializing serial KDP` follow).
- **[CONFIRMED] Part C (`J2PE` Clean-Room Match & Post-Platform Delay Audit):**
  - **Matching & DT:** `IOStartIOKit.cpp` feeds `gIOKernelConfigTables` (`iokit/KernelConfigTables.cpp`) into `IOCatalogue` and calls `IOService::catalogInitialize()` -> `IOPlatformExpertDevice` root matching. Our DT (`src/m2/m2_apple_dt.c`) publishes `compatible = "N41AP\0ARM,Exynos3475"` on the root node. Adding `J2PE` (`IOProviderClass = IOPlatformExpertDevice`, `IONameMatch = 'ARM,Exynos3475'`, `IOProbeScore = 10000`) above `IOPanicPlatform` (`IOProbeScore = 0`) causes IOKit to probe and start `J2PE` without touching the DT.
  - **Clean-room implementation (`patches/0021-m3c1-j2pe-platform-expert.patch`):** Original `J2PE : public IODTPlatformExpert` in `iokit/Kernel/IOPlatformExpert.cpp` (zero code copied from `kOtusin/xnu-j1xlte`). Logs `J2PE: probe matched (score=10000)`, `J2PE: start begin`, `J2PE: start end` via `printf()` (safe during early single-threaded boot where `IOLog` asserts).
  - **Post-platform delay / timebase audit & phone prediction:** `PE_init_iokit()` finishes cleanly without spinning on `mach_absolute_time()`. In `kernel_bootstrap_thread` (`osfmk/kern/startup.c:560..636`), `early_boot_complete = 1`, `spllo()`, `IOPMrootDomain` runs `uuid_generate` -> `read_random()` (reads `mach_absolute_time()` once without spinning even at `T=0`), `vm_shared_region_init()` finishes, and `vm_commpage_init()` -> `commpage_populate()` -> `commpage_cpus()` calls **`ml_get_max_cpus()`** (`osfmk/arm/machine_routines.c:174-186`), which unconditionally blocks waiting on `&max_cpus_initialized` because no `IOCPUInterruptController`/CPU driver yet calls `ml_init_max_cpus()`. CPU0 enters `_idle_thread` -> `_machine_idle` (`WFI`).
  - **Predicted last line on phone (`FQ=0, T=0`):** `J2PE: start end` (followed by a clean `WFI` hang waiting on `max_cpus_initialized`; `0` Data/Prefetch/Undef aborts).
- **[CONFIRMED] Part D (QEMU Positive/Negative Tests & Image Gate, `tools/build_m3c1.sh`):**
  - `m3c1.macho`: `8,718,496` B (`024f0841a7878fa624a79fdc5afb6249a1eccd5972af1a0851001153438e9cf8`).
  - `m3c1-loader.bin`: `38,872` B (`40` B headroom before `0xA000`; `f3bda760639f34f1fab823c7bf937248cd4aec40c4bf71fcfeffefafc77258df`).
  - **QEMU Positive (`virt=on`):** `Violet..Bright Mint` lit, `Orchid=0, Crimson=0, Chartreuse=0, Sky Blue=0`, `Undef=0, PrefAbt=0, DataAbt=0`; printed `J2PE: probe matched (score=10000)`, `J2PE: start begin`, `J2PE: start end`; **PASS** (no `N41AP` panic).
  - **QEMU Negative (`'ARM,Exynos3475'` -> `'ARM,NoSuchPlatform'`):** `J2PE:` absent, `Orchid` + `Crimson` lit, `Undef=1`, `Unable to find driver for this platform: "N41AP"` returned; **PASS**.
  - **`boot-m3c1.img` (Stage 2 flashed, awaiting HW test):**
    - Preflight (`/dev/block/mmcblk0p10`): `13,631,488` B, full SHA-256 `6f480ebe1b4e05d4adc65d40f9f0c385d4fb6c13e984758ec7f9baae474c1f26` (`M3b.4` intact); readback saved to `backups/BOOT_m3b4_readback.img`.
    - Flashed `build/boot-m3c1.img` (`8,851,456` B, `dd bs=4096 conv=fsync && sync`), phone **not rebooted**. Three-way readback (`backups/BOOT_m3c1_readback.img`):
      - Prefix (`8,851,456` B): `32a75ee4d8f1592d8f1b2642a1f2082ae29336af21de5dd0b8946007e79b8f75` (MATCH)
      - Full (`13,631,488` B): `3ef974a922afbdd7ec1b1e39871758b46a687ca0e5a68b0a78ddfa4ccd6b8870` (MATCH)
      - Tail (`4,780,032` B, `8,851,456..end`): `cfc3e2ec64d7fa5b43437619bf946d896debd6aaf86ed541711515ba9d2c83d0` (UNCHANGED vs `BOOT_m3b4_readback.img`).
    - Tagged `M3c1-flashed` and pushed.

### `M3c.1` Hardware Boot Decode (`M3c1-decode`, `2026-12-12`) & Settled Route Decision
- **[CONFIRMED] Video Decode (`LMC_20261211_231630033.mp4`, `1080x1920`, `30.000 fps`, `32.10 s`, full report in `docs/M3c1_DECODE.md`):**
  - `14.37s..17.50s`: `M3b JUMP -> PA=3018E084`, `WDT DISABLED->00008000`, `FQ=0 T=00000000->00000000`, `JUMPING NOW`.
  - `17.53s..32.07s`: All 7 milestone bars lit (`Violet`, `Coral`, `Royal Blue`, `Gold Yellow`, `Hot Pink`, `Turquoise`, `Bright Mint`); **0 exception bars**, **0 lit binary cells**.
  - Early `kprintf` lines (`0020`) preserved cleanly (`Scheduler: Default of multiq`, `Setting scheduler priority decay band limit 18`, `ATM`/`BANK`/`IPC_PTHREAD_PRIORITY`/`Initializing serial KDP`); `M3b.4 console up..Telemetry` scrolled naturally off the 25-row viewport (`17.57s..17.63s`).
  - `J2PE: probe matched (score=10000)` and `J2PE: start begin` printed cleanly; **`J2PE: start end` did NOT appear**; steady cursor remained on line below `J2PE: start begin` through `32.07s`. **No `N41AP` panic.**
  - **Classification:** Silent hang inside `J2PE::start` -> `super::start(provider)` (`IOPlatformExpert::start`), not an `N41AP` regression or crash. Tagged **`M3c1-decode`** (not pass).
- **[CONFIRMED] Settled Route Decision (`docs/ROUTE-DECISION.md`):**
  - `A2` (`xnu-3789.70.16`) is DEAD (no `osfmk/arm`, no `pexpert/arm`, `SUPPORTED_ARCH_CONFIGS := X86_64 X86_64H`).
  - `B` (`Darwin 13` / `xnu-j1xlte` / `uniloader`) is BLOCKED (`xnu-j1xlte` doesn't compile standalone; new files carry no reuse licence; `uniloader` is `GPL-2.0`; `Garysss123/xnu-hd2` is APSL 2.0 on Apple XNU + **INSPECTION ONLY** on new port files; `HTC-Leo-Revival-Project/xnu` returns HTTP `404` / `UNKNOWN`; `GT-I8190` `L0nginusXXXL` has released no source).
  - **Standing decision: `A1` — stay on `xnu-4570.71.2` (Darwin 17)**; `M3d` iOS 10.3.3 userland compatibility layer does not block `M3c.2`.

### `M3c.1b` `J2PE-TRACE:` Hang Localization (`boot-m3c1b.img`)
- **[CONFIRMED] Diagnostic Patch & Build (`patches/0022-instrument-platform-start.patch`, `tools/build_m3c1b.sh`):**
  - Preserved `patches/0021-m3c1-j2pe-platform-expert.patch` intact and exported the incremental `J2PE-TRACE:` instrumentation to `patches/0022-instrument-platform-start.patch` across `IOPlatformExpert.cpp`, `IOPMrootDomain.cpp`, `IOLib.cpp`, `IOService.cpp`, `random.c`, and `rtclock.c`.
  - `xnu-build.sh build` exited `0` with `0` error lines in `src/m2/build/xnu_m3c1b.log`; `start.o` `ldrd/strd` count = `0`.
  - `m3c1b.macho`: `8,718,528` B (`8f125bd8fe5846368bdffac7f3319bbfa2eda24c329537afc1d5307489ac90c8`).
  - `m3c1b-loader.bin`: `38,872` B (`40` B headroom before `0xA000`; `e9b6fb4dc0e1514cfd4443c52a90059461c7d856efb0dcefead31d95b89381f2`).
  - `boot-m3c1b.img`: `8,851,456` B (`e433c2badb60cfc2c69905ca2a557a8c0bc00764b95ba40ad86ffb779160b8de`), within `[8,840,000, 8,930,000]` B.
  - **QEMU `virt=on` (`M3c.1b`):** `Undef=0, PrefAbt=0, DataAbt=0`, `Violet..Bright Mint` lit, all `J2PE-TRACE:` markers up to `<configure=1`, `<IODTPE::start=1`, and `J2PE: start end` emitted cleanly.
- **[CONFIRMED] Flash (`boot-m3c1b.img` -> `/dev/block/mmcblk0p10` via host TWRP ADB, NOT rebooted):**
  - Preflight (`<DEVICE_SERIAL> recovery`): `13,631,488` B, SHA-256 `3ef974a922afbdd7ec1b1e39871758b46a687ca0e5a68b0a78ddfa4ccd6b8870` (`M3c.1` intact).
  - Flashed via `dd if=/tmp/boot-m3c1b.img of=/dev/block/mmcblk0p10 bs=4096 conv=fsync && sync` (`2161` 4 KiB blocks = `8,851,456` B).
  - Three-way verification (`backups/BOOT_m3c1b_readback.img` vs `BOOT_m3c1_readback.img`):
    - Prefix (`8,851,456` B): `e433c2badb60cfc2c69905ca2a557a8c0bc00764b95ba40ad86ffb779160b8de` (MATCH)
    - Full (`13,631,488` B): `f655592ad90317193e8722f2b7158780eecce8827ed2d4211d0cada23f74068e` (MATCH expected)
    - Tail (`4,780,032` B, `8,851,456..end`): `cfc3e2ec64d7fa5b43437619bf946d896debd6aaf86ed541711515ba9d2c83d0` (UNCHANGED vs `BOOT_m3c1_readback.img`).
- **[CONFIRMED] M3c.2 Source-Prep Drafted (`docs/M3c2_PLAN.md`):** Documented exact timebase (`__ARM_TIME_TIMEBASE_ONLY__`, `ml_get_timebase`, `machine_delay_until`), `spllo()` + IRQ handler (`ml_install_interrupt_handler`, `fleh_irq_handler`), Exynos MCT `0x100B0000` / GIC-400 `0x10C01000`+`0x10C02000` plan, negative test, and three-way `M3c.1b` `J2PE-TRACE:` prediction (no `M3c.2` code built).
