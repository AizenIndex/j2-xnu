# j2-ios-port

This repository contains an experimental bare-metal bootloader and Apple XNU (`xnu-4570.71.2`, Darwin 17.7) kernel bring-up port for the Samsung Galaxy J2 LTE (`SM-J200G`, Exynos 3475, 32-bit ARM Cortex-A7). Today, the custom position-independent bootloader parses Samsung S-Boot state, constructs a minimal Apple-compatible device tree, loads `xnu-4570.71.2` into RAM, jumps into the kernel on real hardware, turns on the MMU and framebuffer text console, matches a minimal platform expert (`J2PE`), and stops inside `J2PE::start` without a hardware timer or interrupt driver.

## CURRENT STATUS

- **XNU 4570 (Darwin 17.7) boots on SM-J200G and prints its own console text.** **CONFIRMED** on real hardware (`M3b.4` hardware pass: `M3b.4 console up`, `vm_page_bootstrap`, `J2PE: probe matched (score=10000)` on `M3c.1`).
- **It stops inside `J2PE::start` after printing `"J2PE: start begin"`.** **CONFIRMED** on hardware (`M3c1-decode`): there is no panic, no Undefined/Data/Prefetch Abort exception bar, and no fault cells lit; it enters a silent hang waiting inside `IOPlatformExpert::start` (because Exynos MCT and GIC-400 are not yet enabled and ARM Generic Timer `CNTFREQ`/`CNTPCT` reads `0`).
- **The instrumented image `boot-m3c1b.img` is ALREADY FLASHED on the test phone (`BOOT` `/dev/block/mmcblk0p10`), verified 3-way (`e433c2badb60...`), and NOT YET BOOTED.** Booting it and reading the `J2PE-TRACE:` lines identifies the exact hanging call (`IOService::start`, `IOPMrootDomain::start`, `read_random`, `changePowerStateToPriv`, `waitQuiet`, `configure`, or a delay loop). This is the single easiest way to contribute: one boot, one video, one decode.
- **Route decision (`A1`):** we chose to stay on `xnu-4570.71.2` (Darwin 17, APSL-2.0) because `xnu-3789.70.16` lacks 32-bit ARM support entirely and Darwin 13 alternatives do not build standalone or lack reusable licences on new port files. See [docs/ROUTE-DECISION.md](docs/ROUTE-DECISION.md).
- **What is NOT done:** hardware timer (`MCT` driver), interrupt controller (`GIC-400` driver), SMP secondary CPU bring-up, eMMC/storage drivers, display controller driver (beyond S-Boot's pre-initialized framebuffer), touchscreen driver, root filesystem, and userland.

## WHAT WE NEED

1. Boot the already-flashed `boot-m3c1b.img` image on `SM-J200G` and decode the `J2PE-TRACE` lines.
2. Verify whether `xnu-j1xlte` is Darwin 13 or Darwin 14.
3. Build a QEMU `j2lte` machine model from `qemu-hd2` templates so MCT, GIC-400, and DECON scanout can be tested before flashing.
4. Write and test the `M3c.2` Exynos MCT (`0x100B0000`, `26 MHz`) + GIC-400 (`0x10C01000`/`0x10C02000`) timer and interrupt driver.

## WHAT WE ARE NOT

- This is **not** a usable iOS port.
- There is **no** userland (no iOS userland has been reached), **no** root filesystem, **no** SpringBoard, and **no** home screen.
- Any path beyond early kernel bring-up is likely months or years away and may never finish.

## HARDWARE

- **Device:** `SM-J200G` (`j2lte`) only — other Exynos or Galaxy models have different memory maps, bootloaders, and panels.
- **SoC & Memory:** Samsung Exynos 3475 (`ARMv7` Cortex-A7, Non-Secure `SVC`), `1 GiB` RAM, `540x960` framebuffer.
- **Boot Partition:** `BOOT` (`/dev/block/mmcblk0p10`), exact size **`13,631,488` bytes**. Flashing overwrites the active Android/TWRP boot image and is destructive.

## BUILD

- Build and QEMU tests target WSL2 / Linux using [tools/build_m3c1.sh](tools/build_m3c1.sh) (plus [tools/bootstrap_toolchain.sh](tools/bootstrap_toolchain.sh) to fetch pinned upstream Apple/LLVM host build tools, [src/tools/sync_xnu_wsl.sh](src/tools/sync_xnu_wsl.sh) to sync into `$HOME/xnu-build/src`, and [src/tools/xnu-build.sh](src/tools/xnu-build.sh)).
- Host-side bootloader unit tests live in `src/m1/test_m1_host.c`.
- Supply your own extracted `BOOT.img` via `BOOT_TEMPLATE=/path/to/BOOT.img` when packaging boot images; stock Samsung images and backups are excluded from git.

## LICENCE AND THIRD PARTY

Original loader code, tools, patches, and documentation in this repository are licensed under the MIT License ([LICENSE](LICENSE)), while `src/xnu-4570.71.2/` and Apple-derived kernel modifications remain under the Apple Public Source License 2.0 ([LICENSES/APSL-2.0.txt](LICENSES/APSL-2.0.txt)). Third-party repositories read for reference (not copied) and the list of modified Apple files are documented in [LICENSES/NOTICE.md](LICENSES/NOTICE.md). Modified Apple files and their modification dates are listed in LICENSES/NOTICE.md. Inline per-file APSL 2.0 notices are not yet present and are planned for a follow-up.

## WARNINGS

- Flashing `/dev/block/mmcblk0p10` destroys your existing boot partition.
- Always keep a verified readback of your stock `BOOT` partition (`13,631,488` bytes) and Odin (`Download Mode`) recovery files before writing anything.
- This is an early kernel research project, not end-user software.
