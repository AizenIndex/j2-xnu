    .section __TEXT,__text,regular,pure_instructions
    .syntax unified
    .arm
    .globl __start
    .p2align 2
__start:
    /* Preserve caller AAPCS registers on caller stack (safe on phone SVC stack & QEMU) */
    push    {r4-r11, lr}
    mov     r4, r0                  /* ba_pa */
    mov     r10, r1                 /* magic: 0 on phone, 'QEMU' in QEMU test */
    mov     r5, sp                  /* caller SP (after push) */
    mrs     r6, cpsr
    mrc     p15, 0, r7, c1, c0, 0
    adr     r8, __start

    adr     r9, stack_pc_ref
stack_pc_ref:
    ldr     r12, L_stack_delta
    add     sp, r9, r12

    sub     sp, sp, #32
    str     r4, [sp, #0]            /* ba_pa */
    str     r8, [sp, #4]            /* entry_pc */
    str     r5, [sp, #8]            /* entry_sp */
    str     r6, [sp, #12]           /* entry_cpsr */
    str     r7, [sp, #16]           /* entry_sctlr */

    mov     r0, sp
    bl      _m2_stub_main

    movw    r0, #0x4D55
    movt    r0, #0x5145             /* 'QEMU' */
    cmp     r10, r0
    bne     1f
    mov     sp, r5
    pop     {r4-r11, pc}

1:
    wfe
    b       1b

    .p2align 2
L_stack_delta:
    .long   _stub_stack_top - stack_pc_ref

    .zerofill __DATA,__bss,_stub_stack,0x2000,3
    .globl _stub_stack_top
    .set _stub_stack_top, _stub_stack + 0x2000
