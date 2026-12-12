# SM-J200G (j2lte) Recovery & Flashing Plan

Last updated: 2026-12-06

## 1. Flashing Tools on This PC

### Option A: Odin3 v3.14.4 (Already Present from Earlier Project)
- **Path:** `D:\DEVICES\SM-J200G\SMj200G\CUSTOM ROMS\TOOLS\Odin3_v3.14.4\Odin3_v3.14.4.exe`
- **SHA-256:** `aa17ccf37d52c816bcea6e54dbdd6daf90fe2ac984641d01034ade77ff9dcb41`
- **USB Driver:** Samsung Mobile USB drivers are already installed on Windows (`SAMSUNG Mobile USB Composite Device` / `SAMSUNG Mobile USB Modem`, `VID_04E8&PID_6860`).
- **Status:** Download Mode detection **NOT YET TESTED** (pending user putting phone into Download Mode).

### Option B: Heimdall (Open-Source Alternative)
- **Upstream repo:** `https://github.com/Benjamin-Dobell/Heimdall` (tags up to `v1.4.2`; GitHub Releases currently has no prebuilt Windows binary assets).
- **WSL Ubuntu package:** `heimdall-flash` `2.0.2-2build2` is available via `apt` in WSL Ubuntu, though WSL 2 requires `usbipd-win` to pass USB devices from Windows into WSL.
- **Windows driver note:** Native Windows Heimdall uses `libusb` / WinUSB (installed via Zadig), which replaces the Samsung USB Modem driver used by Odin until reverted in Device Manager.

---

## 2. Verified Recovery Assets & Checksums

### A. Official Stock Firmware (`SM-J200G`, `INS`, Build `J200GDCU2ARL1`)
Already present on disk (matches the currently running Android 5.1.1 build `LMY47X.J200GDCU2ARL1` and bootloader `J200GDCU2ARL1`):
- `D:\DEVICES\SM-J200G\SMj200G\Stock Firmware\SAMFW.COM_SM-J200G_INS_J200GDCU2ARL1_fac.zip`
  - Size: `1,147,562,610` bytes
  - SHA-256: `006c0a132ebb3be36736e4272f1396116b4745eb7088eceed456bd65e015058d`
- Extracted Odin `.tar.md5` packages (`D:\DEVICES\SM-J200G\SMj200G\Stock Firmware\extracted\`):
  - `BL_J200GDCU2ARL1_CL15041099_QB21163031_REV00_user_low_ship.tar.md5` — `1,956,017` bytes — SHA-256: `8b2b80d7e2acf0a32c1dca1ff147e03fa2a3bb4167c73f5fbc4902180cf63b32`
  - `AP_J200GDCU2ARL1_CL15041099_QB21163031_REV00_user_low_ship.tar.md5` — `2,253,772,980` bytes — SHA-256: `9af9b4beb985dc90eac8514d98c2c2c96f41856e06057c78611a7eca8b4da9b2` (contains `boot.img`, `recovery.img`, `system.img`)
  - `CP_J200GDDU2ARK1_CL628540_QB11197538_SIGNED.tar.md5` — `33,310,802` bytes — SHA-256: `ff59bea43d6f09dcb98a281a3b4312922813ce9ef3c92a46027d3587a85eab44`
  - `CSC_ODD_J200GODD2ARL1_CL15041099_QB21163031_REV00_user_low_ship.tar.md5` — `112,312,504` bytes — SHA-256: `b6dc2d7c1c391f5cfa48c5eb32e52f0d2797041d7077bd4450fdf707af828c1d`
  - Extracted `boot.img` — `7,614,752` bytes — SHA-256: `b655dc95216d90e4153c5734f866650b636a8bb12915f29299bc00d0f004c44b`

### B. Earlier Workspace Backups (`device_full_backup_20261012/`)
- `efs_current.img` (`EFS`, `mmcblk0p3`) — `20,971,520` bytes — SHA-256: `40f2256a0bb72364e8a863862fac522e64da625ff83919fe5c2355fef0074643`
- `recovery_current.img` (`RECOVERY`, `mmcblk0p11`, verified **TWRP 3.6.2_9-0-j2lte**) — `15,728,640` bytes — SHA-256: `5bf02625376250b0489abecaf17404a4040576677165efab807706127404b66d`
- `boot_current.img` (LineageOS 19.1 boot image from Oct 2026) — `13,631,488` bytes — SHA-256: `469411c5bc4b1602d92fc274545896a10296e451ab8fe857656499348ba36fba`
- `boot_before_stock_test.img` (LineageOS 19.1) — `13,631,488` bytes — SHA-256: `22f1c07bb2a9555e178c453b0b135883b65c9b8fb31ba8e97a6197f8d7beed03`
- `system_before_stock_test.img.gz` (LineageOS 19.1, uncompressed SHA-256 `dd5fca515933b0e535682f3fae8a7e93171817b790ac8e6e25777cb9d7ca2ead`) — `1,202,493,593` bytes — SHA-256: `59dd75a2681c0fb8dbacb973c0a540899a463be56f004a53da75209935f045be`
- `userdata_before_stock_test.img.gz` (LineageOS 19.1, uncompressed SHA-256 `062859c1d104e090bd01c3be5357324704562d3138f1a9d126f06ee33254197a`) — `2,983,490,937` bytes — SHA-256: `2db7a253bea02765f4c0df550fa4ae6af26aa463ff812440fcd8847a6c37c3e0`

---

## 3. Entering Download Mode & Recovery Mode (Physical Keys)

### Download Mode (Odin / Heimdall)
1. Power the phone completely off (or pull battery and reinsert if stuck in a bootloop).
2. Press and hold **Volume Down + Home + Power** together until the teal Warning screen appears.
3. Release all buttons, then press **Volume Up** once to continue into Download Mode (`ODIN MODE`).
4. Connect USB cable to the PC.
5. **Hard rule:** NEVER flash `BL`, `CP`, or repartition/PIT unless explicitly approved; to recover a broken kernel test, only `BOOT` (wrapped as a `.tar` / `.tar.md5` in Odin's `AP` slot, or `heimdall flash --BOOT boot.img`) needs to be restored.

### Recovery Mode (Expected: TWRP 3.6.2_9-0)
1. Power the phone completely off.
2. Press and hold **Volume Up + Home + Power** together until the Samsung logo appears with blue/yellow recovery booting text, then release.
3. If TWRP loads, ADB is available in Recovery mode with `root` permissions (read-only `dd` dumps of `BOOT`, `RECOVERY`, `PARAM`, `SYSTEM`, etc. work without modifying any partition).

---

## 4. Recovery Procedures if a Test Kernel Fails to Boot

### Case 1: Custom kernel hangs, panics, or bootloops
1. Pull battery (or hold **Volume Down + Power** for ~10 seconds) to force power off.
2. **Fastest recovery via TWRP:** Boot into Recovery (**Volume Up + Home + Power**), restore the verified stock `boot.img` to `/dev/block/mmcblk0p10` (`BOOT`).
3. **Fallback recovery via Download Mode:** Boot into Download Mode (**Volume Down + Home + Power**, then **Volume Up**), and flash only a `boot.img.tar` containing the verified stock `boot.img` (using `AP` in Odin or `--BOOT` in Heimdall). Do NOT touch `EFS`, `RADIO`, `PARAM`, or `BL`.
4. **Full stock restore (last resort):** Flash `AP_J200GDCU2ARL1...tar.md5` and `CSC_ODD_J200GODD2ARL1...tar.md5` in Odin (`BL` and `CP` only if needed, though avoiding `BL`/`CP` keeps bootloader/modem untouched).
