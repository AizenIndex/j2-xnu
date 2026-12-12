# Project Roadmap (Plain-Language Staircase)

This document lays out the bring-up steps from bare metal upward, stated plainly without time guarantees. Reaching later steps depends on hardware findings that are not yet verified.

---

## The Staircase

1. **Step 1 — Bootloader Handoff & Kernel Entry (`DONE` — `CONFIRMED`)**
   - Discover S-Boot framebuffer, device tree, and CPU mode on `SM-J200G`, disable the watchdog, construct a minimal Apple device tree, verify kernel segments in RAM, jump to XNU entry, turn on the ARMv7 MMU, and keep execution alive across early memory initialization.
2. **Step 2 — Early Kernel Console & Platform Match (`DONE` — `CONFIRMED` with current hang)**
   - Initialize the framebuffer text console, handle early exception vectors without secondary fault loops, match our minimal Exynos platform driver so the generic missing-platform panic is gone, and flash the diagnostic call-site tracer image to pinpoint where platform initialization currently stalls.
3. **Step 3 — Hardware Timer, Interrupts & Single-CPU Kernel Completion (`NEXT` — In Progress / `HYPOTHESIS`)**
   - Boot the already-flashed traced image to identify the exact stalled call inside platform startup.
   - Implement clean-room Exynos Multi-Core Timer (`26 MHz`) timebase + comparator interrupts (`SPI 102` / `INTID 134`) and `GIC-400` distributor/CPU routing, plus single-CPU registration so kernel bootstrap finishes cleanly past CPU count initialization.
4. **Step 4 — QEMU Device Simulation & Multicore Bring-Up (`UNCERTAIN`)**
   - Model the Exynos timer, interrupt controller, and display scanout in QEMU well enough to test driver changes offline before flashing, then explore secondary CPU startup, power management, and clean panic/reset paths.
5. **Step 5 — Storage & Display Hardware Drivers (`UNCERTAIN`)**
   - Write or adapt clean-room kernel drivers for internal eMMC storage (`dwmmc` / block storage) and native DECON display control instead of relying solely on S-Boot's pre-initialized framebuffer.
6. **Step 6 — Root Filesystem, Codesigning & Kernel-to-Userland Compatibility (`UNCERTAIN`)**
   - Bring up a minimal BSD root filesystem (`launchd`, shell, logging), resolve `ARMv7s` userland binary loading / signature enforcement for minimal test executables, and validate system calls and dynamic linking without a full Apple runtime environment.
7. **Step 7 — Input, Peripherals & Graphics Stack (`UNCERTAIN`)**
   - Investigate touchscreen (`Zinitix BT532`), PMIC/charging (`SM5703`), audio, clocks, and whether any higher-level Apple graphics/UI frameworks can ever run within `1 GiB` RAM without proprietary firmware dependencies.

---

## Internal Milestone Cross-Reference (For Older Commits & Journal Notes)

| Staircase Step | Internal Milestone Label(s) |
|---|---|
| Step 1 (Bootloader Handoff & Kernel Entry) | `M0`, `M1`, `M1b`, `M2a`, `M3a`, `M3b.1`, `M3b.2`, `M3b.3` |
| Step 2 (Early Console & Platform Match) | `M3b.4`, `M3c.1`, `M3c1-decode`, `M3c.1b` |
| Step 3 (Timer, Interrupts & Single-CPU Completion) | `M3c.2`, `M3c.3` |
| Step 4 (QEMU Simulation & SMP Bring-Up) | `M3c.4` (unassigned) |
| Step 5 (Storage & Display Drivers) | `M3d` (early driver bring-up) |
| Step 6 (Root FS & Userland Compatibility) | `M3d` / `M4` |
| Step 7 (Input, Peripherals & Higher Stack) | `M4+` |
