# Workflow & Contribution Rules (`CONTRIBUTING-lite`)

1. **Commit message format after every GATE or hardware result:**
   ```text
   M3bX: <what> | image sha256 <first 12 hex chars> | result <on-screen proof>
   ```
   Example:
   ```text
   M3b3: 7-stage FB canaries + exception bars | image sha256 14364f7b6648 | result Violet..Mint + Orchid/Crimson/SkyBlue on HW
   ```

2. **Milestone tagging:**
   - Tag every hardware-verified or milestone build with an annotated tag (`M1`, `M2`, `M3a-pass`, `M3b1-pass`, `M3b2-pass`, `M3b3-pass`, ...).
   - Include image SHA-256, partition readback SHA-256, and the observed on-screen proof in the tag message.

3. **Three-way verification rule for any phone flash (`/dev/block/mmcblk0p10`):**
   - Never flash without a preflight hash check verifying what is currently in `mmcblk0p10` (`13,631,488` B).
   - After `dd` + `sync`, verify ALL three hashes before rebooting:
     1. Written prefix (`len(image)` bytes) matches image SHA-256.
     2. Full `13,631,488`-byte partition matches precomputed `expected_full` SHA-256 over the previous readback.
     3. Tail bytes after `len(image)` are unchanged vs the previous readback.
   - Save every partition readback locally under `backups/` (git-ignored).

4. **QEMU & static audit before every GATE:**
   - Run the `-Wl,-q` relocation audit (zero `.data`, zero `R_ARM_ABS32` outside `.got`).
   - Run relocated QEMU tests (`load_addr != link_addr`, `[0..1 MiB)` faulting) and the negative corrupted-segment test.
   - Verify zero `ldrd`/`strd` instructions appear in `start.o` (`MMU off` code).

5. **Repository hygiene:**
   - Never commit `.img`, `BOOT_*`, `sboot*`, `kernel_src`, toolchain binaries, videos/photos, device serials/IMEIs, tokens, or local user paths (`grep`/privacy check before every commit).
   - Keep `tools/` scripts location-independent (derive `REPO_ROOT` from `BASH_SOURCE[0]` / `__file__`).
   - Do not modify upstream XNU files unnecessarily; keep build outputs (`src/*/build/`, `*.o`, `*.elf`, `*.macho`, `*.bin`) out of Git.
