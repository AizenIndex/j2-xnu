#ifndef XNU_IMG_BIN
#define XNU_IMG_BIN "build/m3a.macho"
#endif
    .syntax unified
    .arch armv7-a
    .arm
    .section .text.qhead, "ax", %progbits
    .globl _qemu_reloc_start
_qemu_reloc_start:
    cpsid   aif
    ldr     sp, =_qemu_stack_top

    /* Zero 16 KiB TTBR0 at _qemu_ttbr0 */
    ldr     r0, =_qemu_ttbr0
    mov     r1, #0
    mov     r2, #4096
1:
    str     r1, [r0], #4
    subs    r2, r2, #1
    bne     1b

    ldr     r0, =_qemu_ttbr0
    /* Note: 0x000..0x0FF remain FAULT (0) so any unrelocated link-time addr faults! */

    /* VA 0x101 (fake wdt@101C0000) -> PA 0x581 (WT normal RAM) */
    movw    r1, #0x0C0A
    movt    r1, #0x5810
    str     r1, [r0, #(0x101 * 4)]

    /* VA 0x13800000 (fake UART2) -> PA 0x58000000 (WT normal RAM) */
    movw    r1, #0x0C0A
    movt    r1, #0x5800
    str     r1, [r0, #(0x138 * 4)]

    /* VA 0x26E (fake retention breadcrumbs 0x26E00000) -> PA 0x582 (WT normal RAM) */
    movw    r1, #0x0C0A
    movt    r1, #0x5820
    movw    r2, #0x026E
    str     r1, [r0, r2, lsl #2]

    /* VA 0x200..0x23F -> PA 0x400..0x43F (Strongly-Ordered T0C0B0X0, matching S-Boot) */
    mov     r2, #0x200
    mov     r3, #0x400
    movw    r4, #0x0C02
2:
    lsl     r1, r3, #20
    orr     r1, r1, r4
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    add     r3, r3, #1
    cmp     r2, #0x240
    blo     2b

    /* VA 0x300..0x33F -> PA 0x440..0x47F (Write-Through T0C1B0X0, matching S-Boot XNU RAM) */
    mov     r2, #0x300
    mov     r3, #0x440
    movw    r4, #0x0C0A
3:
    lsl     r1, r3, #20
    orr     r1, r1, r4
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    add     r3, r3, #1
    cmp     r2, #0x340
    blo     3b

    /* VA 0x400..0x40F -> PA 0x400..0x40F (SO, V=P loader at 0x40008000 when RELOC_V_EQ_P=1) */
    mov     r2, #0x400
    movw    r4, #0x0C02
40:
    lsl     r1, r2, #20
    orr     r1, r1, r4
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x410
    blo     40b

    /* VA 0x410..0x41F -> PA 0x410..0x41F (QEMU bootstrap V=P at 0x41000000) */
    mov     r2, #0x410
    movw    r4, #0x0C0A
4:
    lsl     r1, r2, #20
    orr     r1, r1, r4
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x420
    blo     4b

    /* VA 0x440..0x4BF -> PA 0x440..0x4BF (Write-Through V=P for QEMU M3b XNU_PHYS_BASE=0x44000000) */
    mov     r2, #0x440
    movw    r4, #0x0C0A
5:
    lsl     r1, r2, #20
    orr     r1, r1, r4
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x4C0
    blo     5b

    /* VA 0x57E..0x57F -> PA 0x57E..0x57F (FB 0x57E05000..0x57FFF400 WT) */
    movw    r1, #0x0C0A
    movt    r1, #0x57E0
    movw    r2, #0x057E
    str     r1, [r0, r2, lsl #2]
    movw    r1, #0x0C0A
    movt    r1, #0x57F0
    movw    r2, #0x057F
    str     r1, [r0, r2, lsl #2]

    /* Turn MMU + I + C + Z ON (SCTLR.A = 0, TRE = 0) */
    mov     r1, #0
    mcr     p15, 0, r1, c2, c0, 2
    mvn     r1, #0
    mcr     p15, 0, r1, c3, c0, 0
    mcr     p15, 0, r0, c2, c0, 0
    mov     r1, #0
    mcr     p15, 0, r1, c8, c7, 0
    mcr     p15, 0, r1, c7, c5, 0
    mcr     p15, 0, r1, c7, c5, 6
    dsb     sy
    isb

    mrc     p15, 0, r1, c1, c0, 0
    movw    r2, #0x1805
    orr     r1, r1, r2
    bic     r1, r1, #2
    bic     r1, r1, #(1 << 28)
    mcr     p15, 0, r1, c1, c0, 0
    dsb     sy
    isb

    /* Set fake UART2 UTRSTAT TX_EMPTY bit at VA 0x13820010 */
    movw    r1, #0x0010
    movt    r1, #0x1382
    mov     r2, #4
    str     r2, [r1]

    /* Seed fake WDT WTCON=0x8025, WTDAT=0x1234, WTCNT=0x5678 at VA 0x101C0000 */
    movw    r1, #0x0000
    movt    r1, #0x101C
    movw    r2, #0x8025
    str     r2, [r1, #0]
    movw    r2, #0x1234
    str     r2, [r1, #4]
    movw    r2, #0x5678
    str     r2, [r1, #8]
    mov     r2, #0
    str     r2, [r1, #12]

    /* Zero fake retention breadcrumb region 0x26E00000..0x26E0003F (PA 0x58200000) */
    movw    r1, #0x0000
    movt    r1, #0x26E0
    mov     r2, #0
    mov     r3, #16
clr_bc:
    str     r2, [r1], #4
    subs    r3, r3, #1
    bne     clr_bc
#ifdef BC_INIT_MAGIC
    movw    r1, #0x0000
    movt    r1, #0x26E0
    ldr     r2, =BC_INIT_MAGIC
    str     r2, [r1, #0]
    ldr     r2, =BC_INIT_COUNT
    str     r2, [r1, #8]
#endif

    /* Clear 0x57E05000..0x57E25000 (FB top 128 KiB) */
    movw    r1, #0x5000
    movt    r1, #0x57E0
    movw    r2, #0x5000
    movt    r2, #0x57E2
    mov     r3, #0
clr_fb:
    str     r3, [r1], #4
    cmp     r1, r2
    blo     clr_fb

    /* Copy loader_bin to LOADER_VA (0x20008000 or 0x40008000 V=P, != link_addr 0x0) */
    ldr     r0, =loader_bin_start
    ldr     r1, =loader_bin_end
    movw    r2, #0x8000
#ifdef RELOC_V_EQ_P
    movt    r2, #0x4000
#else
    movt    r2, #0x2000
#endif
cpy_ldr:
    cmp     r0, r1
    bhs     1f
    ldr     r3, [r0], #4
    str     r3, [r2], #4
    b       cpy_ldr
1:

    /* Copy xnu_bin to VA 0x22000000 (PA 0x42000000) */
    ldr     r0, =xnu_bin_start
    ldr     r1, =xnu_bin_end
    movw    r2, #0x0000
    movt    r2, #0x2200
cpy_xnu:
    cmp     r0, r1
    bhs     2f
    ldr     r3, [r0], #4
    str     r3, [r2], #4
    b       cpy_xnu
2:
    dsb     sy
    mov     r0, #0
    mcr     p15, 0, r0, c7, c5, 0
    mcr     p15, 0, r0, c7, c5, 6
    dsb     sy
    isb

    /* Jump to loader at LOADER_VA (r0=0, r1=0x1F45, r2=0x21F00000 like S-Boot!) */
    mov     r0, #0
    movw    r1, #0x1F45
    movw    r2, #0x0000
    movt    r2, #0x21F0
    movw    r3, #0x8000
#ifdef RELOC_V_EQ_P
    movt    r3, #0x4000
#else
    movt    r3, #0x2000
#endif
    bx      r3

    .section .rodata
    .align 4
    .globl loader_bin_start
loader_bin_start:
    .incbin RELOC_LOADER_BIN
    .globl loader_bin_end
loader_bin_end:
    .align 4
    .globl xnu_bin_start
xnu_bin_start:
    .incbin XNU_IMG_BIN
    .globl xnu_bin_end
xnu_bin_end:
