# Image & Partition SHA-256 Inventory

All boot images target Samsung Galaxy J2 (`SM-J200G`, Exynos 3475) partition `BOOT` (`/dev/block/mmcblk0p10`, exact size `13,631,488` B). Flashing overwrites only the image prefix (`len(image)` bytes), leaving the existing partition tail untouched.

All hashes below are `[VERIFIED]` from disk build artifacts and TWRP partition readbacks.

| Milestone / Image | Purpose | Image Size (B) | Image SHA-256 | Full `mmcblk0p10` Readback / Expected SHA-256 (`13,631,488` B) | Hardware Result |
|---|---|---:|---|---|---|
| Stock `BOOT.img` (`J200GDCU2ARL1`) | Original stock Samsung boot partition | `13,631,488` | `e60235fd98f57962ca8d8a64ea3d0a6944f3b31694e73a4c74e9779210fcdb65` | `e60235fd98f57962ca8d8a64ea3d0a6944f3b31694e73a4c74e9779210fcdb65` | Baseline stock (`BOOT_step4_readback.img`: `3e096bcb0bb7171d88c5ca684410e667ed946b2830999a1e443a8c9ac4ec193b`) |
| `M0` (`boot-hello.img`) | Bare-metal `0x44000000` PIC framebuffer hello | `114,688` | `4efd6013b7ae04a56336cc654bb8178a55d4afbcfaaf10baf3663c253924abb2` | — | Packaged; superseded by `M1` |
| `M1` (`boot-m1.img`) | PIC bootloader: S-Boot FB/DT/cmdline discovery, WDT disable, vector table | `131,072` | `b894e491decb9ef0c133ce7b428773e433f821df6e06824960516fbe0ec25b01` | `8c05bb5edc4c7e74c5f36b4143fbfc6a1e50f5d3a32137dfe71eca123d7a825c` | `PASS` (on-screen loader text + WDT disabled) |
| `M1b` (`boot-m1b.img`) | `M1` + `EL`/`SCTLR`/`TTBR` banner & full DT dump | `135,168` | `f51a87600ba7257d7658c5ac38021172968705dd0609c5ac380211728f2dd4d8` | `b6c50e2ab08d3e4638a558cef83f1f7a7ffa8a6f13b23ec5d8c245c3850da172` | `PASS` |
| `M2a` (`boot-m2a.img`) | Apple DT (`n41ap`) + Mach-O stub loader + `xnu-4570.71.2` verification | `139,264` | `b116053e7cbaaa6b7be50b9b95a745d2c4f2f4682f256ff92512a6e6f6556795` | `46005b15a03fca3e0cc7579d78441ffb6a79d52cdac3fdc8635a4adddb00cc8d` | `PASS` (Mach-O stub jumped & ran) |
| `M3a` initial (`boot-m3a.img`, `PA 0x30000000`) | First full `mach.development.exynos3475` payload; `CRC PASS` + `READY` (`M3A_JUMP=0`) | `8,849,408` | `1883e346bd85a59979fd97a7864ec78acb8fdd9036d7a9fa45ccc2143b6023eb` | `59608168a9d4badd1f3baca9622a199dcd0340a75f719c105dd8052f924b6363` | Partial (`CRC PASS`, discovered static-pointer relocation bug) |
| `M3a` fixed (`boot-m3a.img`, PIC/reloc fix) | Real XNU `5/5` segment CRC + `AppleDT` (`M3A_JUMP=0`) | `8,849,408` | `29908294207903823b1ec7fd3b348a76bb655f1e0608e62baefcbe412e95a795` | `dbd6cf7cd97d32c19830ba967c7fdefbc66045b4c7c8c07172459dae02506159` | `PASS` (`CRC 5/5 PASS`, `READY`) |
| `M3b.1` flashed (`boot-m3b1.img`) | First jump into XNU `__start` (`0x3018E000`) + Canary 1 Violet (`y=100..159`, MMU off) | `8,849,408` | `087be9b789b8820e161901869fcd2f0266462bb8ffd881b9c427e5da88a057ad` | `56491011e081663b2e1fe7604f551a2f9216bbf862b8ef688654897cdf3619d2` | `PASS` (`CRC 5/5 PASS`, `JUMPING NOW`, Violet bar drawn) |
| `M3b.2` (`boot-m3b2.img`) | Canary 1 Violet + Canary 2 Coral (`y=200..259`, `SCTLR.M=1` MMU ON) + WDT frozen (`0040->0040`) | `8,849,408` | `c79d2545500396dedc3ce6356f9b4a166fc4b7693c28a2a2928ff24df65b67c4` | `e18fceb8ca3111d325f4f45591a175ac38fe453a1f3e25adc677a61fab64a344` | `PASS` (Violet + Coral clean, `PFR1=00011011`, `ISAR0=02101110`) |
| `M3b.3` (`boot-m3b3.img`) | 7 milestone bars (`Violet..Mint`) + exception bars (`Orchid`, `Crimson`, `Sky Blue`) + `CNTPCT` check | `8,849,408` | `14364f7b66481552019c74371617bb3c97c2391cfcef3507b16709af48c06556` | `0b24ec569396d746c9097deb449f05f841a9e0ac3fbdf08c7b17adea29faa528` | `PASS` (`Violet..Mint` + `Orchid` -> `Crimson` -> `Sky Blue`; `FQ=0`, `T=0`) |
| `M3b.4` (`boot-m3b4.img`) | `SavePanicInfo(NULL)` guard + `video_console` (`y=560..959`) + `3x32` binary cells (`y=485..539`) + `boot_tte[0x57F]` + deterministic build | `8,849,408` | `9166bf6f6970e6bf8c2da091028a631ba6328f117e61d456bacac87c934b5b85` (built at commit `8acfa01`) | `6f480ebe1b4e05d4adc65d40f9f0c385d4fb6c13e984758ec7f9baae474c1f26` | **HW PASS** (`Violet..Mint`, `Orchid`, `Crimson`, `LR=0x80046fa8`, `N41AP` panic + Serial KDP wait; 0 Data/Prefetch Aborts; `M3b4-pass`) |
| `M3c.1` (`boot-m3c1.img`) | `vcattach` early `kprintf` ring (`0020`) + minimal `J2PE` platform expert (`0021`) | `8,851,456` | `32a75ee4d8f1592d8f1b2642a1f2082ae29336af21de5dd0b8946007e79b8f75` (built at commit `98b6940`) | `3ef974a922afbdd7ec1b1e39871758b46a687ca0e5a68b0a78ddfa4ccd6b8870` | **DECODED: PARTIAL / SILENT HANG** (`M3c1-decode`; `Violet..Mint`, `0` aborts, **NO `N41AP` panic**, stopped after `J2PE: start begin` before `J2PE: start end`) |
| `M3c.1b` (`boot-m3c1b.img`) | Diagnostic `J2PE-TRACE:` instrumentation (`0022`) inside `J2PE::start`, `IOPMrootDomain::start`, `configure`, and synchronous waits | `8,851,456` | `e433c2badb60cfc2c69905ca2a557a8c0bc00764b95ba40ad86ffb779160b8de` | `f655592ad90317193e8722f2b7158780eecce8827ed2d4211d0cada23f74068e` | **FLASHED, AWAITING HW TEST** (`0` build errors, QEMU PASS, 3-way verified on `mmcblk0p10`) |

Component hashes for `M3c.1b` (`tools/build_m3c1b.sh`):
- `m3c1b.macho` (`8,718,528` B): `8f125bd8fe5846368bdffac7f3319bbfa2eda24c329537afc1d5307489ac90c8`
- `m3c1b-loader.bin` (`38,872` B, `40` B headroom before `0xA000`): `e9b6fb4dc0e1514cfd4443c52a90059461c7d856efb0dcefead31d95b89381f2`

Component hashes for `M3c.1`:
- `m3c1.macho` (`8,718,496` B): `024f0841a7878fa624a79fdc5afb6249a1eccd5972af1a0851001153438e9cf8`
- `m3c1-loader.bin` (`38,872` B, `40` B headroom before `0xA000`): `f3bda760639f34f1fab823c7bf937248cd4aec40c4bf71fcfeffefafc77258df`

Note: Reproducible builds of `M3b.4` (`m3b4.macho` `19a1078f...`, `m3b-m3b4-loader.bin` `18c44e50...`, `boot-m3b4.img` `9166bf6f...`) are bit-for-bit identical **only within the same environment/HOME path**; building in a different `$HOME` changes `$TOOLS` DWARF path lengths and permutes 6 `S_NON_LAZY_SYMBOL_POINTERS` GOT slots in `ld64` while keeping `__TEXT,__text` identical.

Note on `boot-m3b1.img` in local build output (`src/m2/build/boot-m3b1.img`): after refactoring `build_m3b_canaries.sh` during `M3b.2` preparation, rebuilding `m3b1` produced SHA-256 `76935427dde80fffcf7bb5a1ed518b5ee3e3fd8bc72d6390c56244a83ea25cc` (`8,849,408` B); the actually flashed and readback-verified `M3b.1` prefix on hardware was `087be9b789b8820e161901869fcd2f0266462bb8ffd881b9c427e5da88a057ad`.
