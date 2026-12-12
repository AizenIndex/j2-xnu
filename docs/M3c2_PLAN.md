# M3c.2 Source Preparation Plan (Clean-Room Exynos 3475 MCT + GIC-400)

Status: **PC source-prep draft ONLY — no M3c.2 code modified or built yet.**  
Target: `src/xnu-4570.71.2` (`ARM_BOARD_CONFIG_EXYNOS3475`, Samsung SM-J200G).  
Baseline: Standing decision `A1` in [ROUTE-DECISION.md](ROUTE-DECISION.md) (stay on `xnu-4570.71.2`; zero code copied from `kOtusin/xnu-j1xlte` or `uniloader`).

---

## 1. Exact `xnu-4570.71.2` Call Chains

### A. First `mach_absolute_time()` / Timebase Requirement After `IOPlatformExpert::start` Begins
1. **[CONFIRMED]** `IOPlatformExpert::start(IOService * provider)` (`iokit/Kernel/IOPlatformExpert.cpp:116`) runs:
   - `super::start(provider)` (`IOService::start`, line `123`)
   - Interrupt controller dictionary setup (`gIOInterruptControllers`, `gPlatformInterruptControllerName = "IOPlatformInterruptController"`, lines `145..153`)
   - `setPlatform(this); gIOPlatform = this;` (lines `160..161`)
   - `PMInstantiatePowerDomains()` (line `164` -> `460..465`), which calls `IOPMrootDomain::start(this)` (`iokit/Kernel/IOPMrootDomain.cpp:1110`):
     - `initializeBootSessionUUID()` (`IOPMrootDomain.cpp:1242` -> `3356`) -> `uuid_generate()` (`libkern/uuid/uuid.c:117`) -> `uuid_generate_random()` (`uuid.c:86`) -> `read_random()` (`osfmk/prng/random.c:579`). If `prng_ccdrbg_factory == NULL` (`random.c:522`), `prng_infop()` enters `assert_wait_timeout((event_t)&prng_ccdrbg_factory, TRUE, 10, NSEC_PER_USEC)` + `thread_block()`, invoking `clock_absolutetime_interval_to_deadline()` and `timer_queue_assign()` (`osfmk/arm/arm_timer.c:206`). Otherwise `EntropyData` / `erandom` completes `ccdrbg_generate()` without waiting.
     - `PMinit()` (`IOPMrootDomain.cpp:1284` -> `iokit/Kernel/IOServicePM.cpp:338`): allocates `gIOPMWorkLoop = IOWorkLoop::workLoop()` (which starts a kernel workloop thread) and `IOPMRequestQueue` / `IOPMWorkQueue` / `IOPMCompletionQueue`.
     - `registerPowerDriver(...)` (`IOPMrootDomain.cpp:1306`) and `changePowerStateToPriv(ON_STATE)` (`1308` -> `IOServicePM.cpp:2326` -> `requestPowerState(...)` -> `submitPMRequest()`), queueing power transitions onto `gIOPMWorkLoop`, whose PM helpers record `clock_get_uptime(...)` (`IOServicePM.cpp:3145`, calling `mach_absolute_time()`).
   - `IODTPlatformExpert::configure(provider)` (`IOPlatformExpert.cpp:184` -> `1332` -> `processTopLevel()` at `1400` -> `createNubs(cpus)` at `1431` / `createNubs(root)` at `1438` -> `nub->registerService()` at `1382`): each nub invokes `IOService::startMatching()` -> `_IOServiceJob::startJob(this, kMatchNubJob, options)` (`iokit/Kernel/IOService.cpp:868`), scheduling kernel matching threads.
2. **[CONFIRMED]** **Why a frozen timebase hangs delays and timers:**  
   - In `osfmk/arm/proc_reg.h:113`, `ARMA7` defines `#define __ARM_TIME_TIMEBASE_ONLY__ 1` (while `__ARM_TIME__` is undefined).
   - Consequently, `ml_get_timebase()` (`osfmk/arm/machine_routines_asm.s:967..980`) reads CP15 `CNTPCT` (`mrrc p15, 0, ..., c14`). On SM-J200G non-secure S-Boot, `CNTFREQ = 0` and `CNTPCT` stays `0` (`FQ=0, T=0`).
   - Every busy-wait loop (`delay_for_interval()` -> `clock_delay_until()` in `osfmk/kern/clock.c:1451, 1509` -> `machine_delay_until()` in `osfmk/arm/rtclock.c:482..503`) spins on `do { now = mach_absolute_time(); } while (now < deadline);`, and `mach_absolute_time()` (`osfmk/arm/rtclock.c:162`) returns a constant `0`, hanging forever whenever any positive deadline spin or wait runs.
   - Any timed sleep (`assert_wait_timeout` / `thread_call_enter_delayed`) likewise never expires because `timer_resync_deadlines()` -> `setPop()` (`osfmk/arm/arm_timer.c:160, 190`) calls `ml_set_decrementer()`, which uses `tbd_funcs` (currently left NULL/generic because `pe_arm_init_timer()` in `pexpert/arm/pe_identify_machine.c:663` returns `0` for `exynos3475-io`).

### B. First Platform Interrupt Enable (`spllo` / GIC / `J2PE`)
1. **[CONFIRMED]** Early platform mapping happens before IOKit starts:
   - `arm_init()` (`osfmk/arm/arm_init.c:414`) -> `PE_init_platform(TRUE, &BootCpuData)` (`pexpert/arm/pe_init.c:313`) -> `pe_arm_init_interrupts(args)` (`pexpert/arm/pe_identify_machine.c:567`).
   - `pe_arm_map_interrupt_controller()` (`pe_identify_machine.c:527..564`) **already finds and maps** our DT nodes ([m2_apple_dt.c](../src/m2/m2_apple_dt.c)):
     - `/arm-io/aic` (`interrupt-controller = "master"`, `reg` offset `0x00C01000` -> PA `0x10C01000`) -> `gPicBase`
     - `/arm-io/timer` (`device_type = "timer"`, `reg` offset `0x000B0000` -> PA `0x100B0000`) -> `gTimerBase`
   - `pe_arm_init_timer(args)` (`pe_identify_machine.c:582..669`) hits `return 0;` at line `663` for `"exynos3475-io"`, skipping `ml_init_timebase()` (`666`).
2. **[CONFIRMED]** **Exact `spllo()` enable point:**
   - `kernel_bootstrap_thread()` (`osfmk/kern/startup.c:551..566`) runs `PE_init_iokit()` (`551`) under `assert(ml_get_interrupts_enabled() == FALSE)` (`554`), sets `early_boot_complete = TRUE;` (`560`), and calls **`(void) spllo();`** at line `566`, clearing CPSR `I` for the first time.
   - `PE_init_iokit()` -> `StartIOKit()` (`iokit/Kernel/IOStartIOKit.cpp:167`) calls `rootNub->registerService()`, which is asynchronous (`startMatching`, `sync=false`, spawning `_IOServiceJob`), so `J2PE::start` and `IOPMrootDomain` / workloop threads interleave directly with `spllo()` and thread scheduling.
3. **[CONFIRMED]** **IRQ dispatch path & what `J2PE` + interrupt controller must provide:**
   - CPU IRQs vector to `Lexc_irq_vector` -> `fleh_irq` -> `fleh_irq_handler` (`osfmk/arm/locore.s:183..187, 1459, 1587..1592`), which loads `cpu_data_ptr->{interrupt_target, interrupt_refCon, interrupt_nub, interrupt_source}` and calls `blx interrupt_handler`.
   - `ml_install_interrupt_handler()` (`osfmk/arm/machine_routines.c:388`) populates those per-CPU fields and sets `cpu_data_ptr->interrupts_enabled = TRUE` (`407`). Currently nothing on `EXYNOS3475` calls `ml_install_interrupt_handler()`.
   - In IOKit (`iokit/Kernel/IOCPU.cpp:785..844` and `IOPlatformExpert.cpp:357`), a platform interrupt controller (`IOInterruptController` / `IOCPUInterruptController` subclass) must:
     1. Register with `getPlatform()->registerInterruptController(gPlatformInterruptControllerName, controller)`.
     2. Install its primary handler via `ml_install_interrupt_handler(nub, source, target, handler, refCon)` before interrupts rely on GIC delivery.
     3. Expose DT nub interrupt properties (`interrupt-controller`, `#interrupt-cells` / specifiers) or dispatch GIC-400 `GICC_IAR` (`INTID 134` -> MCT comparator `0` `rtclock_intr()` + `GICC_EOIR` end-of-interrupt).
     4. Ultimately support `IOCPU` / `ml_init_max_cpus()` so `commpage_cpus()` (`ml_get_max_cpus()`) does not block after `vm_commpage_init()` (`osfmk/kern/startup.c:583`).

---

## 2. Clean-Room M3c.2 Source Plan (Draft — Do Not Build Yet)

### Hardware Constants (from repo DT & Exynos 3475 hardware specs)
- **MCT (`Exynos Multi-Core Timer`):** base PA `0x100B0000` (mapped VA `gTimerBase` via `/arm-io/timer`), clock `26 MHz` (`26,000,000 Hz`).
  - Global counter: `G_CNT_L` (`+0x100`), `G_CNT_U` (`+0x104`), `G_CNT_WSTAT` (`+0x110`).
  - Global comparator 0: `G_COMP0_L` (`+0x200`), `G_COMP0_U` (`+0x204`), `G_COMP0_ADD_INCR` (`+0x208`), `G_TCON` (`+0x240`, bit 8 `COMP0_ENABLE`, bit 1 `COMP0_AUTO_INC`, bit 0 `TIMER_ENABLE`), `G_INT_CSTAT` (`+0x244`), `G_INT_ENB` (`+0x248`), `G_WSTAT` (`+0x24C`, wait for write-ack bit).
  - Global comparator 0 IRQ: **SPI 102 -> GIC INTID 134** (`32 + 102`).
- **GIC-400:**
  - Distributor (`GICD_*`): PA `0x10C01000` (mapped in `gPicBase + 0x0000` if `/arm-io/aic` range covers `0x10C01000..0x10C02FFF`; note `pe_arm_map_interrupt_controller()` currently maps `*reg_prop`, `*(reg_prop+1)` which is only `0x1000` at `0x10C01000` — **`pe_arm_map_interrupt_controller()` or GIC driver must also map `0x10C02000` CPU interface (`GICC_*`)**, either via DT `reg[2..3]` or a `0x2000`-byte mapping / separate `ml_io_map(0x10C02000, 0x1000)`).
  - CPU Interface (`GICC_*`): PA `0x10C02000` (`GICC_CTLR`, `GICC_PMR`, `GICC_IAR`, `GICC_EOIR`).

### Planned Files to Modify / Add
1. `src/xnu-4570.71.2/pexpert/pexpert/arm/Exynos3475.h`:
   - Define clean-room MCT register offsets (`0x100..0x24C`) and GIC-400 (`GICD_*`, `GICC_*`, `INTID 134` = `SPI 102`) constants + VA accessors using `gTimerBase` / `gPicBase` / `gGicCpuBase`.
2. `src/xnu-4570.71.2/osfmk/arm/proc_reg.h` + `osfmk/arm/machine_routines_asm.s` (or `osfmk/arm/machine_routines.c`):
   - Under `ARM_BOARD_CONFIG_EXYNOS3475`: override CP15 `CNTPCT` read inside `ml_get_timebase()` with an Exynos MCT 64-bit `G_CNT_U` / `G_CNT_L` / `G_CNT_U` coherent read from `gTimerBase + 0x100`/`0x104` (falling back safely to `0` if `gTimerBase == 0` prior to `ml_io_map`).
3. `src/xnu-4570.71.2/pexpert/arm/pe_identify_machine.c`:
   - In `pe_arm_map_interrupt_controller()`: map both `reg[0..1]` (`GICD` at `0x10C01000`) and `reg[2..3]` (`GICC` at `0x10C02000`) from `/arm-io/aic`, and adjust `/cpus/cpu0` / `timebase-frequency` vs `clock-frequency` check (`26,000,000 Hz` for MCT `tclk` / DT `timer` node).
   - In `pe_arm_init_timer()`: add `#if defined(ARM_BOARD_CLASS_EXYNOS3475)` branch for `"exynos3475-io"`: start MCT global counter (`G_TCON` start + `G_WSTAT` poll bounded), configure comparator 0 (`G_COMP0_ADD_INCR`, `G_INT_ENB`), initialize `tbd_ops_t` (`exynos3475_get_decrementer` / `exynos3475_set_decrementer` programming `G_COMP0_L`/`U` relative to `G_CNT`), and call `ml_init_timebase(args, &exynos3475_funcs, eoi_addr, eoi_value)`.
4. `src/xnu-4570.71.2/iokit/Kernel/IOPlatformExpert.cpp` (and/or `iokit/Kernel/Exynos3475Interrupts.cpp` + `iokit/KernelConfigTables.cpp`):
   - Add a clean-room `Exynos3475GIC` (`IOInterruptController` / `IOCPUInterruptController`) + `Exynos3475CPU` (`IOCPU`) matched from `J2PE` / DT (`/arm-io/aic`, `/cpus/cpu0`):
     - Initialize `GICD_CTLR`, enable `INTID 134` (targeted to CPU 0, group 0 / non-secure IRQ), set `GICC_PMR = 0xF0` and `GICC_CTLR = 1`.
     - Install top-level IRQ handler via `ml_install_interrupt_handler(...)`; on `INTID 134` ack (`GICC_IAR`), clear MCT `G_INT_CSTAT`, call `rtclock_intr(user_mode)`, and write `GICC_EOIR` (`134`), handling spurious `>= 1020`.
     - Register CPU0 and call `ml_init_max_cpus()` cleanly.
5. `src/m2/m2_apple_dt.c` (only if `timebase-frequency` in `/cpus/cpu0` is aligned from `24000000` to `26000000` to match the 26 MHz MCT).

### Negative Test (Must Restore the Current Hang)
- Guard the `exynos3475-io` MCT/GIC init under an explicit flag or stub out MCT `G_TCON` enable / `INTID 134` distributor enable (`M3C2_DISABLE_MCT_GIC=1`), rebuild `kernel` without touching `J2PE` matching:
  - Must STILL pass `J2PE: probe matched` and `J2PE: start begin` (no `N41AP` panic, `0` Data/Prefetch aborts), and **restore the exact silent hang inside `J2PE::start`**.
  - Additionally verify in QEMU `-M virt`: disabling MCT/GIC on real DT keeps `J2PE` matching intact cleanly without aborting. (Note: QEMU `-M virt` uses ARM Generic Timer + GIC at `0x08000000`, whereas SM-J200G uses MCT `0x100B0000` + GIC `0x10C01000`, so `M3c.2` must also verify QEMU with a compile/runtime DT fallback or explicit QEMU vs hardware target.)

---

## 3. Three-Way Prediction (`M3c.1b` `J2PE-TRACE:` -> `M3c.2` Outcome)

When `boot-m3c1b.img` boots on SM-J200G, `J2PE-TRACE:` will isolate whether the silent hang inside `J2PE::start` (`M3c.1`) is caused by a frozen timebase alone, missing interrupts/timer ticks alone, or both:

| Hang Cause | Expected Last `M3c.1b` `J2PE-TRACE:` Signature on Phone | Root Mechanism | Does `M3c.2` (MCT `0x100B0000` 26 MHz + GIC-400 `0x10C01000/2000` + `INTID 134`) Fix It? |
|---|---|---|---|
| **Case 1: Timebase-only** (`CNTPCT == 0` spin) | Stops inside **`>machine_delay_until`**, **`>IODelay(...)`**, **`>IOPause(...)`**, or **`>IOSleep(...)`** (never reaches its matching `<...` line) without waiting on an async IOKit event. | `delay_for_interval()` -> `machine_delay_until()` (`osfmk/arm/rtclock.c:492..503`) loops `while (now < deadline)` reading `CNTPCT` == `0`. | **YES.** Routing `ml_get_timebase()` to MCT `G_CNT` (`0x100B0100`/`0x104` ticking at `26 MHz`) makes `mach_absolute_time()` advance monotonically, breaking all spin-wait loops. |
| **Case 2: Interrupt-only** (missing timer/thread wakeup) | Enters **`>IOPMrootDomain::start`** (`>changePowerStateToPriv`, **`>read_random`**, or **`>waitQuiet`**), **`>regSvc(...)`**, or completes past `>IOPMrootDomain::start` into `>createNubs` and stops waiting on a lock/event/`assert_wait_timeout` / matching thread wakeup (or hits a spurious unserviced IRQ with `interrupt_handler == NULL` inside `spllo()`/`fleh_irq_handler`). | Either a blocked thread waits on `timer_intr` (`rtclock_intr`) / `gIOPMWorkLoop` preemption (`spllo()` + timer tick), or `spllo()` takes an unacknowledged IRQ through a NULL `interrupt_handler`. | **YES.** GIC-400 + MCT comp 0 (`SPI 102` -> `INTID 134` -> `rtclock_intr()`) + `ml_install_interrupt_handler()` provides valid IRQ dispatch, timer pop wakeups, and preemptive scheduling across IOKit workloops. |
| **Case 3: Both timebase and interrupt** | Stops at **`>IOSleep` / `>waitQuiet` / `>read_random` timeout / `>IOPMrootDomain::start` (`>changePowerStateToPriv` / `<createNubs`)**: non-spin waits stall on missing `rtclock_intr()` AND scheduler/delay math (`rtclock_init` / `timer_resync_deadlines` / `machine_delay_until`) breaks when `mach_absolute_time()` stays `0` (`abstime <= deadline` never triggers). | Scheduler deadline comparison `abstime >= rtcPop` and `setPop()` require a monotonically ticking `mach_absolute_time()` **and** `INTID 134` IRQ delivery to call `rtclock_intr()` -> `timer_intr()`. | **YES.** `M3c.2` enables **both** the `26 MHz` MCT `G_CNT` timebase (`ml_get_timebase`) **and** GIC-400 `INTID 134` comparator-0 interrupts (`ml_init_timebase` + `ml_install_interrupt_handler` + `rtclock_intr`), resolving both dependencies together. *(Wait: if the hang turns out to be post-`J2PE::start` in `ml_get_max_cpus()`, `M3c.1b` will print `J2PE: start end` and `M3c.2` must also include minimal `IOCPU` / `ml_init_max_cpus()`.)* |
