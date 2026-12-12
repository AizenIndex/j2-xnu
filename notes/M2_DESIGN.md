# Milestone 2 (M2) Design: Mach-O Loader & XNU Handoff Architecture

**Last updated:** 2026-12-06  
**Target XNU Source:** `j2-xnu/src/xnu-4570.71.2` (`armv7`, `ARM_VMSA=7`)  
**Target Hardware:** Samsung Galaxy J2 (`SM-J200G`, Exynos 3475, 4x Cortex-A7, verified M1 entry state)  
**Scope:** Design-only document; **M3 XNU kernel build remains paused.**

---

## 0. SM-J200G RAM Map (`0x20000000 .. 0x5F4FFFFF`) & S-Boot Cacheability

See also `j2-xnu/notes/RAM_MAP.md` (full `0x20000000..0x5FFFFFFF` table including `0x5F500000..0x5FFFFFFF` TrustZone carveout). Key regions across `0x20000000 .. 0x5F4FFFFF`:

| Physical Range | Region / Owner | Status | Notes |
|---|---|---|---|
| `0x20000000..0x2FFFFFFF` | **DT Bank 0** (`memory/reg[0]`, `256 MiB`) | **[VERIFIED]** | Reserved out of XNU RAM |
| `0x20007800..0x20007FFF` | S-Boot `boot_img_hdr` staging | **[FROM SOURCE]** | Holds `ANDROID!` header (`r_size` at `+0x10`) |
| `0x20008000..0x20011F5F` | Payload image + stacks (`M1`: `0x8E78` B, `M1b`: `0x9F60` B) | **[VERIFIED]** | Loader runs here (`1:1` Strongly-Ordered under S-Boot) |
| `0x21F00000..0x21F1570E` | Patched Linux FDT (`r2`, `87,823` B) | **[VERIFIED]** | S-Boot DT passed at entry `r2` |
| `0x22000000..<0x23E00000` | S-Boot ramdisk slot (`<= 30 MiB` S-Boot cap, `<= 13 MiB` `BOOT` flash) | **[FROM SOURCE]** | M2 carries Mach-O kernel blob here |
| `0x23DF8800..~0x240FBFFF` | S-Boot code/data/stack (`VBAR=0x23E00000`, `SP=0x23EEC038`) | **[VERIFIED] / [FROM SOURCE]** | **`23E-24E` WB-WA cached** (`T1C1B1`); avoid overwriting before handoff |
| `0x240FC000..0x240FFFFF` | S-Boot `TTBR0` L1 table (`16 KiB`) | **[VERIFIED]** | Inside `23E-24E` WB-WA; full 4096-entry map verified in M1b |
| `0x26000000..0x2768FFFF` | `ess_setup`, `sec_tima_log`, `sec_avc_log`, `sec_*` debug logs | **[VERIFIED] / [FROM SOURCE]** | Inside `257-57F` (`T0C1B0`); excluded by `physBase = 0x30000000` |
| `0x30000000..0x3FFFFFFF` | **DT Bank 1** (`256 MiB`) | **[VERIFIED]** | **`257-57F` `T0C1B0X0` Write-Through** — **Clean XNU RAM (`physBase`)** |
| `0x40000000..0x4FFFFFFF` | **DT Bank 2** (`256 MiB`) | **[VERIFIED]** | **`257-57F` `T0C1B0X0` Write-Through** — **Clean XNU RAM (`memSize = 0x20000000`)** |
| `0x50000000..0x55BFFFFF` | `shmem@50000000` (`92 MiB` SHANNON308 modem aperture) | **[VERIFIED] / [FROM SOURCE]** | Inside `257-57F` (`T0C1B0`); verified in live `DT1` + DTB |
| `0x55C00000..0x57E04FFF` | Bank 3 gap below FB | **[VERIFIED] / [GUESS]** | `257-57F` (`T0C1B0`); `580-5EF` (`0x58000000..0x5EFFFFFF`) verified **`T1C1B1X0` WB-WA** |
| `0x57E05000..0x57FFF3FF` | **Bootloader Framebuffer (`DECON` Win 0)** (`540x960x4`, `stride=2160`) | **[VERIFIED]** | Single buffer (`sboot.bin`); passed in `boot_args.Video` |
| `0x5F500000..0x5FFFFFFF` | **TrustZone SWd (`t-base`, `11 MiB`)** — outside `0x5F4FFFFF` | **[FROM SOURCE] / [VERIFIED]** | BL2 TZASC protected (`0xC0000B01`); excluded from DT `MEM[3]` |

### Cached vs. Uncached RAM Under S-Boot (`[VERIFIED]` in M1b)
- M1b full 4096-entry `TTBR0` dump (`N=0`, `BASE=0x240FC000`, `SCTLR=0x00C5187D` -> `TRE=0`) proved:
  - **`0x20000000..0x23DFFFFF` (`200-23D`):** `T0C0B0X0` (**Strongly-Ordered, uncached**) — loader + DTB + ramdisk slot.
  - **`0x23E00000..0x24EFFFFF` (`23E-24E`) & `0x58000000..0x5EFFFFFF` (`580-5EF`):** `T1C1B1X0` (**Normal Outer/Inner Write-Back Write-Allocate, cached**).
  - **`0x24F00000..0x256FFFFF` (`24F-256`) & `0x5F000000..0x7FFFFFFF` (`5F0-7FF`):** `T0C0B0X0` (**Strongly-Ordered, uncached**).
  - **`0x25700000..0x57FFFFFF` (`257-57F`):** `T0C1B0X0` (**Normal Outer/Inner Write-Through, No Write-Allocate**) — spans **`[0x30000000, 0x50000000)`**, `shmem@50000000`, and `0x57E05000` FB.
  - After M1b MMU-off (`SCTLR=0x00C50878`: `M=0, C=0, I=0, Z=1` `RAO/WI` on Cortex-A7), all physical RAM accesses are Strongly-Ordered until XNU enables its own MMU (`start.s:356`), while M2 must clear `SCTLR.C` **before** `DCCISW` clean+invalidate so zero stale read-allocated lines persist.

### TWRP DT (`device-info/twrp_dt_mem.txt`) vs. S-Boot `r2` DT (M1 Marker 8) & Stale `IFSR`/`IFAR`
1. **`/memory/reg` (`[VERIFIED]` identical):** Both TWRP DT and M1 `r2` DTB show identical 4 banks (`20000000+10000000`, `30000000+10000000`, `40000000+10000000`, `50000000+0F500000`); TWRP `/proc/iomem` confirms `20000000-5f4fffff : System RAM`.
2. **`/reserved-memory` (`[VERIFIED]` in TWRP / `[FROM SOURCE]` for M1):** TWRP DT has only `/reserved-memory/mfc_nfw` using dynamic `size=<0x100000>`, `alignment=<0x100000>`, `id=<12>` (`compatible="exynos5433-ion,mfc_nfw"`) and **no fixed `reg`**. M1's parser only printed child nodes with `reg`, explaining 0 `RESV` lines; M1b parses dynamic `size`/`alignment`/`id` to verify live `r2` directly on phone.
3. **`cmdline` (`[VERIFIED]`):** Both start with `console=ram 2oglevel=4 ...` (`PARAM.img` `0x700228`); TWRP adds `bootmode=2`.
4. **`IFSR`/`IFAR` (`[VERIFIED]`):** Normal M1 startup (`m1_main.c:137-153`) does not read or log `IFSR`/`IFAR`; `-dabt`'s panic dump showed `IFSR=00001005 IFAR=D58D480A` while raising a **Data Abort** (`DFSR=00000005`, `DFAR=F0000000`), confirming `IFSR`/`IFAR` retain untouched stale values on Data Aborts.

---

## 1. XNU Entry & Initialization Requirements (`FROM SOURCE` in `xnu-4570.71.2`)

### A. Exact CPU/MMU State `_start` Expects (`osfmk/arm/start.s`)
1. **CPU Mode & Interrupts:** PL1 **Supervisor (`SVC`) mode** with IRQ/FIQ disabled (`start.s:92` immediately runs `cpsid if`, `start.s:333` later clears async abort mask `A` after tables are ready). Our M1 verified entry is `CPSR = 0x600001D3` (`SVC`, IRQ+FIQ+async abort masked) **[VERIFIED]**.
2. **MMU (`SCTLR.M = 0`) & Caches:** `_start` runs initially from **physical addresses**! Look at `start.s:94-101` & `start.s:108-116`:
   - `start.s:94-101`: Invalidates I-cache (`mcr p15, 0, r11, c7, c5, 0`), `isb`, enables **`SCTLR.I` (`SCTLR_ICACHE`) and `SCTLR.Z` (`SCTLR_PREDIC`)**, then `dsb; isb`. Notice it expects **MMU (`M=0`) and D-cache (`C=0`) OFF** before jumping to `__start`, because it constructs new boot page tables (`topOfKernelData`), cleans L1/L2 caches (`start.s:281-306`), sets `TTBR0/TTBR1/TTBCR/DACR/PRRR/NMRR` (`start.s:149-155, 340-354`), and finally turns on **`SCTLR_ENABLE` (`M`) and `SCTLR_DCACHE` (`C`)** at `start.s:356-369`!
   - *Verified from `boot-m1` photo:* S-Boot leaves **`MMU=1, D-cache=1` (SCTLR `0x00C5187F`)**, so the M2 loader **must** disable MMU and D-cache (verified by **M1b**) before branching to XNU `_start`!
3. **`r0` Meaning (`start.s:86-90, 103-106`):** `r0` is the **physical address** of `struct boot_args` (`boot.h:45-59`):
   - `ldr r8, [r0, BA_PHYS_BASE]` (`start.s:104`)
   - `ldr r9, [r0, BA_VIRT_BASE]` (`start.s:105`)
   - `ldr r10, [r0, BA_MEM_SIZE]` (`start.s:106`)
   - `ldr r4, [r0, BA_TOP_OF_KERNEL_DATA]` (`start.s:149`)
   - `start.s:312-313` converts `r0` from physical to virtual (`r0 = r0 - r8 + r9`) right before calling `arm_init(boot_args *args)`.
4. **Mach-O Entry Point (`LC_UNIXTHREAD` PC) & Link Address vs `virtBase`/`physBase`:**
   - XNU is linked at **virtual addresses** starting at `virtBase` (`0x80000000`, e.g. `__TEXT` at `0x80001000` leaving the first 4 KiB page for Low Vectors / `LOW_EXC` alignment notes in `locore.s:69-72` & `arm_vm_init.c:326`).
   - Wait: `LC_UNIXTHREAD` encodes a **virtual entry PC** (`virt_entry`, e.g. `0x80001xxx` inside `__TEXT`). Because the M2 loader enters with **MMU OFF**, the loader must translate every segment **and the entry PC** via:
     $$\text{PA} = \text{VA} - \text{virtBase} + \text{physBase}$$
     and branch to **`phys_entry = entry_va - args.virtBase + args.physBase`**! Notice `start.s:186-191` immediately builds a temporary `1 MiB` `V=P` section around `pc` before enabling MMU, maps `[virtBase, virtBase + memSize)` -> `[physBase, physBase + memSize)` (`start.s:193-238`), jumps via virtual trampoline `arm_init_tramp` (`start.s:383-392`), switches TTBR0/1 past the boot tables (`start.s:393-396`), and enters `arm_init(args)` virtual!

### B. How `physBase`, `memSize`, `topOfKernelData`, and the 10 Pages Work
- **`start.s:148-280` (`topOfKernelData` + 10 pages = 40 KiB, page-aligned):**
  - `start.s:157-166` clears **`10 pages` (`ARM_PGBYTES * 10` = `40,960` bytes = `0xA000` bytes)** starting at physical address `args->topOfKernelData` (must be **16 KiB aligned** because `TTBR0`/`TTBR1` require 14-bit alignment for `TTBCR.N=0..2`; `arm_vm_init.c:139` defines `round_x_table` for 16 KiB!).
  - Exact layout of those 10 pages (`arm_vm_init.c:287-316, 370-399`, `start.s:213, 246`):
    - **Pages 0..3 (16 KiB):** `boot_tte` — trampoline L1 table containing both `V=P` and `V->P` kernel mappings while turning MMU on.
    - **Pages 4..7 (16 KiB):** `cpu_tte` (`topOfKernelData + 4 * 4096`) — runtime kernel L1 table, copied from `boot_tte`, then `V=P` cleared (`arm_vm_init.c:376-396`).
    - **Page 8 (4 KiB):** `L2` table for the tail `< 1 MiB` if `memSize` is not 1 MiB aligned (`start.s:213`, `arm_vm_init.c:297`).
    - **Page 9 (4 KiB):** `L2` table for `HIGH_EXC_VECTORS` (`0xFFFF0000`, `start.s:246`, `arm_vm_init.c:298, 308-316`).
- **`arm_vm_init.c:351-401, 493-536`:**
  - `gVirtBase = args->virtBase; gPhysBase = args->physBase; gPhysSize = args->memSize;`
  - Clamps `mem_size` to `memory_size` (if nonzero) and `MEM_SIZE_MAX` (`0x40000000` = 1 GiB, line 134).
  - Sets `static_memory_end = gVirtBase + mem_size` (line 359), **`avail_start = cpu_ttep + ARM_PGBYTES * 6`** (= `topOfKernelData + 10 * 4096`, line 399), **`avail_end = gPhysBase + mem_size`** (line 400).
  - Maps everything in `[end_kern, phystokv(topOfKernelData))` as `RWNX` (line 286 — notice **DT + boot_args must live BELOW `topOfKernelData` and ABOVE `end_kern`** so XNU maps them via `phystokv` and protects/retains them before `avail_start`!).
  - Calls `pmap_bootstrap((gVirtBase + MEM_SIZE_MAX + 0x3FFFFF) & 0xFFC00000)` (`arm_vm_init.c:505`), which allocates `pp_attr_table`, `io_attr_table`, `pv_head_table`, `ptd_root_table` cleanly out of `[avail_start, avail_end)` (`pmap.c:2878-2909`).

### C. What XNU Assumes About the Apple Device Tree (`pe_init.c`, `pe_identify_machine.c`, `pmap.c`, `device_tree.c`)
XNU does **NOT** parse Linux Flattened Device Tree (FDT `0xD00DFEED`) blobs! **`DTInit(boot_args->deviceTreeP)`** (`pe_init.c:310`) expects an **Apple DeviceTree** (`device_tree.h:72-84` — nested little-endian `{nProperties, nChildren}` + 32-byte NUL-padded property name + uint32 length + 4-byte-aligned payload):
1. Root node (`"/"`): `pe_init.c:318, 327` looks up `DTFindEntry("name", "device-tree", &entry)` for `"target-type"` and `"model"` (Wait: `device-tree` property `name = "device-tree\0"` MUST exist on root so `DTFindEntry("name", "device-tree")` hits!).
2. **`"/chosen"`** (`pe_init.c:80, 336`, `pe_consistent_debug.c:59`): checked for `"debug-enabled"`, `"firmware-version"`, `"unique-chip-id"`, `"dram-vendor-id"`, `"embedded-panic-log-size"` (optional); `/chosen/memory-map` (`pe_init.c:189`, optional).
3. **`"/cpus"` + active child (e.g. `"/cpus/cpu0"`) — `assert`-REQUIRED!** (`pe_identify_machine.c:109-118`): `DTLookupEntry(NULL, "/cpus", &cpus); assert(err == kSuccess);` and iterates children needing `state = "running"` plus `timebase-frequency`, `bus-frequency`, `memory-frequency`, `peripheral-frequency`, `fixed-frequency`, `clock-frequency`.
4. **`"/defaults"` — `assert`-REQUIRED!** (`pmap.c:2723-2727`): `err = DTLookupEntry(NULL, "/defaults", &entry); assert(err == kSuccess);` (may omit `pmap-io-granule`/`pmap-io-ranges` if MMIO is mapped via `ml_io_map`, or define non-RAM MMIO ranges outside `[gPhysBase, avail_end)`!).
5. **`"name" = "arm-io"` — REQUIRED for timer/IRQ init** (`pe_identify_machine.c:55, 232-243, 534-564`): Without `"arm-io"` (`device_type`, `ranges = <0x0, soc_phys, ...>`), `pe_identify_machine()` returns early and `pe_arm_map_interrupt_controller()` fails with `gSocPhys == 0`. Inside `"arm-io"`, XNU looks for `"interrupt-controller"="master"` (`GIC`), `"device_type"="timer"` (`MCT`), and serial (`"boot-console"` / `"uart2"` in `pe_serial.c:761-775`).

---

## 2. Evaluation of `physBase = 0x30000000` (`[0x30000000, 0x50000000)` vs `[0x30000000, 0x57E05000)`)

### Idea Verdict: **VIABLE & RECOMMENDED** (with `[0x30000000, 0x50000000)`, plus 1 critical XNU source fix noted for M3!)
Setting **`physBase = 0x30000000`** completely isolates S-Boot (`0x23E00000`), TZ/log regions (`0x26000000..0x2768FFFF`, `0x5F500000..0x5FFFFFFF`), our loader (`0x20008000`), FDT (`0x21F00000`), ramdisk blob (`0x22000000`), and the DECON framebuffer (`0x57E05000`) outside XNU's managed physical RAM `[physBase, physBase + memSize)`.

#### Why **`memSize = 0x20000000` (`512 MiB`, `[0x30000000, 0x50000000)`)** beats `0x27E05000` (`[0x30000000, 0x57E05000)`):
- Avoids **`shmem@50000000` (`[0x50000000, 0x55C00000)`, 92 MiB)** completely (see `RAM_MAP.md`).
- Leaves `0x57E05000` FB and `0x5F500000` TZ strictly out of bounds (`pmap.c:2751`: `pmap-io-ranges` cannot overlap `[gPhysBase, avail_end)`).

#### Specific XNU Checks on `physBase = 0x30000000` (`FROM SOURCE`):
1. **BUG CAUGHT IN `osfmk/arm/cpu.c:562` (affects BOTH `0x20000000` AND `0x30000000`!):**
   - `cpu.c:562`: `LowExceptionVectorsAddr = (void *)ml_io_map(ml_vtophys((vm_offset_t)gPhysBase), PAGE_SIZE);`
   - `ml_vtophys()` (`machine_routines.c:856`) calls `kvtophys()` (`pmap.c:6128`), which runs `mmu_kvtop(va)` (`machine_routines_asm.s:403`) and then `pmap_vtophys(kernel_pmap, va)` (which returns `0` for `va < 0x80000000`!). Since `arm_vm_init.c:381-396` clears `V=P` mappings at `[gPhysBase, gPhysBase+gPhysSize)`, **`ml_vtophys(0x30000000)` (or `ml_vtophys(0x20000000)`) returns `0`!** Note lines `572` and `582` right below it already use `(addr64_t)gPhysBase` and `phystokv(gPhysBase)` properly! **M3 fix:** change `cpu.c:562` to `ml_io_map((vm_offset_t)gPhysBase, PAGE_SIZE)` (or `phystokv(gPhysBase)`).
2. **Page 0 at `physBase` (`0x30000000..0x30000FFF`):** `cpu.c:565-582` writes `ExceptionLowVectorsBase` to `gPhysBase`. Because XNU links `__TEXT` starting at `gVirtBase + 0x1000` (`0x80001000`, `locore.s:69-72`, `arm_vm_init.c:326`), `0x30000000..0x30000FFF` is naturally unused padding below `__TEXT`, so nothing in kernel text/data is overwritten.
3. **`MEM_SIZE_MAX` (`arm_vm_init.c:134`) & `TTBCR.N=2` (`proc_reg.h:610`, `start.s:154`):** `memSize = 0x20000000 <= 0x40000000` (1 GiB). With `virtBase = 0x80000000`, `static_memory_end = 0xA0000000`, leaving `0xA0000000..0xFFFEFFFF` (~1.5 GiB KVA) open for dynamic `vm_page`, `pmap`, and `ml_io_map`.
4. **`start.s:186-191` `V=P` vs `virtBase`:** `gPhysBase = 0x30000000` does NOT overlap `gVirtBase = 0x80000000`, so `start.s:186` can safely map `0x3000xxxx` 1:1 into `TTBR0` while mapping `0x80000000..0xA0000000` into `TTBR1` (`start.s:194-206`), without `arm_vm_init.c:385` clipping needed!
5. **`M2 Test Kernel` Impact:** Our M2 stub won't run `cpu.c` — only MMU-off test entry at `0x30001000` (or `0x80001000` virtual with PA `0x30001000`)!

---

## 3. Complete Physical Memory Layout (`Boot -> M2 Loader -> XNU Handoff`)

| Region | Physical Address Range | Size / Alignment | Notes |
|---|---|---|---|
| **M2 Loader (`boot.img` kernel slot)** | `0x20008000 .. ~0x20020000` | ~100 KiB (`zImage` header + loader `.text/.bss/.stack`) | Loaded by S-Boot (`0x20007800` hdr + `0x20008000` code); outside XNU RAM |
| **Linux FDT (`R2`)** | `0x21F00000 .. 0x21F1570E` | ~88 KiB | Patched DTB passed in `r2`; loader reads cmdline/mem if desired, ignores later |
| **Mach-O Blob (`boot.img` ramdisk slot)** | `0x22000000 .. <0x23E00000` | **Up to 30 MiB (`0x01E00000`)** | Verified in `sboot.bin` (`0x23e04c28`: `cmp r8, #0x1e00000; bhi "Invalid RAMDISK LENGTH!"`; copied at `0x23e04d7c` to `0x22000000`) |
| **S-Boot + Stack + Page Tables** | `0x23DF8800 .. 0x240FFFFF` | ~3 MiB | Untouched; M2 loader preserves until MMU-off jump |
| **Unused / `boot_args` Low Vector Reserve** | `0x30000000 .. 0x30000FFF` | 4 KiB | Reserved at `physBase` (`0x80000000` VA -> `0x30000000` PA); zeroed cleanly |
| **Kernel Segments (Mach-O unpacked)** | `0x30001000 .. <end_kern_pa>` | Page-aligned (`4 KiB`) | Each `LC_SEGMENT` (`__TEXT`, `__DATA`, `__KLD`, `__LINKEDIT`, etc.) copied to `vmaddr - virtBase + physBase`, trailing `vmsize - filesize` zeroed (`end_kern` rounded to `4 KiB`) |
| **Apple Flattened Device Tree (`deviceTreeP`)** | `end_kern_pa .. +dt_len_aligned` | `4 KiB`-aligned after `end_kern` | Built in RAM by loader; **PA** stored in `boot_args.deviceTreeP`? **WAIT — SEE PIPELINE NOTE BELOW!** |
| **`boot_args` Struct (`r0` at handoff)** | After Apple DT, `4 KiB`-aligned | `4 KiB` (struct = `312` B) | Placed right after Apple DT so `[end_kern, topOfKernelData)` holds DT + `boot_args` (`arm_vm_init.c:286`)! |
| **`topOfKernelData` (10 XNU Boot Pages)** | `align_up(boot_args_end, 16 KiB)` .. `+0xA000` | **`40 KiB` (`10 * 4096` B), 16 KiB aligned!** | Zeroed or reserved directly after `boot_args`; `args.topOfKernelData = PA` (`arm_vm_init.c:139, 370-399`) |
| **Free Managed XNU DRAM (`avail_start..avail_end`)** | `(topOfKernelData + 0xA000) .. 0x4FFFFFFF` | ~500+ MiB (`512 MiB` minus kernel/DT/tables) | `pmap` structures + kernel heap |
| **Modem `shmem@50000000` (untouched)** | `0x50000000 .. 0x55BFFFFF` | 92 MiB | Left outside `memSize = 0x20000000` |
| **Framebuffer (`Video.v_baseAddr`)** | `0x57E05000 .. 0x57FFF3FF` | 2,073,600 B (`0x1FA400`) | Passed in `boot_args.Video`; mapped later via `ml_io_map` |
| **TrustZone Secure Area (untouched)** | `0x5F500000 .. 0x5FFFFFFF` | 11 MiB | Hardware TZASC protected |

> **IMPORTANT `boot_args.deviceTreeP` DETAIL (`start.s` vs `arm_init.c` vs `pe_init.c`):**
> `pe_init.c:293, 310` sets `PE_state.deviceTreeHead = boot_args_ptr->deviceTreeP;` and immediately calls `DTInit(PE_state.deviceTreeHead)` **while VM is already ON (`start.s` turned MMU ON before `arm_init` -> `PE_init_platform`)!** Look at `start.s:312-313`: `start.s` converts **`r0` (`boot_args *`)** from PA to VA (`r0 = r0 - physBase + virtBase`), and **does NOT relocate `args->deviceTreeP`**! That means **`boot_args.deviceTreeP` MUST hold the VIRTUAL address (`pa - physBase + virtBase`)** of the Apple Device Tree inside `[end_kern, phystokv(topOfKernelData))` (`arm_vm_init.c:286`)! Catching this before coding M2 saves an immediate Data Abort on `DTInit()`!

---

## 4. Delivery Check (`sboot.bin` Ramdisk Slot)

- **Confirmed `[FROM SOURCE]` in `mmcblk0boot0.img` (`sboot.bin`):**
  - `load_kernel` (`0x23e04bf0..0x23e04c2c`) checks `hdr + align2048(k_size) + align2048(r_size) <= 0x03DF7F00` (~`61.97 MiB`) AND specifically enforces **`r_size <= 0x01E00000` (`31,457,280` B = `30 MiB`)** at `0x23e04c28` (`Invalid RAMDISK LENGTH!`).
  - `0x23e04d7c..0x23e04d9c` copies `r_size` bytes verbatim from `0x20008800 + align2048(k_size)` to physical **`0x22000000`** without decompressing or requiring a cpio/gzip header (verified: M1 flashed a 90-byte non-cpio dummy blob `boot-m1.img` and S-Boot booted cleanly!).
  - Note **`BOOT` partition (`mmcblk0p10`) size is `13,631,488` B (`13.0 MiB`)**! So our actual payload + Mach-O kernel inside `boot.img` is bounded on flash by **`<= 13 MiB`** (`13,631,488` B partition limit), which is well inside S-Boot's `30 MiB` RAM window `[0x22000000, 0x23E00000)`.
  - If a future compressed/uncompressed XNU Mach-O exceeds ~12.8 MiB (so raw Mach-O + loader won't fit `13 MiB` `BOOT`), the loader can trivially decompress an **LZ4 / zlib-compressed Mach-O** placed in the ramdisk slot (`0x22000000`) directly into `[0x30001000+)`!
- **Plan Confirmed:** Kernel slot = **M2 bare-metal ELF loader (`0x20008000`)**; Ramdisk slot = **Mach-O kernel blob (`0x22000000`)** (`S-Boot` passes Linux FDT at `r2 = 0x21F00000`, so loader finds ramdisk either via fixed `0x22000000` + header size in DTB `chosen/linux,initrd-start`/`end` or inspecting `boot_img_hdr` at `0x20007800`). Look! Since S-Boot loaded `boot_img_hdr` at **`0x20007800`**, `*(uint32_t *)0x20007810` IS `ramdisk_size` directly! (Confirm on M1b/M2 by printing `[0x20007800..+0x28]`!)

---

## 5. M2 Loader Pipeline

1. **Startup & Safety (proven by M1 + M1b):**
   - Capture `r0..r2`, `CPSR`, `SCTLR`; relocate GOT + zero `.bss`; install `m1_vectors` (`VBAR`) and clear `SCTLR.A` (just like M1).
   - Init screen console (`0x57E05000`, `540x960`, `stride=2160`, `BGRA_8888`) + UART2 (`0x13820000`).
2. **Locate & Validate Mach-O Blob in Ramdisk Slot (`0x22000000`):**
   - Read size from `boot_img_hdr` at `0x20007800` (cross-checked against `/chosen/linux,initrd-start..end` in FDT at `r2`).
   - Verify `mach_header` magic **`0xFEEDFACE`** (`MH_MAGIC`, 32-bit LE), `cputype == 12` (`CPU_TYPE_ARM`), `filetype == 2` (`MH_EXECUTE`), `ncmds`/`sizeofcmds` within blob bounds.
3. **First Pass over Load Commands (`LC_SEGMENT = 0x1`, `LC_UNIXTHREAD = 0x5`):**
   - Compute `virtBase` (expected `0x80000000`, rounded down from lowest non-`__PAGEZERO` segment `vmaddr & ~0xFFF`, or fixed `0x80000000` so `LowExceptionVectors` page `0x30000000` is respected) and `max_vend` (`max(vmaddr + vmsize)`).
   - Extract `LC_UNIXTHREAD` (`flavor == 1` `ARM_THREAD_STATE`, `pc` at word index `15` in `arm_thread_state32_t`). Verify `entry_va` falls within `[virtBase, max_vend)`.
4. **Copy Segments & Zero BSS (`PA = VA - virtBase + physBase`):**
   - Verify every `LC_SEGMENT` (`fileoff + filesize <= blob_size`, `filesize <= vmsize`, target PA inside `[0x30000000, 0x50000000)`).
   - `memcpy(PA, blob + fileoff, filesize)`; `memset(PA + filesize, 0, vmsize - filesize)`.
   - Compute `end_kern_pa = align_up(max_vend - virtBase + physBase, 4096)`.
5. **Build Apple DeviceTree (`device_tree.h` format) at `dt_pa = end_kern_pa`:**
   - Serialized nodes (matching `pexpert/device_tree.h`):
     - `/` (`name="device-tree"`, `model="SM-J200G"`, `target-type="J2LTE"`, `compatible="SM-J200G\0ARM,Exynos3475\0"`)
     - `/chosen` (`debug-enabled=<1>`, `firmware-version="S-Boot_J200G"`, `memory-map` child)
     - `/cpus` -> `/cpus/cpu0` (`state="running"`, `timebase-frequency=<24000000>`, `clock-frequency=<1300000000>`, `bus-frequency`, `memory-frequency`, `peripheral-frequency`, `fixed-frequency`, `cpu-id=<0>`, `reg=<0>`)
     - `/defaults` (empty or non-overlapping MMIO properties — required by `pmap.c:2723` `assert`!)
     - `/arm-io` (`name="arm-io"`, `device_type="exynos3475-io"`, `ranges=<0 0x10000000 0x10000000>`):
       - `/arm-io/aic` (`interrupt-controller="master"`, `reg=<0x00C01000 0x1000 0x00C02000 0x1000>`)
       - `/arm-io/timer` (`device_type="timer"`, `reg=<0x000B0000 0x800>`, `clock-frequency=<26000000>`)
       - `/arm-io/uart2` (`name="uart2"`, `boot-console=<>`, `reg=<0x03820000 0x100>`)
6. **Build `boot_args` (`boot.h:45-59`) at `ba_pa = align_up(dt_pa + dt_len, 4096)`:**
   - `Revision = kBootArgsRevision2 (2)`, `Version = kBootArgsVersion2 (2)` (or matching XNU check)
   - `virtBase = 0x80000000`, `physBase = 0x30000000`, `memSize = 0x20000000` (512 MiB), `memSizeActual = 0x20000000`
   - `topOfKernelData = align_up(ba_pa + sizeof(boot_args), 16384)` (16 KiB aligned; reserve `40 KiB` = 10 pages cleanly zeroed `[topOfKernelData, topOfKernelData + 0xA000)`)
   - `Video = { .v_baseAddr = 0x57E05000, .v_display = 1, .v_rowBytes = 2160, .v_width = 540, .v_height = 960, .v_depth = 32 }`
   - `machineType = r1_entry (0x1F45)` (or Exynos3475 ID), `deviceTreeP = (void *)(dt_pa - physBase + virtBase)` (**VIRTUAL ADDRESS!**), `deviceTreeLength = dt_len`, `CommandLine = "debug=0x14e serial=3 -v rd=md0"` (<=255 chars), `bootFlags = 0`.
7. **Handoff via M1b-Verified MMU-Off Sequence:**
   - Run the proven M1b teardown (`DCCISW` clean+invalidate L1 D-cache by set/way -> `dsb sy` -> clear `SCTLR.M/C` (and `I`/`Z` per M1b recommendation) -> `isb` -> `ICIALLU` + `BPIALL` + `TLBIALL` -> `dsb sy; isb`).
   - Print `"HANDOFF -> <phys_entry>"` onto framebuffer/UART2, set `r0 = ba_pa` (physical!), `r1 = 0`, `bx phys_entry`!

---

## 6. Host Test Plan (`PC Only, No Phone Needed`)

1. **Apple `device_tree.c` Verification Harness:**
   - Compile Apple's actual `xnu-4570.71.2/pexpert/gen/device_tree.c` in a standalone Linux/WSL host C binary (`test_apple_dt`) with minimal stubs (`kalloc`/`kfree` -> `malloc`/`free`, `panic` -> `abort`, `os_add3_overflow` builtin).
   - Feed our loader's `build_apple_dt()` buffer to **`DTInit()`**, then execute the **exact lookups XNU uses**:
     - `DTFindEntry("name", "device-tree", ...)` -> read `"target-type"`, `"model"`
     - `DTLookupEntry(NULL, "/cpus", ...)` + `DTIterateEntries` -> check `"state" == "running"`, `"timebase-frequency"`, `"clock-frequency"`
     - `DTLookupEntry(NULL, "/defaults", ...)`
     - `DTLookupEntry(NULL, "/chosen", ...)` -> check `"debug-enabled"`, `"firmware-version"`
     - `DTFindEntry("name", "arm-io", ...)`, `"interrupt-controller"="master"`, `"device_type"="timer"`, `"boot-console"`
     - Full recursive `DTIterateEntries` + `DTIterateProperties` walk to prove zero overflows or corrupted lengths!
2. **Mach-O Parser Unit Test:**
   - Feed the `armv7` freestanding Mach-O stub already linked in the build spike with `~/j2-xnu-tools/bin/arm-apple-darwin11-ld` (`ld64-957.1`) into the M2 loader's Mach-O parser on host (`test_m2_macho`), verifying `virtBase`, `LC_SEGMENT` copy spans into a mock RAM buffer, BSS zeroing, and extracted `LC_UNIXTHREAD` PC (`0x80000fe4` or planned stub entry).
3. **QEMU Cortex-A7 Integration Test:**
   - Run M2 loader + M2 test kernel Mach-O inside `qemu-system-arm -M virt -cpu cortex-a7` (with MMU initially enabled via tiny setup shim so it mirrors S-Boot!) and verify the M2 test kernel receives `MMU=0`, `r0 == ba_pa`, parses `boot_args`, and prints `"reached kernel"` on QEMU serial + memory framebuffer!

---

## 7. M2 Test Kernel Stub Design (`"reached kernel"`)

A tiny hand-written, position-independent `armv7` Mach-O linked with `clang-18` + `~/j2-xnu-tools/bin/arm-apple-darwin11-ld`:
- **Link layout:** `-arch armv7 -static -e __start -pagezero_size 0x0 -segaddr __TEXT 0x80001000` (mapped to PA `0x30001000` by loader with `virtBase = 0x80000000, physBase = 0x30000000`).
- **Entry (`__start`):**
  1. Immediately verifies MMU state (`mrc p15, 0, r4, c1, c0, 0` — expects `SCTLR.M == 0, C == 0`), captures `r0` (`boot_args *`), `pc`, `sp`, `cpsr`, sets up its own tiny stack inside `.bss`.
  2. Reads `boot_args` fields (`Revision`, `Version`, `virtBase`, `physBase`, `memSize`, `topOfKernelData`, `deviceTreeP`, `deviceTreeLength`, `Video.{v_baseAddr, v_rowBytes, v_width, v_height, v_depth}`, `CommandLine`), computes the **physical address of `deviceTreeP`** (`(uint32_t)ba->deviceTreeP - ba->virtBase + ba->physBase`) and checks its root `{nProperties, nChildren}` header.
  3. Initializes a fresh console directly on **`ba->Video.v_baseAddr` (`0x57E05000`)** with **`ba->Video.v_rowBytes` (`2160`)**, draws a distinct Stage Banner (`"M2 REACHED KERNEL"` in bright green/cyan), prints every `boot_args` field + `SCTLR` + first DT node props onto both framebuffer and UART2, then halts in `wfe`.
- **Why this catches bugs early:** Any wrong endianness, wrong `boot_args` offset, bad segment relocation, un-zeroed BSS, active D-cache coherency miss after MMU-off, or broken `deviceTreeP` VA math becomes immediately visible on screen before building a single line of full XNU.

---

## 8. Ranked Open Questions & Next Experiments

| Rank | Open Question / Risky Assumption | Impact | Phone Experiment That Answers It |
|---|---|---|---|
| **1 (PASSED)** | `boot-m1b.img` (`[VERIFIED]`): all 10 markers, `TTBR0 MAP` across 4096 entries, `MMU OFF OK SCTLR=00C50878` (`M=0 C=0 I=0 Z=1` RAO/WI on Cortex-A7). | Unblocks M2 loader -> XNU `_start` MMU-off handoff | **Complete** (`media_1796560118674_6795a6c7.mp4`) |
| **2 (PASSED)** | Full `0x240FC000` `TTBR0` dump (`[VERIFIED]`): `[0x30000000, 0x50000000)` is `1:1` `T0C1B0X0` (WT) with zero holes/faults; `200-23D` is SO; `23E-24E` & `580-5EF` are WB-WA. | Confirms clean `[0x30000000, 0x50000000)` XNU RAM | **Complete** |
| **3 (PASSED)** | `FAULT_TEST=2` (`boot-m1-fault-dabt.img`): **`[VERIFIED]`** on phone (`media_1796557544089_c6b5a82f.mp4`) -> `LR=2000A634`, `DFSR=00000005`, `DFAR=F0000000`, `SPSR=600001D3`, `SP_E=20010E88`. | Proven panic path before M1b/M2 | Complete (`-undef`/`-pabt` skipped per plan) |
| **4 (PASSED — Fallback `0x22000000`)** | S-Boot ramdisk delivery (`boot-m2a.img` **`[VERIFIED]`** via `media_1796579792364_b79cc2b5.mp4`): `RD rc=1 addr=22000000 sz=400000`, `MACHO rc=0 seg=3`, `ENT VA=8000127C PA=3000127C`, `=== M2 REACHED KERNEL ===`, `PC=3000127C`, `SCTLR=00C50878`, `R0=30007000`, `root=4/4`, `KERNEL OK`). | Note: `0x20007800` did not hold `"ANDROID!"` magic at handoff (`rc=1`), so M3 must compute Mach-O span from `0x22000000` load commands (`> 4 MiB`) or FDT `linux,initrd-*` instead of a fixed `0x400000` fallback cap! | **Complete** (`boot-m2a.img`) |
| **5** | Are CPU0's UART2 clocks (`0x13820000`) and MCT/GICv2 reachable without Linux clock-driver re-init after MMU off? | Affects M3 XNU serial output & early timer ticks (`MCT` test probe in M2 or early M3) | **M2/early-M3 read-only MMIO probe** of `GICD_TYPER` (`0x10C01004`), `MCT` counter (`0x100B0100`), `UART2` |
| **6** | Which Exynos 3475 `/reserved-memory` & ION/CMA allocations matter dynamically vs Linux-only? | Low risk for M2 (`[0x30000000, 0x50000000)` avoids `shmem`), medium risk for M3+ drivers | **TWRP `/proc/iomem` read** + **`M1b` `/reserved-memory` fix** |
| **7** | Does `osfmk/arm/cpu.c:562` (`ml_vtophys(gPhysBase)`) + `pe_init.c` `check_for_panic_log` fail when `gPhysBase != gVirtBase` (`0x30000000`)? | Would panic during `M3` `cpu_init()` if unpatched | **Code inspection already caught it (`FROM SOURCE`);** fix in M3 patchset before M4 boot |

---

## 9. M2a Hardware Verification Results (`boot-m2a.img`, 2026-12-06)

- **`[VERIFIED]` Frames (`media_1796579792364_b79cc2b5.mp4`, `mid_text_zoom.png` @ 5.60 s, `final_best_text_zoom.png` @ 7.10 s):**
  - M2 loader loaded cleanly at `PC=20008000`, unpacked 3 Mach-O segments to `0x30001000..0x30006000` (`VA=80001000..80006000`), serialized the `1,628`-byte Apple DeviceTree at `PA=30006000` (`VA=80006000`, `root=4/4`), built `boot_args` at `BA=30007000` + `TOP=30008000`, disabled MMU & caches, drew Ruby-Pink Marker #10, and executed `m2-stub.macho` at **`PC=3000127C` (`SCTLR=00C50878`, `M=0 C=0 I=0 Z=1`, `CPSR=600001D3`)**.
  - All 13 lines of stub output (`=== M2 REACHED KERNEL ===`, `R0=30007000 REV=2 VER=2`, `virtBase=80000000 physBase=30000000`, `memSize=20000000 Actual=20000000`, `topKern=30008000 mach=00001F45`, `dtP(VA)=80006000 dtLen=1628`, `dtP(PA)=30006000 root=4/4`, `FB base=57E05000 disp=1`, `FB 540x960 rb=2160 bpp=32`, `CMD: debug=0x14e serial=3 -v rd=md0`, `FLAGS=00000000 KERNEL OK`) match [m2_main.c](../src/m2/m2_main.c) and [m2_stub_main.c](../src/m2/stub/m2_stub_main.c) 100%.
  - **Key loader discovery:** `RD rc=1 addr=22000000 sz=400000` proves `"ANDROID!"` magic is no longer present at `0x20007800` at kernel entry, while S-Boot's ramdisk copy at `0x22000000` is intact. M3 must compute Mach-O length directly from `0x22000000` load commands (`>= fileoff+filesize` across segments) or read FDT `linux,initrd-end` instead of relying on the `4 MiB` fallback bound.
