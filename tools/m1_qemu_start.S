    .syntax unified
    .arch armv7-a
    .arm
    .section .text.qhead, "ax", %progbits
    .globl _qemu_start
_qemu_start:
    cpsid   aif
    ldr     sp, =_qpanic_top
    cps     #0x17
    ldr     sp, =_qpanic_top
    cps     #0x1b
    ldr     sp, =_qpanic_top
    cps     #0x13
    ldr     sp, =_qmain_top

    adr     r0, q_vectors
    mcr     p15, 0, r0, c12, c0, 0
    isb
    bl      qemu_main
1:
    wfe
    b       1b

    .align 5
q_vectors:
    b       q_panic_rst
    b       q_panic_und
    b       q_panic_svc
    b       q_panic_pabt
    b       q_panic_dabt
    b       q_panic_rst
    b       q_panic_rst
    b       q_panic_rst

q_panic_rst:  sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #0; b q_common
q_panic_und:  sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #1; b q_common
q_panic_svc:  sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #2; b q_common
q_panic_pabt: sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #3; b q_common
q_panic_dabt: sub sp, sp, #88; stmib sp, {r0-r12}; mov r0, #4; b q_common

q_common:
    str     r0, [sp, #0]
    str     lr, [sp, #56]
    mrs     r1, spsr; str r1, [sp, #60]
    mrc     p15, 0, r1, c5, c0, 0; str r1, [sp, #64]
    mrc     p15, 0, r1, c6, c0, 0; str r1, [sp, #68]
    mrc     p15, 0, r1, c5, c0, 1; str r1, [sp, #72]
    mrc     p15, 0, r1, c6, c0, 2; str r1, [sp, #76]
    mrc     p15, 0, r1, c1, c0, 0; str r1, [sp, #80]
    add     r1, sp, #88; str r1, [sp, #84]
    mov     r0, sp
    bl      qemu_panic
    b       1b
