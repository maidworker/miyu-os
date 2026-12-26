.section .text
.code64
.extern fos_irq_dispatch

.macro IRQ_STUB name, vector
.global \name
.type \name,@function
\name:
    pushq $0
    pushq $\vector
    jmp fos_irq_common
.endm

IRQ_STUB fos_irq0, 32
IRQ_STUB fos_irq1, 33
IRQ_STUB fos_irq12, 44
IRQ_STUB fos_irq128, 128

.macro EXC_NOERR vector
.global fos_exception_\vector
.type fos_exception_\vector,@function
fos_exception_\vector:
    pushq $0
    pushq $\vector
    jmp fos_irq_common
.endm

.macro EXC_ERR vector
.global fos_exception_\vector
.type fos_exception_\vector,@function
fos_exception_\vector:
    pushq $\vector
    jmp fos_irq_common
.endm

EXC_NOERR 0
EXC_NOERR 1
EXC_NOERR 2
EXC_NOERR 3
EXC_NOERR 4
EXC_NOERR 5
EXC_NOERR 6
EXC_NOERR 7
EXC_ERR 8
EXC_NOERR 9
EXC_ERR 10
EXC_ERR 11
EXC_ERR 12
EXC_ERR 13
EXC_ERR 14
EXC_NOERR 15
EXC_NOERR 16
EXC_ERR 17
EXC_NOERR 18
EXC_NOERR 19
EXC_NOERR 20
EXC_ERR 21
EXC_NOERR 22
EXC_NOERR 23
EXC_NOERR 24
EXC_NOERR 25
EXC_NOERR 26
EXC_NOERR 27
EXC_NOERR 28
EXC_ERR 29
EXC_ERR 30
EXC_NOERR 31

.global fos_irq_common
.type fos_irq_common,@function
fos_irq_common:
    cld
    pushq %rax
    pushq %rbx
    pushq %rcx
    pushq %rdx
    pushq %rsi
    pushq %rdi
    pushq %rbp
    pushq %r8
    pushq %r9
    pushq %r10
    pushq %r11
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    movq %rsp, %r12
    movq 120(%r12), %rdi
    movq %r12, %rsi
    andq $-16, %rsp
    call fos_irq_dispatch
    movq %rax, %rsp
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
.size fos_irq_common, .-fos_irq_common
