# `M3c.1` Hardware Boot Decode Report (`M3c1-decode`)

**Date:** 2026-12-12  
**Tag:** `M3c1-decode` (partial milestone decode; **not** `M3c1-pass`)  
**Flashed image:** `build/boot-m3c1.img` (`8,851,456` B, SHA-256 `32a75ee4d8f1592d8f1b2642a1f2082ae29336af21de5dd0b8946007e79b8f75`)  
**Video decoded:** `LMC_20261211_231630033.mp4` (`1080x1920`, `30.000 fps`, `963` frames, `32.10 s`)

---

## 1. Host Shell & Verified Flash Transcript

- **[CONFIRMED] Environment:** Commands ran directly on the **Windows host** (`PowerShell`, `<repo>/`) — **not** inside a sandbox — connected over host USB `adb` to SM-J200G (`<DEVICE_SERIAL>`) in TWRP recovery:
```text
List of devices attached
<DEVICE_SERIAL>        recovery
/boot           emmc            /dev/block/platform/13540000.dwmmc0/by-name/BOOT
lrwxrwxrwx    1 root     root            21 Jan  5 12:06 /dev/block/platform/13540000.dwmmc0/by-name/BOOT -> /dev/block/mmcblk0p10
13631488
6f480ebe1b4e05d4adc65d40f9f0c385d4fb6c13e984758ec7f9baae474c1f26  /dev/block/mmcblk0p10

build/boot-m3c1.img: 1 file pushed, 0 skipped. 5.9 MB/s (8851456 bytes in 1.432s)
32a75ee4d8f1592d8f1b2642a1f2082ae29336af21de5dd0b8946007e79b8f75  /tmp/boot-m3c1.img
2161+0 records in
2161+0 records out
8851456 bytes (8.4MB) copied, 3.492217 seconds, 2.4MB/s
32a75ee4d8f1592d8f1b2642a1f2082ae29336af21de5dd0b8946007e79b8f75  -
3ef974a922afbdd7ec1b1e39871758b46a687ca0e5a68b0a78ddfa4ccd6b8870  /dev/block/mmcblk0p10
3328+0 records in
3328+0 records out
13631488 bytes (13.0MB) copied, 0.140033 seconds, 92.8MB/s
/tmp/BOOT_m3c1_readback.img: 1 file pulled, 0 skipped. 5.8 MB/s (13631488 bytes in 2.247s)
THREE-WAY VERIFY PASS
prefix: 32a75ee4d8f1592d8f1b2642a1f2082ae29336af21de5dd0b8946007e79b8f75
full: 3ef974a922afbdd7ec1b1e39871758b46a687ca0e5a68b0a78ddfa4ccd6b8870
tail len: 4780032 tail sha256: cfc3e2ec64d7fa5b43437619bf946d896debd6aaf86ed541711515ba9d2c83d0 matches M3b4 tail: True
```

---

## 2. Frame-by-Frame Bars & Screen State

- **[CONFIRMED] `0.00s..8.13s`:** Dark pre-loader / S-Boot initialization.
- **[CONFIRMED] `8.20s..14.33s`:** Loader UI (`M3a LOADER W=540 H=960 S=2160`, `SEG 0..4` copy & CRC `MATCH`).
- **[CONFIRMED] `14.37s..17.50s`:** Cleared top (`y=0..763`), `JUMP` box top-left, loader status block at bottom (`M3b JUMP -> PA=3018E084`, `WDT DISABLED->00008000`, `FQ=0 T=00000000->00000000`, `PAUSE ~3s BEFORE JUMP...`, `JUMPING NOW`).
- **[CONFIRMED] `17.53s..32.07s` (XNU running -> settled):**
  - Milestone bars (`y=100..409`): **all 7 lit** (`Violet` `100..159`, `Coral` `200..259`, `Royal Blue` `270..289`, `Gold Yellow` `300..319`, `Hot Pink` `330..349`, `Turquoise` `360..379`, `Bright Mint` `390..409`).
  - Exception strip (`y=420..469`: Orchid, Crimson, Chartreuse, Sky Blue): **all dark**.
  - Binary cells (`y=485..539`): **all dark (`0` cells lit)**.

---

## 3. Complete Console Transcript (Including Scrolled-Off Top Lines)

Captured across burst frames `17.57s`, `17.60s`, `17.63s`, `17.70s`, and settled `17.83s..32.07s`:
```text
M3b.4 console up
pe_arm_init_interrupts: args: 0x8070a000
pe_arm_map_interrupt_controller: soc_phys: 0x10000000
pe_arm_map_interrupt_controller: found interrupt-controller
pe_arm_map_interrupt_controller: gPicBase: 0xc02d1000
pe_arm_map_interrupt_controller: found timer
pe_arm_map_interrupt_controller: gTimerBase: 0xc02d2000
pe_arm_init_debug: failed to find cpu-debug-interface
Darwin Kernel Version 17.7.0: Thu Jan  1 00:00:00 UTC 1970; j2-ios-port:~/DEVELOPMENT_ARM_EXYNOS3475
vm_page_bootstrap: 127193 free pages and 3879 wired pages
zone leak detection disabled
zalloc: allocating memory for zone names buffer
"vm_compressor_mode" is 0
oslog_init completed
Telemetry: Sampling all tasks once per 1 second
Scheduler: Default of multiq
Setting scheduler priority decay band limit 18
multiq scheduler config: deep-drain 0, ceiling 47, depth limit 4, band limit 127, sanity check 0
standard timeslicing quantum is 10000 us
standard background quantum is 2500 us
WQ[wql_init]: init linktable with max:262144 elements (8388608 bytes)
WQ[wqp_init]: init prepost table with max:262144 elements (8388608 bytes)
mig_table_max_displ = 16
debug_log_init: Error!! gPanicBase is still not initialized
ATM subsystem is initialized
BANK subsystem is initialized
IPC_PTHREAD_PRIORITY subsystem is initialized
debug_log_init: Error!! gPanicBase is still not initialized
kdp_core zlib memory 0x7000
Registered coredump handler for kernel
Serial requested, consistent debug disabled or debug boot arg not present, configuring debugging over serial
Initializing serial KDP
iBoot version: S-Boot_J200G
J2PE: probe matched (score=10000)
J2PE: start begin
_
```

- **4. `J2PE:` lines (`[CONFIRMED]`):** `"J2PE: probe matched (score=10000)"` and `"J2PE: start begin"` appeared verbatim; **`"J2PE: start end"` did NOT appear.**
- **5. Last readable line (`[CONFIRMED]`):** `J2PE: start begin` (steady `_` cursor below it through `32.07s`).
- **6. `N41AP` panic (`[CONFIRMED]`):** **No** (matched `J2PE` instead of `IOPanicPlatform`).
- **7. Lit binary cells (`[CONFIRMED]`):** **None** (`0` exceptions).

---

## 4. Classification & Root-Cause Hypothesis

- **[CONFIRMED] Verdict: Silent hang inside `J2PE::start` -> `super::start(provider)` (`IOPlatformExpert::start`)**; **not** an `N41AP` regression and **not** a panic/abort. Patch `0020` preserved early `kprintf` lines cleanly on hardware (`Scheduler` .. `Initializing serial KDP`).
- **[HYPOTHESIS]** Because identical `m3c1.macho` + `AppleDT` printed `J2PE: start end` on QEMU (`CNTPCT != 0`), hardware stalling inside `IOPlatformExpert::start()` (`iokit/Kernel/IOPlatformExpert.cpp:106-171`) when `FQ=0, T=0` points to a call inside `PMInstantiatePowerDomains()` (`IOPMrootDomain::start()`) or `IODTPlatformExpert::configure()` (`processTopLevel()` -> `createNubs()`) blocking on dead timebase/uninitialized interrupts before `spllo()`. `M3c.1b` instrumentation (`J2PE-TRACE:`) will pinpoint the exact call before writing `M3c.2`.
