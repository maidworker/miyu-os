ENTRY(start32)
SECTIONS {
    . = 0x100000;
    .multiboot : { *(.multiboot) }
    .text32 : { *(.text32) }
    .text : { *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data : { *(.data .data.*) }
    __load_end = .;
    . = 0x130000;
    .bss : ALIGN(4096) { *(.bss .bss.*) *(COMMON) }
    __bss_end = .;
    /DISCARD/ : { *(.comment .note .note.* .eh_frame) }
}
