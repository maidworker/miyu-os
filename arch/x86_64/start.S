.section .text
.code64
.global fos_run_on_stack
.type fos_run_on_stack,@function
fos_run_on_stack:
    cli
    movq %rsi, %rsp
    xorl %ebp, %ebp
    sti
    call *%rdi
1:
    hlt
    jmp 1b
.size fos_run_on_stack, .-fos_run_on_stack
