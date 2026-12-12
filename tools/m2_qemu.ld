OUTPUT_FORMAT("elf32-littlearm")
OUTPUT_ARCH(arm)
ENTRY(_qemu_mmu_start)

SECTIONS
{
    . = 0x40010000;
    .text : ALIGN(16) {
        KEEP(*(.text.qhead))
        *(.text*)
        *(.rodata*)
    }
    .data : ALIGN(16) { *(.data*) }
    .got  : ALIGN(4)  { _got_start = .; *(.got*); _got_end = .; }
    .bss  : ALIGN(16) { _bss_start = .; *(.bss*) *(COMMON) _bss_end = .; }
    . = ALIGN(16384);
    _qemu_ttbr0 = .;
    . += 0x4000;
    . = ALIGN(16);
    . += 0x4000;
    _qemu_stack_top = .;
    _image_end = .;
}
