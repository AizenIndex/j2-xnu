# SM-J200G (Exynos 3475) Physical RAM Map

**Last updated:** 2026-12-06  
**Device:** Samsung Galaxy J2 (`SM-J200G`, `j2ltedd`, Exynos 3475, 4x Cortex-A7, 1 GiB LPDDR3)  
**Sources:** Live M1 run photos (`media_1796542928356_99bd3b5d.jpg`, `media_1796542928363_363c5844.jpg`), live M0 run, `mmcblk0boot0.img` (`BL2/EPBL` + `sboot.bin` + `t-base`), `BOOT_m1_readback.img` DTB, `device-info/dt_regs.txt`, `kernel_src/arch/arm/boot/dts/`.

---

## 1. Complete Physical Memory Map (`0x20000000 .. 0x5FFFFFFF`)

Every claim carries an evidence label: **[VERIFIED]** (directly observed on phone hardware/M0/M1 photos or live partition dumps), **[FROM SOURCE]** (decoded directly from `mmcblk0boot0.img`/`sboot.bin`, `boot-m1.img` DTB, or `kernel_src` DTS), or **[GUESS]** (inferred range/boundary not directly bounded on live hardware yet).

| Start (PA) | End (PA, inclusive) | Size | Owner / Function | Evidence | Usable for XNU? |
|---|---|---|---|---|---|
| `0x20000000` | `0x2FFFFFFF` | 256 MiB (`0x10000000`) | **DT Bank 0** (`memory/reg[0]`) — Bootloader, loader, DTB, ramdisk, debug logs | **[VERIFIED]** (M1 screen `MEM [0]`) | **No (reserve entire bank)** — holds S-Boot, loader, DTB, ramdisk, page tables, debug logs |
| `0x20004000` | `0x20007FFF`? | 16 KiB? | Prior BL2/warm-boot TTBR1 trace (`TTBR1=0x2000406A`, unused when `TTBCR.N=0`) | **[VERIFIED]** reg value / **[GUESS]** origin | No |
| `0x20007800` | `0x20007FFF` | 2 KiB (`0x800`) | S-Boot `boot_img_hdr` staging area (`ANDROID!` header loaded right below kernel) | **[FROM SOURCE]** (`sboot.bin` `0x23e04c90`) | Scratch only after handoff |
| `0x20008000` | `0x20010E77` | `0x8E78` (36,472 B) | **M1 Loader Image + Stacks** (`PC=0x20008000`, `NOW_SP=0x2000EE78`, `PAN_SP=0x20010E78`) | **[VERIFIED]** (M1 screen) | Reserved for M2 loader while running |
| `0x21F00000` | `0x21F1570E` (window `..0x21FFFFFF`) | `0x1570F` (87,823 B; ~1 MiB slot) | **Linux DTB** patched by S-Boot (`R2=0x21F00000`, `v=17`, `sz=87823`) | **[VERIFIED]** (M1 screen) | Read by loader if needed, then reclaimable |
| `0x22000000` | up to `0x23DFFFFF` | Up to 30 MiB (`0x01E00000` cap) | **Ramdisk staging buffer** (`sboot.bin` copies `r_size` bytes here; M1 used 90 B) | **[FROM SOURCE]** (`sboot.bin` `0x23e04c28, 0x23e04d7c`, DTS `chosen`) | **M2 kernel Mach-O delivery buffer** (loader copies segments into `[0x30000000+)` before jump) |
| `0x23DF8800` | `~0x240FBFFF` | ~3 MiB | **S-Boot image, data, BSS & stack** (`VBAR=0x23E00000`, `SP=0x23EEC038` at M1 entry) | **[VERIFIED]** (`VBAR`/`SP`) / **[FROM SOURCE]** (`BASE=0x23DF8800`) | **No** — avoid touching in case TZ/PSCI/panic or M1b/M2 return needs S-Boot intact |
| `0x240FC000` | `0x240FFFFF` | 16 KiB (`0x4000`) | **S-Boot L1 Translation Table** (`TTBR0=0x240FC000`, 4096 x 4 B sections) | **[VERIFIED]** (M1 screen) | **No** while MMU is on with `TTBR0=0x240FC000` |
| `0x24F00000`, `0x25100000`, `0x25700000` | `~0x25FFFFFF` | ~1–17 MiB | S-Boot internal buffers / driver & MobiCore/TZ staging referenced in S-Boot MMU setup | **[FROM SOURCE]** (`sboot.bin` `0x23e12ed0..dc`, `0x23e16850`) / **[GUESS]** bounds | **No** |
| `0x26000000` | `~0x267FFFFF` (adjacent logs to `0x27401FFF`) | 8 MiB (`ess`) + log slices | **`ess_setup`** (Exynos Snapshot crash/ring buffer; literals `0x26000000`, `0x26800000`, `0x26A00000`, `0x26E00000`, `0x27000000`) | **[VERIFIED]** (`bootargs` `ess_setup=0x26000000`) / **[FROM SOURCE]** (`sboot.bin` `0x23e11ea8..c4`) | **No** |
| `0x27402000` | `0x27601FFF` | 2 MiB (`0x200000`) | **`sec_tima_log`** (`sec_tima_log=0x200000@0x27402000`) | **[VERIFIED]** (M1 `ARGS`) | **No** |
| `0x27604000` | `0x27643FFF` | 256 KiB (`0x40000`) | **`sec_avc_log`** (`sec_avc_log=0x40000@0x27604000`; `0x27646000..0x2768A200` `sec_tsp`/`pmu`/`cmu` log addresses in S-Boot) | **[VERIFIED]** (M1 `ARGS`) / **[FROM SOURCE]** (`sboot.bin` `0x23e05978..88`) | **No** |
| `0x30000000` | `0x3FFFFFFF` | 256 MiB (`0x10000000`) | **DT Bank 1** (`memory/reg[1]`) | **[VERIFIED]** (M1 screen `MEM [1]`) | **YES — Clean general RAM** |
| `0x40000000` | `0x4FFFFFFF` | 256 MiB (`0x10000000`) | **DT Bank 2** (`memory/reg[2]`) | **[VERIFIED]** (M1 screen `MEM [2]`) | **YES — Clean general RAM** |
| `0x50000000` | `0x5F4FFFFF` | 245 MiB (`0x0F500000`) | **DT Bank 3** (`memory/reg[3]`; stops 11 MiB below `0x60000000`) | **[VERIFIED]** (M1 screen `MEM [3]`) | **Partially reserved (contains `shmem` & `FB`)** |
| `0x50000000` | `0x55BFFFFF` | 92 MiB (`0x05C00000`) | **SHANNON308 Modem Shared Memory** (`shmem@50000000`, `ipc_offset=0x5800000`, `ipc_size=0x400000`) | **[FROM SOURCE]** (`boot-m1.img` DTB & `modem-ss308ap-pdata.dtsi:218-225`) | **AVOID for safety** — CP modem aperture; unknown if modem DMA could touch it on warm reboot |
| `0x55C00000` | `0x57E04FFF` | 34.02 MiB | Gap between `shmem@50000000` and bootloader framebuffer (note `0x58000000..0x5EFFFFFF` mapped WB in S-Boot `0x23e12e34..54`) | **[FROM SOURCE]** (`sboot.bin` MMU table + DTB) | Avoid unless proven unused by ION/display |
| `0x57E05000` | `0x57FFF3FF` | 2,073,600 B (`0x1FA400`, ~1.98 MiB) | **Bootloader Framebuffer (`DECON` Window 0)**: `540 * 960 * 4`, `stride=2160`, `BGRA_8888`. Exclusive end = `0x57FFF400`. | **[VERIFIED]** (M0+M1 display + M1 `BFB=57E05000 540x960`) | **No (Active Display Scanout)** — pass as `boot_args.Video` |
| `0x58C54000` / `0x5AFE0000` | — | — | Literal addresses inside `sboot.bin` (`0x23e44f60`/`0x23e4f140`, likely fastboot/download/heap scratch buffers) | **[FROM SOURCE]** (`boot0` literals) | Outside `[0x30000000, 0x50000000)` |
| `0x5F500000` | `0x5FFFFFFF` | 11 MiB (`0x00B00000`) | **TrustZone / Secure World (`t-base` SWd)** — Excluded from DT `/memory`; programmed in `TZASC` (`0x10410000`) by BL2 as Secure-only (`0xC0000B01`). Binary is `t-base-PK-Exynos3475-Android-302B-V004-20150709_090523_32` in `mmcblk0boot0.img` `0x0d8000..0x158910`. | **[FROM SOURCE]** (`mmcblk0boot0.img` BL2 `0x2220..3c, 0x2450..80, 0x2510` + `t-base`) & **[VERIFIED]** (DT `MEM[3]` ends `0x5F500000`) | **HARD NO** — TZASC-protected Secure DRAM; Normal-world access aborts |

---

## 2. Specific Questions Checked for `RAM_MAP.md`

### A. TrustZone / Secure Area Discovery
1. **`kernel_src` `j2lte` DTS:** `exynos3475-j2_common.dtsi` defines NO static TZ fixed-address carveout under `/reserved-memory` (only `/reserved-memory/mfc_nfw` with dynamic `size=<0x100000> alignment=<0x100000> id=<12>`, plus dynamic ION contig heaps in `ion {}` at lines 473–500) and calls `/firmware@02055000` (`samsung,secure-firmware`). Instead, Samsung hides the TrustZone DRAM slice **before Linux sees `/memory`** by shortening DT bank `[3]` from `0x10000000` to `0x0F500000` (`0x50000000 .. 0x5F4FFFFF`, leaving out `0x5F500000 .. 0x5FFFFFFF`) **[VERIFIED]**.
2. **`mmcblk0boot0.img` (`BL2` + `sboot.bin` + `t-base`):**
   - `mmcblk0boot0.img` contains the signed **`t-base-PK-Exynos3475-Android-302B-V004-20150709_090523_32`** (`MCLF` image at `0x0d8000..0x158910`) **[VERIFIED]**.
   - Disassembly of BL2 (`mmcblk0boot0.img` `0x2220..0x223c`, `0x2450..0x2480`, `0x2510`) shows BL2 subtracting **`0x00B00000` (11 MiB)** from DRAM top (`0x60000000 -> 0x5F500000` on 1 GiB devices; table at `0x2510..0x2518` also lists `0x5F500000`, `0x7F500000`, `0x9F500000`) and writing region registers in TZASC (`0x10410000+0x110..0x148`) with attribute `0xC0000B01` (Secure RW, Non-Secure blocked) **[FROM SOURCE]**.
   - `sboot.bin` (`0x23e4ebe0`, `0x23e4d020`, `0x23e4ec40`) interacts with TZSW / MobiCore via SMC (`mobismc`, `"DMV: Successfully informed TZ..."`) and notes `"MobiCore"` driver buffers (`tboot ctx base`) **[FROM SOURCE]**.

### B. Could S-Boot DECON Be Scanning a Second Framebuffer?
- **No — S-Boot uses a single buffer at `0x57E05000` (`[FROM SOURCE]` + `[VERIFIED]`):**
  1. Disassembly of `sboot.bin` DECON initialization (`0x23e1e1ec..0x23e1e318`) passes `r1 = 0` (**Window 0 only**) and sets a single pixel base `movw lr, #0x5000; movt lr, #0x57e0` (`0x57E05000`) in `win_config`, followed by enabling Window 0 (`bl 0x23e1de88`), waiting/updating (`bl 0x23e1dc74`), and updating registers (`bl 0x23e1ddf4`). No second framebuffer address or Window 1 setup appears anywhere in DECON init.
  2. The S-Boot framebuffer struct at `0x23e54928` holds `[width=0x21c (540), height=0x3c0 (960), addr=0x57e05000]`, matching `/decon_fb@14830000/bootloader_fb` (`<0x57E05000 0 0 540 960 0>`).
  3. `/proc/device-tree/decon_fb@14830000` flags `dsi_mode=0`, `psr_mode=0`, `trig_mode=0` confirm continuous video-mode DMA scanout from that single buffer (not command-mode dual-buffered tear-effect scanning), and writing pixels directly to `0x57E05000` in both M0 and M1 appeared immediately on screen **[VERIFIED]**.
  - **Exclusive end address:** `0x57E05000 + (540 * 960 * 4) = 0x57E05000 + 0x1FA400 = 0x57FFF400` (last byte `0x57FFF3FF`).

---

## 3. Evaluation of Candidate XNU Physical Region

### User's Candidate: `[0x30000000, 0x57E05000)` (`~638 MiB`)
What it gets **right**:
- Completely excludes all Bank 0 bootloader/loader/DT/ramdisk/log regions (`0x20000000..0x2FFFFFFF`), the framebuffer (`0x57E05000..0x57FFF3FF`), and TrustZone (`0x5F500000..0x5FFFFFFF`).

What could make `[0x30000000, 0x57E05000)` **unsafe**:
1. **`shmem@50000000` (`[0x50000000, 0x55C00000)`, `92 MiB`) sits inside it:** Verified in `boot-m1.img` DTB (`reg = <0x50000000 0x5c00000>`). Even though SHANNON308 CP firmware is normally loaded by Android `cbd`/`mif` rather than S-Boot, if a warm reboot ever left modem DMA active or if TZ/bus firewalls restrict any slice of `0x50000000..0x57E04FFF`, giving XNU pages inside `[0x50000000, 0x57E05000)` creates unnecessary risk **[FROM SOURCE / GUESS]**.
2. **MMU table probe:** M1 only checked 5 specific addresses in `TTBR0`. We haven't yet seen the full `4096`-entry `TTBR0` dump (`0x240FC000`) to confirm nothing unusual (fault/secure hole/device mapping) exists inside `0x30000000..0x57E04FFF` (**M1b** will check this!).

### Recommended Safe Candidate for M2/M3: **`[0x30000000, 0x50000000)` (`memSize = 0x20000000` = `512 MiB`)**
- Spans **DT Banks 1 + 2 (`0x30000000..0x4FFFFFFF`)** cleanly, avoiding Bank 0 (`<0x30000000`), `shmem@50000000` (`>=0x50000000`), `FB` (`0x57E05000`), and `t-base` TZ (`0x5F500000`).
- `512 MiB` is huge for 32-bit XNU bring-up, trivially fits `MEM_SIZE_MAX = 0x40000000` (1 GiB), and fits cleanly inside `TTBCR.N = 2` (`1 GB` TTBR0 / `3 GB` TTBR1). Once we dump the full `TTBR0` table in **M1b** and check `/proc/iomem` in TWRP, we can verify zero hidden reservations in `[0x30000000, 0x50000000)`.
