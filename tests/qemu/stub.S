#ifndef MB_W
#define MB_W 800
#define MB_H 600
#endif
.set MB_FLAGS, 0x00010007
.section .multiboot, "a"
.align 4
mb_header_start:
.long 0x1BADB002
.long MB_FLAGS
.long -(0x1BADB002 + MB_FLAGS)
.long mb_header_start
.long mb_header_start
.long __load_end
.long __bss_end
.long start32
.long 0
.long MB_W
.long MB_H
.long 32

.section .text32, "ax"
.code32
.global start32
start32:
    cli
    movl %ebx, %esi
    movl $0x130000, %esp
    movl $0x11a000, %edi
    movl $0x1000, %ecx
    xorl %eax, %eax
    rep stosl
    movl $0x11b003, 0x11a000
    movl $0x11c003, 0x11b000
    movl $0x11d003, 0x11b008
    movl $0x11e003, 0x11b010
    movl $0x11f003, 0x11b018
    movl $0x11c000, %edi
    movl $0x83, %eax
    movl $2048, %ecx
1:
    movl %eax, (%edi)
    addl $0x200000, %eax
    addl $8, %edi
    decl %ecx
    jnz 1b
    movl $0x11a000, %eax
    movl %eax, %cr3
    movl %cr4, %eax
    orl $0x20, %eax
    movl %eax, %cr4
    movl $0xC0000080, %ecx
    rdmsr
    orl $0x100, %eax
    wrmsr
    lgdt gdt_ptr
    movl %cr0, %eax
    orl $0x80000001, %eax
    movl %eax, %cr0
    ljmp $0x08, $start64

.code64
start64:
    movw $0x10, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss
    movl $0x130000, %esp
    movq %cr0, %rax
    andq $-5, %rax
    orq $2, %rax
    movq %rax, %cr0
    movq %cr4, %rax
    orq $0x600, %rax
    movq %rax, %cr4
    movl %esi, %edi
    call test_main
2:
    hlt
    jmp 2b

.section .rodata
.align 8
gdt:
    .quad 0
    .quad 0x00af9b000000ffff
    .quad 0x00cf93000000ffff
gdt_ptr:
    .word 23
    .long gdt
