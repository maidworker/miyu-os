.section .text
.code64
.extern fos_user_resume_rsp
.extern fos_user_exit_trampoline
.global fos_user_enter
.type fos_user_enter,@function
/* void fos_user_enter(uint64_t entry, uint64_t user_stack) */
fos_user_enter:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    movq %rsp, fos_user_resume_rsp(%rip)

    movw $0x2b, %ax
    movw %ax, %ds
    movw %ax, %es
    pushq $0x2b                 /* user SS */
    pushq %rsi                  /* user RSP */
    pushfq
    popq %rax
    orq $0x200, %rax            /* enable interrupts in user mode */
    pushq %rax
    pushq $0x33                 /* user CS */
    pushq %rdi                  /* user RIP */
    iretq
.size fos_user_enter, .-fos_user_enter

.global fos_user_exit_trampoline
.type fos_user_exit_trampoline,@function
fos_user_exit_trampoline:
    movw $0x10, %ax
    movw %ax, %ds
    movw %ax, %es
    movq fos_user_resume_rsp(%rip), %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
.size fos_user_exit_trampoline, .-fos_user_exit_trampoline

.section .bss
.align 8
.global fos_user_resume_rsp
fos_user_resume_rsp:
    .quad 0
