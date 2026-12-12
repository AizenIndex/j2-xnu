# Contributing Guidelines

All human and AI contributors working in `j2-ios-port` must follow the operating discipline from [AGENTS.md](AGENTS.md), the commit/verification practices in [CONTRIBUTING-lite.md](CONTRIBUTING-lite.md), and the intellectual-property and evidence rules below.

---

## 1. Evidence & Clean-Room Rules

1. **Label every technical claim:** Every report, journal entry, and pull request must tag each claim as **`CONFIRMED`**, **`HYPOTHESIS`**, or **`UNKNOWN`**. Never state an inferred or simulated outcome as hardware-confirmed.
2. **No copied code from unlicensed or incompatible trees:**
   - Do **not** copy source files or functions from external repositories whose newly authored files lack an explicit permissive reuse licence (for example, `kOtusin/xnu-j1xlte` or the new port files of `Garysss123/xnu-hd2`) or whose licence is incompatible with our MIT/APSL split (`kOtusin/uniloader` GPL-2.0, `tiann/idroid` GPL-3.0).
   - Write original clean-room code against hardware datasheets and our own target headers. Cite read-only reference projects in [LICENSES/NOTICE.md](LICENSES/NOTICE.md).
3. **No Apple IPSW or Apple proprietary binaries in git:** Never commit `.ipsw`, `.ipa`, `dyld_shared_cache`, `kernelcache`, `iBoot`, `AMFI`, `.dmg`, `.pkg`, `.im4p`, or `.img4` files.
4. **No Samsung stock firmware or partition dumps in git:** Never commit `BOOT.img`, `RECOVERY.img`, `PARAM.img`, `BOTA*`, `sboot.bin`, `.tar`, `.tar.md5`, `*.img`, device-specific `dmesg` or `cpuinfo` files containing hardware serials, IMEIs, MAC addresses, or user home paths.
5. **APSL 2.0 attribution:** Original loader, tool, patch, and doc code falls under [LICENSE](LICENSE) (MIT); changes to `src/xnu-4570.71.2/` fall under [LICENSES/APSL-2.0.txt](LICENSES/APSL-2.0.txt) and must preserve Apple licence headers and carry per-file change notices when prepared for release tags.

---

## 2. Operating Rules (`R1`–`R9` from `AGENTS.md`)

To prevent wasted retries, hung builds, and undocumented side effects:

- **R1 Two-attempt limit.** Any single operation (clone, fetch, build, flash, search, script) may be attempted at most twice. On the second failure, stop, record the exact command and error in `notes/RUNLOG.md` as `BLOCKED`, and move to the next independent item.
- **R2 Retries must differ.** A second attempt must change at least one parameter (`--depth 1`, `--filter=blob:none`, different mirror, different flags). Identical retries are forbidden.
- **R3 No unbounded waits.** Every background task gets a 3-minute timeout. On timeout: kill it, log `TIMEOUT`, continue.
- **R4 Runlog monotonicity.** Before each step append one line to `notes/RUNLOG.md`: time, action, target. If the last two entries are the same action on the same target, `STOP` and report.
- **R5 Three-strike stop.** Three failures of any kind in one run means stop, write a `BLOCKED` report, start no new work.
- **R6 No guessing to fill a gap.** If step N fails and step N+1 needs its output, stop. Do not infer, simulate, or assume the output.
- **R7 One task at a time.** Parallel clones, parallel builds, and "while that runs, let me also..." are forbidden.
- **R8 Cost guard.** One full build must not exceed 20 minutes of compute. If it does, stop and name the slow step.
- **R9 Failures verbatim.** Every failure report contains the exact command and the first 20 lines of output. A summary without a transcript is `UNKNOWN`.
