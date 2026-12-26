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
    uint64_t kernel_stack_base;
    uint64_t *saved_frame;
    uint8_t fp_state[1024] __attribute__((aligned(64)));
} FosProcess;

int fos_process_load_elf(const void *image, size_t size, FosProcess *out);
int fos_process_run_elf_bytes(const void *image, size_t size);
int fos_process_run_elf_api(const void *image, size_t size);
int fos_process_spawn_elf(const void *image, size_t size);
int fos_process_spawn_elf_api(const void *image, size_t size);
uint64_t *fos_process_schedule(uint64_t *frame, int force);
void fos_process_syscall(uint64_t *frame);
void fos_process_fault(uint64_t vector, uint64_t *frame);
