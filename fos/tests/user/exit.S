.section .text
.global _start
.type _start,@function
_start:
    mov $0, %rax          /* SYS_exit */
    mov $42, %rdi         /* expected exit status */
    int $0x80
1:  jmp 1b
.size _start, .-_start
