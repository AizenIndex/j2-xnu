OUTPUT_FORMAT("elf32-littlearm")
OUTPUT_ARCH(arm)
ENTRY(_qemu_start)

SECTIONS
{
    . = 0x40010000;
    .text : ALIGN(4) {
        KEEP(*(.text.qhead))
        *(.text*)
        *(.rodata*)
    }
    .data : ALIGN(4) { *(.data*) }
    .bss : ALIGN(8) {
        _qbss_start = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(8);
        _qbss_end = .;
    }
    . = ALIGN(16);
    . += 0x4000;
    _qmain_top = .;
    . += 0x2000;
    _qpanic_top = .;
}
