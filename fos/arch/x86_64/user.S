.section .text
.code64
.extern fos_user_resume_rsp
.extern fos_user_exit_trampoline
.global fos_user_start
.type fos_user_start,@function
/* void fos_user_start(uint64_t *interrupt_frame); save the kernel continuation,
   then enter the first scheduled task through the same iret frame used by IRQs. */
fos_user_start:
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
    movq %rdi, %rsp
    jmp fos_irq_restore
.size fos_user_start, .-fos_user_start

/* IRQ dispatch may select a different task's saved frame. */
.global fos_irq_restore
.type fos_irq_restore,@function
fos_irq_restore:
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %r11
    popq %r10
    popq %r9
    popq %r8
    popq %rbp
    popq %rdi
    popq %rsi
    popq %rdx
    popq %rcx
    popq %rbx
    popq %rax
    addq $16, %rsp
    iretq
.size fos_irq_restore, .-fos_irq_restore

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
