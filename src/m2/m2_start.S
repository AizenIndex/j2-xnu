    .syntax unified
    .arch armv7-a
    .arm
    .section .text.head, "ax", %progbits

    .globl _start
_start:
    b       entry_real
    .rept   7
    .word   0
    .endr
    .word   0x016f2818          /* +0x24: ARM Linux zImage magic */
    .word   0                   /* +0x28: zImage start */
    .word   _image_end - _start /* +0x2C: zImage end */

entry_real:
    /* 1. Capture entry registers FIRST before altering SCTLR, VBAR, or stack */
    mov     r4, sp
    mrs     r5, cpsr
    cpsid   aif
    mrc     p15, 0, r6, c1, c0, 0   /* orig SCTLR */
    mrc     p15, 0, r8, c12, c0, 0  /* orig VBAR */

    adr     r9, pc_ref
pc_ref:
    ldr     r10, L_pc_ref_off
    sub     r9, r9, r10             /* r9 = actual load_base (0x20008000) */

    ldr     r10, L_main_top
    add     sp, r10, r9

    sub     sp, sp, #64
    str     r9,  [sp, #0]           /* load_base */
    str     r4,  [sp, #4]           /* orig_sp */
    str     r0,  [sp, #8]           /* r0 */
    str     r1,  [sp, #12]          /* r1 */
    str     r2,  [sp, #16]          /* r2 */
    str     r5,  [sp, #20]          /* orig_cpsr */
    str     r6,  [sp, #24]          /* orig_sctlr */
    str     r8,  [sp, #32]          /* orig_vbar */
    add     r3, sp, #64
    str     r3,  [sp, #40]          /* stack_top */

    ldr     r11, L_panic_top
    add     r11, r11, r9
    str     r11, [sp, #44]          /* panic_top */

    cps     #0x17
    mov     sp, r11
    cps     #0x1b
    mov     sp, r11
    cps     #0x12
    mov     sp, r11
    cps     #0x11
    mov     sp, r11
    cps     #0x13

    /* Zero .bss */
    ldr     r0, L_bss_start
    add     r0, r0, r9
    ldr     r1, L_bss_end
    add     r1, r1, r9
    mov     r2, #0
1:
    cmp     r0, r1
    strcc   r2, [r0], #4
    bcc     1b

    /* Relocate non-zero .got entries by load_base */
    ldr     r0, L_got_start
    add     r0, r0, r9
    ldr     r1, L_got_end
    add     r1, r1, r9
    mov     r3, r0
2:
    cmp     r0, r1
    bcs     3f
    ldr     r2, [r0]
    cmp     r2, #0
    addne   r2, r2, r9
    str     r2, [r0], #4
    b       2b
3:
    /* GOT self-check */
    ldr     r1, L_img_size
    str     r1, [sp, #52]
    ldr     r0, [r3, #0]
    str     r0, [sp, #48]
    cmp     r0, r9
    blo     got_fail
    add     r2, r9, r1
    cmp     r0, r2
    bhs     got_fail

    /* 2. Install VBAR exception vectors BEFORE clearing SCTLR.A or reading CP15 */
    tst     r6, #(1 << 13)
    bne     4f
    adr     r0, m2_vectors
    mcr     p15, 0, r0, c12, c0, 0
    dsb     sy
    isb
4:
    mrc     p15, 0, r0, c12, c0, 0
    str     r0, [sp, #36]           /* now_vbar */

    /* 3. Clear SCTLR.A */
    bic     r0, r6, #2
    mcr     p15, 0, r0, c1, c0, 0
    dsb     sy
    isb
    mrc     p15, 0, r0, c1, c0, 0
    str     r0, [sp, #28]           /* now_sctlr */

    ldr     r0, L_got_start
    add     r9, r9, r0

    mov     r0, sp
    bl      m2_main

halt_loop:
    wfe
    b       halt_loop

got_fail:
    movw    r0, #0x5000
    movt    r0, #0x57E0
    movw    r1, #0x8C00
    movt    r1, #0x000A
    add     r1, r0, r1
    mov     r2, #0
    movt    r2, #0xFFFF
1:
    cmp     r0, r1
    strcc   r2, [r0], #4
    bcc     1b
    movw    r0, #0x5000
    movt    r0, #0x57E0
    bl      dcache_clean_range
    b       halt_loop

    .align 5
m2_vectors:
    b       vec_reset
    b       vec_undef
    b       vec_svc
    b       vec_pabt
    b       vec_dabt
    b       vec_resv
    b       vec_irq
    b       vec_fiq

vec_reset: cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #0; b vec_common
vec_undef: cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #1; b vec_common
vec_svc:   cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #2; b vec_common
vec_pabt:  cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #3; b vec_common
vec_dabt:  cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #4; b vec_common
vec_resv:  cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #5; b vec_common
vec_irq:   cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #6; b vec_common
vec_fiq:   cpsid aif; sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #7; b vec_common

vec_common:
    str     r0, [sp, #0]
    str     lr, [sp, #56]
    mrs     r1, spsr
    str     r1, [sp, #60]
    mrc     p15, 0, r1, c5, c0, 0
    str     r1, [sp, #64]
    mrc     p15, 0, r1, c6, c0, 0
    str     r1, [sp, #68]
    mrc     p15, 0, r1, c5, c0, 1
    str     r1, [sp, #72]
    mrc     p15, 0, r1, c6, c0, 2
    str     r1, [sp, #76]
    mrc     p15, 0, r1, c1, c0, 0
    str     r1, [sp, #80]
    add     r1, sp, #88
    str     r1, [sp, #84]

    adr     r2, vec_pc_ref
vec_pc_ref:
    ldr     r3, L_vec_pc_off
    sub     r2, r2, r3
    ldr     r9, L_got_start
    add     r9, r9, r2

    mov     r0, sp
    bl      m2_panic
    b       halt_loop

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

/*
 * Clean+invalidate all Data/Unified caches to LoC and disable MMU + Caches + BP.
 * Per ARMv7-A ARM B2.2.7: clears SCTLR.C + DSB + ISB BEFORE DCCISW loop,
 * preventing any speculative cacheable linefills during set/way clean+invalidate.
 * Then clears SCTLR.M|I|Z, ISB, ICIALLU/BPIALL/TLBIALL, DSB SY, ISB.
 */
    .globl m2_disable_mmu_and_caches
m2_disable_mmu_and_caches:
    push    {r4-r11, lr}
    dsb     sy

    /* Clear SCTLR.C (bit 2) first so no new D-cache allocations can occur during DCCISW */
    mrc     p15, 0, r0, c1, c0, 0
    bic     r0, r0, #(1 << 2)
    mcr     p15, 0, r0, c1, c0, 0
    dsb     sy
    isb

    mrc     p15, 1, r0, c0, c0, 1   /* CLIDR */
    and     r3, r0, #0x07000000
    lsrs    r3, r3, #23             /* r3 = LoC * 2 */
    beq     cache_done
    mov     r10, #0
lvl_loop:
    add     r2, r10, r10, lsr #1
    lsr     r1, r0, r2
    and     r1, r1, #7
    cmp     r1, #2
    blt     next_lvl
    mcr     p15, 2, r10, c0, c0, 0  /* CSSELR */
    isb
    mrc     p15, 1, r1, c0, c0, 0   /* CCSIDR */
    and     r2, r1, #7
    add     r2, r2, #4
    movw    r4, #0x03FF
    and     r4, r4, r1, lsr #3
    clz     r5, r4
    movw    r7, #0x7FFF
    and     r7, r7, r1, lsr #13
way_loop:
    mov     r9, r7
set_loop:
    lsl     r11, r4, r5
    orr     r11, r10, r11
    lsl     r6, r9, r2
    orr     r11, r11, r6
    mcr     p15, 0, r11, c7, c14, 2 /* DCCISW */
    subs    r9, r9, #1
    bge     set_loop
    subs    r4, r4, #1
    bge     way_loop
next_lvl:
    add     r10, r10, #2
    cmp     r3, r10
    bgt     lvl_loop
cache_done:
    mov     r10, #0
    mcr     p15, 2, r10, c0, c0, 0
    dsb     sy
    isb

    /* Disable MMU (M=0), Branch Prediction (Z=0), I-cache (I=0) */
    mrc     p15, 0, r0, c1, c0, 0
    bic     r0, r0, #((1 << 0) | (1 << 2))
    bic     r0, r0, #((1 << 11) | (1 << 12))
    mcr     p15, 0, r0, c1, c0, 0
    isb

    mov     r0, #0
    mcr     p15, 0, r0, c7, c5, 0   /* ICIALLU */
    mcr     p15, 0, r0, c7, c5, 6   /* BPIALL */
    mcr     p15, 0, r0, c8, c7, 0   /* TLBIALL */
    dsb     sy
    isb

    mrc     p15, 0, r0, c1, c0, 0
    pop     {r4-r11, pc}

/* void m2_jump_kernel(uint32_t boot_args_pa, uint32_t entry_pa) */
    .globl m2_jump_kernel
m2_jump_kernel:
    cpsid   aif
    mov     r2, r1
    mov     r1, #0
    mov     r3, #0
    bx      r2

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
