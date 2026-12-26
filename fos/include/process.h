#pragma once
#include <stdint.h>
#include <stddef.h>

typedef struct {
    uint64_t cr3;
    uint64_t entry;
    uint64_t user_stack;
    uint64_t kernel_stack_top;
    uint64_t pid;
    uint32_t state;
    int32_t exit_code;
} FosProcess;

int fos_process_load_elf(const void *image, size_t size, FosProcess *out);
int fos_process_run_elf_bytes(const void *image, size_t size);
int fos_process_run_elf_api(const void *image, size_t size);
void fos_process_syscall(uint64_t *frame);
void fos_process_fault(uint64_t vector, uint64_t *frame);
