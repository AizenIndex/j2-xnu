    .syntax unified
    .arch armv7-a
    .arm
    .section .text.qhead, "ax", %progbits
    .globl _qemu_mmu_start
_qemu_mmu_start:
    cpsid   aif
    ldr     sp, =_qemu_stack_top

    ldr     r0, =_qemu_ttbr0
    mov     r1, #0
    mov     r2, #4096
1:
    str     r1, [r0], #4
    subs    r2, r2, #1
    bne     1b

    ldr     r0, =_qemu_ttbr0
    /* 0x090: PL011 UART SO */
    movw    r1, #0x0C02
    movt    r1, #0x0900
    str     r1, [r0, #(0x090 * 4)]

    /* 0x400..0x41F: Strongly-Ordered T0C0B0X0 */
    movw    r3, #0x0C02
    mov     r2, #0x400
2:
    lsl     r1, r2, #20
    orr     r1, r1, r3
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x420
    blo     2b

    /* 0x420..0x42F & 0x440..0x4FF: Write-Through T0C1B0X0 */
    movw    r3, #0x0C0A
    mov     r2, #0x420
3:
    lsl     r1, r2, #20
    orr     r1, r1, r3
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x430
    blo     3b

    movw    r3, #0x1C0E
    mov     r2, #0x430
4:
    lsl     r1, r2, #20
    orr     r1, r1, r3
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x440
    blo     4b

    movw    r3, #0x0C0A
    mov     r2, #0x440
5:
    lsl     r1, r2, #20
    orr     r1, r1, r3
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x500
    blo     5b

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
    movw    r2, #0x1805             /* M=1, C=1, Z=1, I=1 (A=0 like m2_start.S) */
    orr     r1, r1, r2
    bic     r1, r1, #2              /* ensure SCTLR.A = 0 */
    bic     r1, r1, #(1 << 28)
    mcr     p15, 0, r1, c1, c0, 0
    dsb     sy
    isb

    bl      qemu_m2_main

halt:
    wfe
    b       halt

    .section .rodata
    .align 4
    .globl stub_macho_blob
stub_macho_blob:
    .incbin "m2-stub.macho"
    .globl stub_macho_blob_end
stub_macho_blob_end:
