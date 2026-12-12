# Milestone 0 Unsheared Image Verification & Digit-by-Digit Transcription

**Date:** 2026-12-06  
**Original Photo:** `media_1796537210944_8a75b7ae.jpg`  
**Saved Reconstructions in `j2-xnu/notes/milestone0/`:**
- `rectified.png` — Perspective-corrected `540x960` image of the sheared display
- `unsheared_2160.png` — Full `540x960` un-sheared image (`x_hw = (y*544+x)%540`, `y_hw = (y*544+x)//540`)
- `unsheared_text.png` — Dark box crop (`y=224..692`, `x=20..520`)
- `unsheared_text2.png` — Second projective-homography pass
- `pc_sp_zoom.png` — Nearest-neighbor zoom of `PC` and `SP` lines
- `r2_cpsr_zoom.png` — Nearest-neighbor zoom of `R1`, `R2`, and top of `CPSR`

---

## Digit-by-Digit Confidence Audit

Legend: **`clear`** (unmistakable stroke shape), **`probable`** (strong visual match but blurred/crossed by border wrap), **`unclear`** (ambiguous). Every register will be re-confirmed cleanly once M1 prints using un-skewed `2160`-byte stride.

1. **`PC  =0x20008000`**
   - Prefix `PC  =0x`: `P`/`C` slightly sheared (`probable`), `=0x` (`clear`)
   - Digits `2 0 0 0 8 0 0 0`: `2` (`clear`), `0 0 0` (`clear`), `8` (`clear` — distinct closed top/bottom loops and waist vs `0`), `0 0 0` (`clear`).
   - Also matches expected link/load entry `0x20008000` (`sboot.bin` `FROM SOURCE` at `0x23e509a0`).

2. **`SP  =0x2000CC30`**
   - Prefix `SP  =0x`: `S` (`clear`), `P` (`clear`), `=0x` (`clear`)
   - Digits `2 0 0 0 C C 3 0`: `2` (`clear`), `0 0 0` (`clear`), `C` (`clear`), `C` (`clear`), `3` (`probable` — diagonal white border stripe touches right edge of `3`, curved top/bottom arcs match `0x3C66061C06663C00` vs `'8'`), `0` (`clear`).
   - Matches exact stack pointer `_start + 0x4C30` = `0x2000CC30`.

3. **`R0  =0x00000000`**
   - Prefix `R0  =0x`: `R` (`probable`), `0` (`clear`), `=0x` (`clear`)
   - Digits `0 0 0 0 0 0 0 0`: first `0` (`probable` — diagonal border crosses it), next seven `0`s (`clear`).

4. **`R1  =0x00001F45`**
   - Prefix `R1  =0x`: `R` (`clear`), `1` (`probable`), `=0x` (`clear`)
   - Digits `0 0 0 0 1 F 4 5`: `0 0 0 0` (`clear`), `1` (`clear`), `F` (`clear`), `4` (`clear`), `5` (`clear`).
   - **Label note (`[GUESS]`):** Whether `0x1F45` (`8005`) is specifically Samsung's Exynos 3475 board/machine ID passed from `[r6 + 0x24]` in `sboot.bin` (`0x23e05bac`) is a **`[GUESS]`** until found by source/table lookup (neither `kernel_src/arch/arm/tools/mach-types` nor a 32-bit `0x1F45` constant in `sboot.bin` lists it; `sboot.bin` reads `[r6 + 0x24]` dynamically from board/DT/BL param data).

5. **`R2  =0x21F00000`**
   - Prefix `R2  =0x`: `R` (`clear`), `2` (`clear`), `=0x` (`clear`)
   - Digits `2 1 F 0 0 0 0 0`: `2` (`clear`), `1` (`clear`), `F` (`clear`), `0 0 0` (`clear`), 7th `0` (`probable`), 8th `0` (`probable` — diagonal white border grazes lower-right; in `r2_cpsr_zoom.png` inner diagonal oval matches `0` glyph rather than `4`/`8`/`C`, consistent with 4-byte-aligned FDT address confirmed by `[R2] = 0xEDFE0DD0`).

6. **`CPSR=0x600001D3`**
   - Prefix `CPSR=0x`: `C` (`clear`), `P` (`clear`), `S` (`clear`), `R` (`clear`), `=0x` (`clear`)
   - Digits `6 0 0 0 0 1 D 3`: `6` (`clear`), `0 0 0` (`probable` — diagonal border crosses middle), `0` (`clear`), `1` (`clear`), `D` (`clear`), `3` (`clear`).

7. **`SCTL=0x00C5187F`**
   - Prefix `SCTL=0x`: `S C T L` (`clear`), `=0x` (`clear`)
   - Digits `0 0 C 5 1 8 7 F`: `0` (`probable`), `0` (`clear`), `C` (`clear`), `5` (`clear`), `1` (`clear`), `8` (`clear`), `7` (`clear`), `F` (`clear`).

8. **`MIDR=0x410FC073`**
   - Prefix `MIDR=0x`: `M I D R` (`clear`), `=0x` (`clear`)
   - Digits `4 1 0 F C 0 7 3`: `4 1 0 F C 0 7 3` (all 8 digits `clear`).

9. **`MPID=0x80000000`**
   - Prefix `MPID=0x`: `M P I D` (`clear`), `=0x` (`clear`)
   - Digits `8 0 0 0 0 0 0 0`: `8` (`clear`), seven `0`s (`clear`).

10. **`[R2]=0xEDFE0DD0`**
    - Prefix `[R2]=0x`: `[ R 2 ] = 0 x` (`clear`)
    - Digits `E D F E 0 D D 0`: `E` (`clear`), `D` (`clear`), `F` (`clear`), `E` (`clear`), `0` (`clear`), `D` (`clear`), `D` (`clear`), `0` (`clear`).

11. **`DTB :OK` — Not drawn (`[VERIFIED]`)**
    - Rectified pixel scan (`y=640..695`) shows blank black backdrop box after line 10.
    - `hello.disasm:664` (`0xa10`) emitted `strhne r2, [sp, #17]` (odd byte stack offset), which tripped `SCTLR.A = 1` (`0x00C5187F` bit 1) right before drawing line 11.
