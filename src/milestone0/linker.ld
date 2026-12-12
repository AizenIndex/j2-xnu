OUTPUT_FORMAT("elf32-littlearm")
OUTPUT_ARCH(arm)
ENTRY(_start)

SECTIONS
{
    . = 0x00000000;

    .text : ALIGN(4) {
        *(.text.head)
        *(.text*)
        *(.rodata*)
    }

    .data : ALIGN(4) {
        *(.data*)
    }

    .bss (NOLOAD) : ALIGN(16) {
        _bss_start = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(16);
        _bss_end = .;
    }

    /* 16 KB zero-filled stack region emitted directly into hello.bin */
    .stack_pad : ALIGN(16) {
        *(.stack_pad*)
    }

    . = ALIGN(8);
    _image_end = .;

    /DISCARD/ : {
        *(.ARM.exidx*)
        *(.ARM.extab*)
        *(.comment*)
        *(.note*)
    }
}
