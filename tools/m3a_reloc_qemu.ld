OUTPUT_FORMAT("elf32-littlearm")
OUTPUT_ARCH(arm)
ENTRY(_qemu_reloc_start)

SECTIONS
{
    . = 0x41000000;
    .text : ALIGN(16) {
        KEEP(*(.text.qhead))
        *(.text*)
        *(.rodata*)
    }
    . = ALIGN(16384);
    _qemu_ttbr0 = .;
    . += 0x4000;
    . = ALIGN(16);
    . += 0x4000;
    _qemu_stack_top = .;
}
