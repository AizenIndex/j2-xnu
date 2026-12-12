    .syntax unified
    .arch armv7-a
    .arm
    .section .text.head, "ax", %progbits

    .globl _start
_start:
    /* Standard ARM Linux zImage header (0x00..0x2F) */
    b       entry_real
    .rept   7
    .word   0
    .endr
    .word   0x016f2818          /* +0x24: zImage magic */
    .word   0                   /* +0x28: zImage start */
    .word   _image_end - _start /* +0x2C: zImage end */

entry_real:
    /* 1. Capture entry registers FIRST, before altering SCTLR, VBAR, or stacks */
    mov     r4, sp              /* orig SP */
    mrs     r5, cpsr            /* orig CPSR */
    cpsid   aif                 /* mask IRQ, FIQ, async aborts */

    mrc     p15, 0, r6, c1, c0, 0   /* orig SCTLR (A-bit still unchanged) */
    mrc     p15, 0, r8, c12, c0, 0  /* orig VBAR */

    /* Save incoming r0, r1, r2 temporarily into non-banked r3/r11? No: compute load_base in r9 */
    push_free:
    /* Use ip/r12? Keep r0, r1, r2 completely untouched until pushed onto SVC stack */
    adr     r9, pc_ref
pc_ref:
    ldr     r10, L_pc_ref_off
    sub     r9, r9, r10         /* r9 = actual load_base (e.g. 0x20008000) */

    /* Initialize SVC stack FIRST (inside padded .stack_pad, 8-byte aligned, word writes only) */
    ldr     r10, L_main_top
    add     sp, r10, r9         /* sp = runtime _main_stack_top */

    /* Push caller entry state + incoming r0..r2 safely onto SVC stack */
    sub     sp, sp, #64         /* keep 8-byte alignment, 64 bytes reserved for m1_boot_info_t */
    str     r9,  [sp, #0]       /* load_base */
    str     r4,  [sp, #4]       /* orig_sp */
    str     r0,  [sp, #8]       /* orig r0 */
    str     r1,  [sp, #12]      /* orig r1 */
    str     r2,  [sp, #16]      /* orig r2 */
    str     r5,  [sp, #20]      /* orig_cpsr */
    str     r6,  [sp, #24]      /* orig_sctlr */
    str     r8,  [sp, #32]      /* orig_vbar */
    add     r3, sp, #64
    str     r3,  [sp, #40]      /* main stack_top */

    /* Initialize exception stacks BEFORE installing VBAR */
    ldr     r11, L_panic_top
    add     r11, r11, r9        /* runtime _panic_stack_top */
    str     r11, [sp, #44]      /* panic_top */

    cps     #0x17               /* Abort mode */
    mov     sp, r11
    cps     #0x1b               /* Undef mode */
    mov     sp, r11
    cps     #0x12               /* IRQ mode */
    mov     sp, r11
    cps     #0x11               /* FIQ mode */
    mov     sp, r11
    cps     #0x13               /* Back to SVC mode */

    /* Zero .bss cleanly (word-aligned) */
    ldr     r0, L_bss_start
    add     r0, r0, r9
    ldr     r1, L_bss_end
    add     r1, r1, r9
    mov     r2, #0
zero_bss_loop:
    cmp     r0, r1
    strcc   r2, [r0], #4
    bcc     zero_bss_loop

    /* Relocate non-zero .got entries by load_base (r9) */
    ldr     r0, L_got_start
    add     r0, r0, r9
    ldr     r1, L_got_end
    add     r1, r1, r9
    mov     r3, r0              /* save GOT base */
got_reloc_loop:
    cmp     r0, r1
    bcs     got_reloc_done
    ldr     r2, [r0]
    cmp     r2, #0
    addne   r2, r2, r9
    str     r2, [r0], #4
    b       got_reloc_loop
got_reloc_done:

    /* GOT self-check: verify relocated .got[0] falls within [load_base, load_base + img_size) */
    ldr     r1, L_img_size
    str     r1, [sp, #52]       /* img_size */
    ldr     r0, [r3, #0]        /* relocated .got[0] */
    str     r0, [sp, #48]       /* got0 */
    cmp     r0, r9
    blo     got_check_fail
    add     r2, r9, r1
    cmp     r0, r2
    bhs     got_check_fail

    /* Clear top 22-pixel Stage Marker bar (y=2..21, stride=2160) & draw Stage Marker 1 (White) */
    bl      asm_clear_marker_bar
    mov     r0, #1
    mov     r1, #0xFFFFFFFF     /* COL_STAGE1: White */
    bl      asm_draw_marker

    /* 2. Install static 32-byte aligned m1_vectors into VBAR BEFORE SCTLR.A clear or risky CP15 reads */
    tst     r6, #(1 << 13)      /* SCTLR.V == 0? */
    bne     skip_vbar_install
    adr     r0, m1_vectors
    mcr     p15, 0, r0, c12, c0, 0
    dsb     sy
    isb
skip_vbar_install:
    mrc     p15, 0, r0, c12, c0, 0
    str     r0, [sp, #36]       /* now_vbar */

    mov     r0, #2
    movw    r1, #0xFF00
    movt    r1, #0xFFFF         /* COL_STAGE2: Yellow */
    bl      asm_draw_marker

    /* 3. Clear SCTLR.A (bit 1) with barriers, preserving M, C, I, V */
    bic     r0, r6, #2
    mcr     p15, 0, r0, c1, c0, 0
    dsb     sy
    isb
    mrc     p15, 0, r0, c1, c0, 0
    str     r0, [sp, #28]       /* now_sctlr */

    mov     r0, #3
    movw    r1, #0x8000
    movt    r1, #0xFFFF         /* COL_STAGE3: Orange */
    bl      asm_draw_marker

    /* Set PIC base register r9 = load_base + _got_start cleanly before calling C */
    ldr     r0, L_got_start
    add     r9, r9, r0

    mov     r0, sp              /* arg0 = const m1_boot_info_t * */
    bl      m1_main

halt_loop:
    wfe
    b       halt_loop

/* Failure band if GOT self-check fails: fills top 320 rows solid Red & halts */
got_check_fail:
    movw    r0, #0x5000
    movt    r0, #0x57E0         /* 0x57e05000 */
    movw    r1, #0x8A00
    movt    r1, #0x000A         /* 320 * 2160 = 0x000A8C00? 320*2160=691200=0xA8C00 */
    movw    r1, #0x8C00
    movt    r1, #0x000A
    add     r1, r0, r1          /* end */
    mov     r2, #0
    movt    r2, #0xFFFF         /* 0xFFFF0000 = Red in BGRA */
1:
    cmp     r0, r1
    strcc   r2, [r0], #4
    bcc     1b
    movw    r0, #0x5000
    movt    r0, #0x57E0
    bl      dcache_clean_range
    b       halt_loop

/* Clear y=2..21 (20 rows * 2160 B = 43200 B) in 0x57e05000 and clean D-cache */
asm_clear_marker_bar:
    push    {lr}
    movw    r0, #0x5000
    movt    r0, #0x57E0
    movw    r1, #4320           /* 2 * 2160 */
    add     r0, r0, r1
    movw    r1, #43200          /* 20 * 2160 */
    add     r1, r0, r1
    movw    r2, #0x0E14
    movt    r2, #0xFF0A         /* COL_BG */
1:
    cmp     r0, r1
    strcc   r2, [r0], #4
    bcc     1b
    movw    r0, #0x5000
    movt    r0, #0x57E0
    movw    r1, #47520          /* 22 * 2160 */
    add     r1, r0, r1
    bl      dcache_clean_range
    pop     {pc}

/* Draw 16x16 Stage Marker: r0 = stage (1..9), r1 = BGRA color, clobbers r0-r3 */
asm_draw_marker:
    push    {r4, r5, lr}
    sub     r0, r0, #1
    mov     r2, #20
    mul     r0, r0, r2
    add     r0, r0, #6          /* x0 = 6 + (stage-1)*20 */
    lsl     r0, r0, #2          /* x0 * 4 bytes */
    movw    r2, #0x5000
    movt    r2, #0x57E0
    movw    r3, #8640           /* y0=4 * 2160 */
    add     r2, r2, r3
    add     r2, r2, r0          /* row_ptr at y=4, x=x0 */
    mov     r4, #16             /* 16 rows */
1:
    mov     r3, #0
    mov     r5, r2
2:
    str     r1, [r5], #4
    add     r3, r3, #1
    cmp     r3, #16
    blo     2b
    /* clean cache lines covering 64 bytes */
    mcr     p15, 0, r2, c7, c10, 1
    add     r5, r2, #32
    mcr     p15, 0, r5, c7, c10, 1
    add     r5, r2, #63
    mcr     p15, 0, r5, c7, c10, 1
    movw    r3, #2160
    add     r2, r2, r3
    subs    r4, r4, #1
    bne     1b
    dsb     sy
    pop     {r4, r5, pc}

/* Static 32-byte aligned ARMv7 VBAR Exception Vector Table in .text */
    .align 5
    .globl m1_vectors
m1_vectors:
    b       vec_reset
    b       vec_undef
    b       vec_svc
    b       vec_pabt
    b       vec_dabt
    b       vec_resv
    b       vec_irq
    b       vec_fiq

vec_reset:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #0
    b       vec_common

vec_undef:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #1
    b       vec_common

vec_svc:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #2
    b       vec_common

vec_pabt:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #3
    b       vec_common

vec_dabt:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #4
    b       vec_common

vec_resv:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #5
    b       vec_common

vec_irq:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #6
    b       vec_common

vec_fiq:
    cpsid   aif
    sub     sp, sp, #88
    stmib   sp, {r0-r12}
    mov     r0, #7
    b       vec_common

vec_common:
    str     r0, [sp, #0]            /* exc_type */
    str     lr, [sp, #56]           /* faulting lr */
    mrs     r1, spsr
    str     r1, [sp, #60]           /* spsr */
    mrc     p15, 0, r1, c5, c0, 0
    str     r1, [sp, #64]           /* dfsr */
    mrc     p15, 0, r1, c6, c0, 0
    str     r1, [sp, #68]           /* dfar */
    mrc     p15, 0, r1, c5, c0, 1
    str     r1, [sp, #72]           /* ifsr */
    mrc     p15, 0, r1, c6, c0, 2
    str     r1, [sp, #76]           /* ifar */
    mrc     p15, 0, r1, c1, c0, 0
    str     r1, [sp, #80]           /* sctlr */
    add     r1, sp, #88
    str     r1, [sp, #84]           /* sp_exc */

    /* Restore PIC base r9 safely before branching into C m1_panic */
    adr     r2, vec_pc_ref
vec_pc_ref:
    ldr     r3, L_vec_pc_off
    sub     r2, r2, r3
    ldr     r9, L_got_start
    add     r9, r9, r2

    mov     r0, sp
    bl      m1_panic
    b       halt_loop

/* Cache clean helper: r0 = start, r1 = end */
    .globl dcache_clean_range
dcache_clean_range:
    bic     r0, r0, #31
1:
    cmp     r0, r1
    bcs     2f
    mcr     p15, 0, r0, c7, c10, 1  /* DCCMVAC */
    add     r0, r0, #32
    b       1b
2:
    dsb     sy
    bx      lr

    .globl m1b_disable_mmu_and_caches
m1b_disable_mmu_and_caches:
    push    {r4-r11, lr}
    dsb     sy

    /* Clean and invalidate all Data/Unified caches to LoC via CLIDR/CCSIDR (ARMv7-A ARM B2.2.5) */
    mrc     p15, 1, r0, c0, c0, 1   /* read CLIDR */
    and     r3, r0, #0x07000000     /* extract LoC */
    lsrs    r3, r3, #23             /* r3 = LoC * 2 */
    beq     m1b_cache_done
    mov     r10, #0                 /* level * 2 */
m1b_lvl_loop:
    add     r2, r10, r10, lsr #1    /* bit pos = 3 * level */
    lsr     r1, r0, r2
    and     r1, r1, #7              /* cache type */
    cmp     r1, #2
    blt     m1b_next_lvl            /* skip none / I-only */
    mcr     p15, 2, r10, c0, c0, 0  /* CSSELR = level */
    isb
    mrc     p15, 1, r1, c0, c0, 0   /* CCSIDR */
    and     r2, r1, #7
    add     r2, r2, #4              /* log2(line bytes) */
    movw    r4, #0x03FF
    and     r4, r4, r1, lsr #3      /* max way */
    clz     r5, r4                  /* way shift */
    movw    r7, #0x7FFF
    and     r7, r7, r1, lsr #13     /* max set */
m1b_way_loop:
    mov     r9, r7                  /* set counter (r9 restored by pop) */
m1b_set_loop:
    lsl     r11, r4, r5
    orr     r11, r10, r11
    lsl     r6, r9, r2
    orr     r11, r11, r6
    mcr     p15, 0, r11, c7, c14, 2 /* DCCISW */
    subs    r9, r9, #1
    bge     m1b_set_loop
    subs    r4, r4, #1
    bge     m1b_way_loop
m1b_next_lvl:
    add     r10, r10, #2
    cmp     r3, r10
    bgt     m1b_lvl_loop
m1b_cache_done:
    mov     r10, #0
    mcr     p15, 2, r10, c0, c0, 0  /* restore CSSELR = 0 */
    dsb     sy
    isb

    /* Disable MMU (M=0), D-cache (C=0), Branch Prediction (Z=0), I-cache (I=0) */
    mrc     p15, 0, r0, c1, c0, 0
    bic     r0, r0, #((1 << 0) | (1 << 2))
    bic     r0, r0, #((1 << 11) | (1 << 12))
    mcr     p15, 0, r0, c1, c0, 0
    isb

    /* Invalidate entire I-cache, branch predictor, and unified TLB */
    mov     r0, #0
    mcr     p15, 0, r0, c7, c5, 0   /* ICIALLU */
    mcr     p15, 0, r0, c7, c5, 6   /* BPIALL */
    mcr     p15, 0, r0, c8, c7, 0   /* TLBIALL */
    dsb     sy
    isb

    mrc     p15, 0, r0, c1, c0, 0   /* return updated SCTLR */
    pop     {r4-r11, pc}

    .globl m1_trigger_undef
m1_trigger_undef:
    .word   0xe7f000f0

L_pc_ref_off:   .word pc_ref - _start
L_vec_pc_off:   .word vec_pc_ref - _start
L_bss_start:    .word _bss_start - _start
L_bss_end:      .word _bss_end - _start
L_got_start:    .word _got_start - _start
L_got_end:      .word _got_end - _start
L_main_top:     .word _main_stack_top - _start
L_panic_top:    .word _panic_stack_top - _start
L_img_size:     .word _image_end - _start

    .section .stack_pad, "aw", %progbits
    .align 3
_main_stack_bottom:
    .space 0x4000, 0
    .align 3
_main_stack_top:
_panic_stack_bottom:
    .space 0x2000, 0
    .align 3
_panic_stack_top:
