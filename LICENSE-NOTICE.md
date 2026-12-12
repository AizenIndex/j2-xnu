# Licensing & Attribution Notice

## Upstream XNU (`src/xnu-4570.71.2`)
- `src/xnu-4570.71.2/` originates from Apple Open Source (`apple-oss-distributions/xnu`, tag `xnu-4570.71.2`, commit `925687e1592f2ca08052622e35d1f61df4ad3c85`).
- All upstream XNU files retain the **Apple Public Source License (APSL) version 2.0** (`src/xnu-4570.71.2/APPLE_LICENSE`) and their respective per-file copyright/license headers (including BSD, MIT, and third-party components where noted in individual files).
- Modifications to XNU for `EXYNOS3475` / `SM-J200G` bring-up are tracked relative to that upstream tag in Commit 2 and exported as patches in `patches/`.

## Original Bring-Up Code, Tools, and Documentation
- Original source files authored in this repository (`src/milestone0/`, `src/m1/`, `src/m2/`, `src/tools/`, `tools/`, `notes/`, `docs/`, `README.md`, `CONTRIBUTING.md`, and original patch hunks in `patches/`) are licensed under the **MIT License** ([LICENSE](LICENSE)).
- Upstream Apple XNU source files and modifications in `src/xnu-4570.71.2/` remain licensed under **APSL-2.0** ([LICENSES/APSL-2.0.txt](LICENSES/APSL-2.0.txt)). See [LICENSES/NOTICE.md](LICENSES/NOTICE.md) for third-party projects read (not copied) and the list of `36` modified Apple files.

## External / Third-Party Separation
- **No third-party port files copied:** No source files were copied from `kOtusin/uniloader`, `kOtusin/xnu-j1xlte`, or external iOS-on-Android repositories.
- **No proprietary firmware or binaries committed:** Stock Samsung boot/recovery images, `sboot.bin` dumps/strings/disassembly, `kernel_src` (Samsung GPL Linux kernel tree), Apple firmware/userland images, and compiled toolchain binaries are excluded via `.gitignore`.
- **Host toolchain dependencies:** Building XNU requires obtaining upstream `apple-oss-distributions` host/linker sources (`bootstrap_cmds` / `mig`, `libdispatch`, `cctools-port`, `ld64`, LLVM compiler-rt builtins) separately under their own licenses.
