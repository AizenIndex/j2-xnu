/*
 * Milestone 0: Position-independent ARMv7 entry & zImage-header wrapper
 * Target: Samsung Galaxy J2 (SM-J200G / Exynos 3475), S-Boot jumps to 0x20008000
 */
.syntax unified
.arch armv7-a
.arm

.section .text.head, "ax"
.global _start
_start:
    /* 0x00..0x20: Branch over standard ARM Linux zImage header fields */
    b       entry_real
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop                         /* 0x20 */
    .word   0x016f2818          /* 0x24: ARM Linux zImage magic */
    .word   0x00000000          /* 0x28: start offset */
    .word   _image_end - _start /* 0x2c: end offset / payload size */

entry_real:
    /* Disable async abort, IRQ, FIQ immediately */
    cpsid   aif

    /* Capture actual runtime PC (address of _start) before touching r0-r2 */
    adr     r3, _start

    /* Save entry r0, r1, r2, PC in r4..r7 */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3

    /* Read ONLY legal PL1 registers: CPSR, SCTLR, MIDR, MPIDR */
    mrs     r8, cpsr
    mrc     p15, 0, r9, c1, c0, 0   /* SCTLR */
    mrc     p15, 0, r10, c0, c0, 0  /* MIDR */
    mrc     p15, 0, r11, c0, c0, 5  /* MPIDR */

    /* Setup safe 8-byte-aligned stack inside our 16 KB zero-padded kernel tail.
     * Since _start is linked at 0x00000000, adding r7 (runtime _start) yields
     * the exact runtime address for any linked symbol. */
    ldr     sp, =_stack_top
    add     sp, sp, r7
    bic     sp, sp, #7          /* Guarantee 8-byte alignment */
    mov     ip, sp              /* Capture initial SP for display */

    /* Zero .bss if any */
    ldr     r0, =_bss_start
    add     r0, r0, r7
    ldr     r1, =_bss_end
    add     r1, r1, r7
    mov     r2, #0
1:
    cmp     r0, r1
    strlo   r2, [r0], #4
    blo     1b

    /* Build boot_info_t struct on stack (10 words = 40 bytes, 8-byte aligned):
     * [sp+0]:  pc (_start)
     * [sp+4]:  sp (initial stack top)
     * [sp+8]:  r0
     * [sp+12]: r1
     * [sp+16]: r2
     * [sp+20]: cpsr
     * [sp+24]: sctlr
     * [sp+28]: midr
     * [sp+32]: mpidr
     * [sp+36]: padding (for 8-byte SP alignment)
     */
    sub     sp, sp, #40
    str     r7,  [sp, #0]
    str     ip,  [sp, #4]
    str     r4,  [sp, #8]
    str     r5,  [sp, #12]
    str     r6,  [sp, #16]
    str     r8,  [sp, #20]
    str     r9,  [sp, #24]
    str     r10, [sp, #28]
    str     r11, [sp, #32]
    str     r2,  [sp, #36]

    /* Pass pointer to boot_info_t in r0 */
    mov     r0, sp
    bl      hello_main

halt_loop:
    wfe
    b       halt_loop

.global dcache_clean_range
dcache_clean_range:
    /* void dcache_clean_range(uint32_t start, uint32_t end) */
    /* Clean by MVA to PoC (DCCMVAC) in 32-byte steps, then DSB SY */
2:
    cmp     r0, r1
    bhs     3f
    mcr     p15, 0, r0, c7, c10, 1  /* DCCMVAC */
    add     r0, r0, #32
    b       2b
3:
    dsb     sy
    bx      lr

/* 16 KB zero-padded stack area emitted directly into hello.bin so it lies
 * completely inside the boot.img kernel pages, below the ramdisk/DTB. */
.section .stack_pad, "aw", %progbits
.balign 16
.global _stack_bottom
_stack_bottom:
    .space 16384
.balign 8
.global _stack_top
_stack_top:
