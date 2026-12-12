OUTPUT_FORMAT("elf32-littlearm")
OUTPUT_ARCH(arm)
ENTRY(_start)

SECTIONS
{
    . = 0x00000000;
    _image_start = .;

    .text : ALIGN(4) {
        KEEP(*(.text.head))
        *(.text*)
        *(.rodata*)
    }

    .data : ALIGN(4) {
        *(.data*)
    }

    .got : ALIGN(4) {
        _got_start = .;
        *(.got*)
        _got_end = .;
    }

    .bss : ALIGN(4) {
        _bss_start = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(8);
        _bss_end = .;
    }

    /* Dedicated zero-filled 24 KB PROGBITS stack region inside binary image:
     *   16 KB SVC main stack + 8 KB exception/panic stack */
    .stack_pad : ALIGN(8) {
        *(.stack_pad*)
    }

    _image_end = .;

    /DISCARD/ : {
        *(.ARM.exidx*)
        *(.ARM.extab*)
        *(.comment*)
        *(.note*)
    }
}
