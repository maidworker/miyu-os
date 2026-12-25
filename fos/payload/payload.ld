ENTRY(payload_entry)
SECTIONS {
    . = 0x1000;
    .text : { *(.text .text.*) }
    .rodata : ALIGN(16) { *(.rodata .rodata.*) }
    .init_array : ALIGN(8) {
        PROVIDE_HIDDEN(__init_array_start = .);
        KEEP(*(SORT_BY_INIT_PRIORITY(.init_array.*) SORT_BY_INIT_PRIORITY(.ctors.*)))
        KEEP(*(.init_array .ctors))
        PROVIDE_HIDDEN(__init_array_end = .);
    }
    .data : ALIGN(16) { *(.data .data.*) *(.got .got.plt) }
    .bss : ALIGN(64) { *(.bss .bss.*) *(COMMON) . = ALIGN(64); }
    /DISCARD/ : { *(.comment .note .note.* .eh_frame .eh_frame_hdr) }
}
