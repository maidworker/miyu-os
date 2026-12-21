ENTRY(payload_entry)
SECTIONS {
    . = 0x1000;
    .text : { *(.text .text.*) }
    .rodata : ALIGN(16) { *(.rodata .rodata.*) }
    .data : ALIGN(16) { *(.data .data.*) *(.got .got.plt) }
    .bss : ALIGN(64) { *(.bss .bss.*) *(COMMON) . = ALIGN(64); }
    /DISCARD/ : { *(.comment .note .note.* .eh_frame .eh_frame_hdr) }
}
