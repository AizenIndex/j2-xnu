    .syntax unified
    .arch armv7-a
    .arm
    .section .text.qhead, "ax", %progbits
    .globl _qemu_mmu_start
_qemu_mmu_start:
    cpsid   aif
    ldr     sp, =_qemu_stack_top

    /* Build a short-descriptor L1 page table at _qemu_ttbr0 modeling SM-J200G:
     * - 0x09000000 (PL011 UART): Strongly-Ordered T0C0B0X0 (or Device)
     * - 0x40000000..0x41FFFFFF (Code/PT): Strongly-Ordered T0C0B0X0 (like 20008000 on J2!)
     * - 0x42000000..0x42FFFFFF (fake FB): Normal Write-Through T0C1B0X0 (like 57E05000 on J2!)
     * - 0x43000000..0x43FFFFFF (WB scratch): Normal Write-Back WA T1C1B1X0
     */
    ldr     r0, =_qemu_ttbr0
    mov     r1, #0
    mov     r2, #4096
1:
    str     r1, [r0], #4
    subs    r2, r2, #1
    bne     1b

    ldr     r0, =_qemu_ttbr0
    /* 0x090: ID Strongly-Ordered, AP=3 (bits 11:10=11 -> 0xC00), type=2 */
    movw    r1, #0x0C02
    movt    r1, #0x0900
    str     r1, [r0, #(0x090 * 4)]

    /* 0x400..0x41F: ID Strongly-Ordered, AP=3, XN=0 */
    movw    r3, #0x0C02
    mov     r2, #0x400
2:
    lsl     r1, r2, #20
    orr     r1, r1, r3
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x420
    blo     2b

    /* 0x420..0x42F: ID Write-Through T0C1B0X0 (bit 3=C=1, 0x0C0A) */
    movw    r3, #0x0C0A
    mov     r2, #0x420
3:
    lsl     r1, r2, #20
    orr     r1, r1, r3
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x430
    blo     3b

    /* 0x430..0x43F: ID Write-Back WA T1C1B1X0 (bit 12=TEX0, bit 3=C, bit 2=B -> 0x1C0E) */
    movw    r3, #0x1C0E
    mov     r2, #0x430
4:
    lsl     r1, r2, #20
    orr     r1, r1, r3
    str     r1, [r0, r2, lsl #2]
    add     r2, r2, #1
    cmp     r2, #0x440
    blo     4b

    /* Configure MMU like S-Boot: TTBCR=0, DACR=0xFFFFFFFF, TTBR0, clean+invalidate caches, enable M/A/C/Z/I */
    mov     r1, #0
    mcr     p15, 0, r1, c2, c0, 2   /* TTBCR = 0 */
    mvn     r1, #0
    mcr     p15, 0, r1, c3, c0, 0   /* DACR = 0xFFFFFFFF */
    mcr     p15, 0, r0, c2, c0, 0   /* TTBR0 */
    mov     r1, #0
    mcr     p15, 0, r1, c8, c7, 0   /* TLBIALL */
    mcr     p15, 0, r1, c7, c5, 0   /* ICIALLU */
    mcr     p15, 0, r1, c7, c5, 6   /* BPIALL */
    dsb     sy
    isb

    mrc     p15, 0, r1, c1, c0, 0
    movw    r2, #0x1807             /* M=1, A=1, C=1, Z=1, I=1 */
    orr     r1, r1, r2
    bic     r1, r1, #(1 << 28)      /* TRE = 0 */
    mcr     p15, 0, r1, c1, c0, 0
    dsb     sy
    isb

    bl      qemu_m1b_main

halt:
    wfe
    b       halt

    .section .rodata
    .align 4
    .globl j2_dtb_blob
j2_dtb_blob:
    .incbin "j2_fdt.dtb"
    .globl j2_dtb_blob_end
j2_dtb_blob_end:
