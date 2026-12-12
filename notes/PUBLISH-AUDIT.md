# Public Release Safety Audit (`PART 0` — Read-Only)

**Date:** 2026-12-12  
**Branch audited:** `main` (`0a90fb7`), all 25 commits in git history + working tree on disk.

## Verdict: `PUBLISH CLEAN TREE ONLY` (`CONFIRMED`)
- **Do NOT push raw `main` git history publicly as-is.** Five commits (`0841e73` through `0a90fb7`) contain a Windows username path in `docs/M3c1_DECODE.md:12` and an ADB device serial in `docs/M3c1_DECODE.md:12,15` and `notes/JOURNAL.md:895`; additionally `device-info/cpuinfo.txt:85` exposes a 16-hex byte-swapped hardware serial (`Serial`) across history.
- **No proprietary firmware dumps, partition images, videos, Apple IPSW/dyld/iBoot binaries, or copied third-party source code exist in git history (`0` hits).** Cleaning those tracked identifiers and untracking any sensitive device info on a clean branch (`publish-prep`, and exporting/squashing into a fresh orphan/filtered public history later if desired) yields a completely clean tree.

---

## 1. Tracked Files Larger Than 1 MiB (`CONFIRMED`)
Only two files in `git ls-files` exceed `1,048,576` B; both are upstream Apple `xnu-4570.71.2` headers:
1. `2,638,930` B (`2.52 MiB`): `src/xnu-4570.71.2/EXTERNAL_HEADERS/AvailabilityInternal.h`
2. `2,435,338` B (`2.32 MiB`): `src/xnu-4570.71.2/EXTERNAL_HEADERS/architecture/arm/arm_neon.h`

---

## 2. Files Under `backups/`, `build/`, and `*.img` / `*.tar` / `*.tar.md5` / `*.mp4` / `*.sboot` / `*.bin` (`CONFIRMED`)
- **Tracked in git:** **`0` files** (`git ls-files` contains none of them; all are already untracked / gitignored).
- **Present on disk (`untracked`, total ~`279`+ MiB ignored locally):**
  - **Samsung stock firmware & full partition dumps (`backups/`):** `BOTA0.img` (`4,194,304` B), `BOTA1.img` (`4,194,304` B), `mmcblk0boot0.img` (`4,194,304` B), `mmcblk0boot1.img` (`4,194,304` B), `PARAM.img` (`8,388,608` B), `RECOVERY.img` (`15,728,640` B), `BOOT.img` (`13,631,488` B), `stock-boot.tar.md5` (`7,618,609` B), `BOOT_step4_readback.img` (`13,631,488` B), plus full-partition readbacks from `BOOT_post_step3.img` through `BOOT_m3c1b_readback.img` (`13,631,488` B each, whose tail contains stock boot partition tail bytes), and `backups/CHECKSUMS.sha256` (`2,859` B).
  - **Compiled build outputs & QEMU dumps (`build/`, `src/milestone0/`, `src/m1/build/`, `src/m2/build/`):** unsigned/packed images (`boot-hello.img`, `boot-hello.tar.md5`, `boot-m1*.img`, `boot-m2a.img`, `boot-m3a.img`, `boot-m3b*.img`, `boot-m3c1*.img`), loader binaries (`*.bin`), Mach-O/ELF outputs, QEMU framebuffer dumps (`*_fb.bin`, `*_bc.bin`, `*_wdt.bin`), and build logs (`xnu_build_*.log`).

---

## 3. Privacy, Serial, Path, IMEI, and MAC Grep (`CONFIRMED`)

| Pattern | Tracked HEAD Hits | History (`25` commits) | Untracked Files | Assessment |
|---|---:|---:|---:|---|
| Windows username (`<WIN_USER>`) | `1` (`docs/M3c1_DECODE.md:12`) | `5` commits (`0841e73..0a90fb7`) | `notes/RUNLOG.md` | **Needs scrub** (replace with `<repo>/`) |
| Windows user-profile path (case-insensitive) | `1` (`docs/M3c1_DECODE.md:12`) | `5` commits (`0841e73..0a90fb7`) | `notes/RUNLOG.md` | **Needs scrub** |
| WSL home path | `0` | `0` | `0` | Clean |
| ADB serial prefix | `3` (`docs/M3c1_DECODE.md:12,15`, `notes/JOURNAL.md:895`) | `5` commits (`0841e73..0a90fb7`) | `notes/RUNLOG.md` | **Needs scrub** (`<ADB_SERIAL>`) |
| Byte-swapped `cpuinfo` hardware `Serial` | `1` (`device-info/cpuinfo.txt:85`) | Present in `device-info/cpuinfo.txt` | `0` | **Needs scrub / untrack** (`Serial : <REDACTED>`) |
| `SM-J200G serial` / `ro.serialno` / `ro.boot.serialno` | `3` (`device-info/getprop.txt:429,679` placeholder; `notes/JOURNAL.md:808` check note) | Checked | `0` | Safe placeholders (`<DEVICE_SERIAL>`) |
| 15-digit numbers (`IMEI`-length) | `3` (`src/xnu-4570.71.2/osfmk/arm64/proc_reg.h:1312,1332` `000000000000000` ASCII register diagram; `osfmk/kern/pms.h:36` `790560000000000ULL` century constant) | Upstream XNU only | `0` | **False positives** (Apple constants, `0` IMEIs) |
| MAC-like addresses (`xx:xx:xx:xx:xx:xx`) | `0` | `0` | `0` | Clean |
| Personal email strings | `0` | `0` | `0` | Clean |
| Other Windows paths (`D:\DEVICES\...`) | `notes/JOURNAL.md:89-90`, `notes/RECOVERY.md:8,24,27` | Checked | `0` | Recommend replacing local host `D:\...` / `C:\...` inventory logs/lines in `publish-prep` |

---

## 4. Third-Party Project Mentions Outside `docs/` (`CONFIRMED`)
Searched `j1xlte`, `uniloader`, `xnu-hd2`, `mi4-ios7`, `ios-sweet`, `HTC-Leo` (case-insensitive) across all non-`docs/` tracked files:
- **`src/` and `patches/`:** **`0` hits — `0` `POSSIBLE COPIED CODE` flags.**
- Remaining non-`docs/` hits are strictly `.gitignore` exclusion rules, `LICENSE-NOTICE.md` negative-copy statement, `README.md` excluded clones note, `notes/{HACKIOS_STUDY,JOURNAL,LEADS}.md` reference notes, and `tools/inspect_deps_leads.py` repository lookup URLs.

---

## 5. Apple IPSW, `dyld_shared_cache`, Kernelcache, `iBoot`, AMFI Binary Search (`CONFIRMED`)
- **`0` hits.** No Apple proprietary runtime binaries, IPSWs, shared caches, or iBoot/AMFI binaries exist anywhere on disk or in git.

---

## 6. Top 20 Largest Git Blobs in Full History (`CONFIRMED`)
All 20 largest blobs across `git rev-list --objects --all` (`2,638,930` B down to `252,478` B) are upstream Apple `src/xnu-4570.71.2` source/header files (`AvailabilityInternal.h`, `arm_neon.h`, `dtrace.c`, `vm_map.c`, `GearImage.h`, `OSKext.cpp`, `IOPMrootDomain.cpp`, `necp.c`, `vfs_syscalls.c`, `vm_pageout.c`, `IOServicePM.cpp`, `pmap.c`, `kern_memorystatus.c`, `key.c`, `pf.c`, `kern_event.c`, `nfs4_vnops.c`, `vfs_subr.c`, `vm_resident.c`). **`0` firmware dumps, videos, or partition images exist in git history.**

---

## 7. Phone `dmesg` & `device-info/` Identifier Check (`CONFIRMED`)
- **`device-info/dmesg.txt` (`238,856` B):** **`0` hits** for `imei`, `serial`, `msisdn`, `imsi`, `iccid`, `bdaddr`, `bt_mac`, `wlan_mac`, colon-separated MACs, or 15-digit numbers.
- **`device-info/dt_summary.txt` & `device-info/getprop.txt`:** Contain field keys `androidboot.serialno`, `ro.boot.serialno`, `ro.serialno`, `ro.bt.bdaddr_path`, and `gsm.current.phone-type`, with serials already redacted to `<DEVICE_SERIAL>`.
- **`device-info/cpuinfo.txt`:** Line 85 contains field `Serial` with a non-zero 16-hex value (must be removed/untracked or redacted in `publish-prep`).
