# Third-Party Notices & APSL 2.0 Modification Inventory

## 1. Repository Licensing Summary
- **Original code, tools, docs, and patches authored in this repository** (`src/milestone0/`, `src/m1/`, `src/m2/`, `src/tools/`, `tools/`, `docs/`, `notes/`, `patches/`): licensed under the **MIT License** ([../LICENSE](../LICENSE)).
- **Upstream Apple XNU source tree (`src/xnu-4570.71.2/`) and Apple-derived modifications**: governed by the **Apple Public Source License 2.0** ([APSL-2.0.txt](APSL-2.0.txt)) and original per-file copyright/license headers (origin: `apple-oss-distributions/xnu`, tag `xnu-4570.71.2`, commit `925687e1592f2ca08052622e35d1f61df4ad3c85`).

---

## 2. Third-Party Projects Read (Not Copied)
No source code was copied from any external iOS-on-Android or third-party kernel/loader repository (`0` copied-code matches verified in `src/` and `patches/`). The following repositories were inspected read-only for architectural comparison, licence verification, or technique reference:

| Project | Licence Status | Purpose of Inspection |
|---|---|---|
| `kOtusin/xnu-j1xlte` | Inspection only — newly authored port files carry no reuse licence | Hardware register comparison & build-feasibility check (no code copied) |
| `kOtusin/uniloader` | `GPL-2.0` | Bootloader bring-up comparison & licence check (no code copied) |
| `Garysss123/xnu-hd2` | `APSL-2.0` for Apple core; **INSPECTION ONLY** for new port files | Licence audit & historical reference (no code copied) |
| `HTC-Leo-Revival-Project/xnu` | HTTP `404` — status `UNKNOWN` | Checked upstream link availability only |
| `dipa-studio/ios-sweet` | `MIT` | Read for clean-room methodology (Apple DT construction, bring-up architecture) |
| `tiann/idroid` | `GPL-3.0` | Read for `fwprep` technique understanding only (no code copied) |

Host toolchain build sources (`bootstrap_cmds` / `mig`, `libdispatch`, `cctools-port`, `ld64`, LLVM `compiler-rt` builtins) are not vendored in git; [tools/bootstrap_toolchain.sh](../tools/bootstrap_toolchain.sh) fetches them separately under their respective upstream licences.

---

## 3. APSL 2.0 Modified Apple Files Inventory (Pending Inline Notices)
APSL 2.0 Section 2.2(a) requires a prominent notice inside each Modified File stating who changed the file and when. Editing all **36** modified Apple files inline across C, C++, ARM assembly, Makefiles, shell scripts, Perl, and Python right now was **not** done inline because it shifts line numbers across every exported patch in `patches/0001..0022` and requires re-exporting and re-verifying all `xnu-4570.71.2` builds and QEMU tests.

Until inline per-file notices are inserted and `patches/0001..0022` re-verified, the exact set of modified Apple files (`2026-12`, modified by `j2-ios-port contributors` for `SM-J200G` / `Exynos 3475` bring-up) is listed below (`git diff` vs upstream `xnu-4570.71.2`):

### Modified Apple Files (`36`)
1. `src/xnu-4570.71.2/SETUP/config/doconf` (`0008`: bash port replacing `csh`)
2. `src/xnu-4570.71.2/bsd/kern/makekdebugevents.py` (`0008`: Python 3 print/bytes compatibility)
3. `src/xnu-4570.71.2/bsd/net/if_ipsec.c` (`0010`: `#if IPSEC_NEXUS` guard)
4. `src/xnu-4570.71.2/bsd/net/if_var.h` (`0007`: 8-byte alignment for `armv7s` `if_data_internal`)
5. `src/xnu-4570.71.2/bsd/sys/make_posix_availability.sh` (`0008`: POSIX `sh` `usage()`)
6. `src/xnu-4570.71.2/config/newvers.pl` (`0019`: optional `KERNEL_BUILD_DATE` / `KERNEL_BUILDER` overrides)
7. `src/xnu-4570.71.2/iokit/Kernel/IOLib.cpp` (`0022`: `J2PE-TRACE:` wait diagnostics)
8. `src/xnu-4570.71.2/iokit/Kernel/IOPMrootDomain.cpp` (`0022`: `J2PE-TRACE:` diagnostics)
9. `src/xnu-4570.71.2/iokit/Kernel/IOPlatformExpert.cpp` (`0021`/`0022`: minimal `J2PE` platform expert + trace)
10. `src/xnu-4570.71.2/iokit/Kernel/IOService.cpp` (`0022`: `J2PE-TRACE:` `waitQuiet` diagnostics)
11. `src/xnu-4570.71.2/iokit/KernelConfigTables.cpp` (`0021`: `'ARM,Exynos3475'` -> `J2PE` personality)
12. `src/xnu-4570.71.2/libkern/conf/files.arm` (`0013`: drop omitted ARM zlib asm files)
13. `src/xnu-4570.71.2/libkern/libkern/Makefile` (`0008`: use `$(INSTALL)` macro)
14. `src/xnu-4570.71.2/makedefs/MakeInc.def` (`0004`/`0012`/`0015`/`0019`: `EXYNOS3475`, `neon-vfpv4`, `-segalign,0x1000`, `-no_uuid`)
15. `src/xnu-4570.71.2/osfmk/arm/arm_init.c` (`0017`: `M3B_CANARY` markers and `m3b_fb_va`)
16. `src/xnu-4570.71.2/osfmk/arm/commpage/commpage.c` (`0006`: `#ifdef __arm64__` guard on remote_time)
17. `src/xnu-4570.71.2/osfmk/arm/cpu.c` (`0003`: pass PA `gPhysBase` directly to `ml_io_map`)
18. `src/xnu-4570.71.2/osfmk/arm/locore.s` (`0017`: `M3B_CANARY` exception bars + 3x32 binary cells)
19. `src/xnu-4570.71.2/osfmk/arm/machine_routines.c` (`0017`: `M3B_CANARY` marker hook)
20. `src/xnu-4570.71.2/osfmk/arm/model_dep.c` (`0018`: `SavePanicInfo` NULL guard + `M3B_CANARY` debug hook)
21. `src/xnu-4570.71.2/osfmk/arm/proc_reg.h` (`0002`: `CPU_ARCH_ARMv7s` under `ARM_BOARD_CONFIG_EXYNOS3475`)
22. `src/xnu-4570.71.2/osfmk/arm/rtclock.c` (`0022`: `J2PE-TRACE:` `machine_delay_until` diagnostics)
23. `src/xnu-4570.71.2/osfmk/arm/start.s` (`0017`: `M3B_CANARY` early-boot markers and `0x57E`/`0x57F` FB section maps)
24. `src/xnu-4570.71.2/osfmk/conf/files.arm` (`0009`: generic C `ccn_set.c`)
25. `src/xnu-4570.71.2/osfmk/console/video_console.c` (`0020`: `m3b_early_buf` pre-`vm_initialized` ring buffer)
26. `src/xnu-4570.71.2/osfmk/console/video_scroll.c` (`0018`: `<< 2` 32-bpp stride fix)
27. `src/xnu-4570.71.2/osfmk/kern/debug.c` (`0017`: `M3B_CANARY` panic/debugger bar hook)
28. `src/xnu-4570.71.2/osfmk/kern/ipc_mig.c` (`0011`: `mach_msg_destroy_from_kernel` compat shim)
29. `src/xnu-4570.71.2/osfmk/kern/ipc_mig.h` (`0011`: `mach_msg_destroy_from_kernel` prototype)
30. `src/xnu-4570.71.2/osfmk/prng/random.c` (`0022`: `J2PE-TRACE:` `read_random` diagnostics)
31. `src/xnu-4570.71.2/osfmk/vm/vm_object.c` (`0014`: `memcpy` for `const` `wired_page_count` member)
32. `src/xnu-4570.71.2/pexpert/arm/pe_init.c` (`0018`: `-v` text console setup)
33. `src/xnu-4570.71.2/pexpert/arm/pe_kprintf.c` (`0018`: `m3b_kputc` mirror to `vcputc` + `serial_putc`)
34. `src/xnu-4570.71.2/pexpert/arm/pe_serial.c` (`0016`: bounded `tr0()` spin timeout)
35. `src/xnu-4570.71.2/pexpert/pexpert/arm/Makefile` (`0001`: install `Exynos3475.h`)
36. `src/xnu-4570.71.2/pexpert/pexpert/arm/board_config.h` (`0001`: `ARM_BOARD_CONFIG_EXYNOS3475` selection)

### Newly Added Files Inside `src/xnu-4570.71.2/` (`3`)
1. `src/xnu-4570.71.2/pexpert/pexpert/arm/Exynos3475.h`
2. `src/xnu-4570.71.2/san/conf/Makefile.arm`
3. `src/xnu-4570.71.2/san/conf/files.arm`
