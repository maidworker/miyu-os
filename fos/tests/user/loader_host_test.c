#include "boot.h"
#include "process.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char pages[256 * 4096] __attribute__((aligned(4096)));
static size_t page_at;
static unsigned maps;
static uint64_t map_flags[64];
static uint64_t map_va[64], map_pa[64];

void *fos_phys_alloc_pages(size_t count) {
    if (!count || page_at + count * 4096 > sizeof pages) return NULL;
    void *p = pages + page_at;
    page_at += count * 4096;
    memset(p, 0, count * 4096);
    return p;
}
void *fos_phys_alloc_page(void) { return fos_phys_alloc_pages(1); }
void fos_phys_free_page(void *page) { (void)page; }
int fos_vmm_destroy_space(uint64_t root) { return root != 0; }
uint64_t fos_vmm_create_space(void) { return 0x2000; }
int fos_vmm_map_in(uint64_t root, uint64_t va, uint64_t pa, uint64_t flags) {
    if (root != 0x2000 || (va & 4095) || (pa & 4095) || maps >= 64) return 0;
    map_flags[maps] = flags; map_va[maps] = va; map_pa[maps] = pa; ++maps;
    return 1;
}
uint64_t fos_vmm_active_root(void) { return 0x1000; }
uint64_t fos_vmm_user_translate(uint64_t root, uint64_t va, int write_access) {
    if (root != 0x2000 || va >= 0x0000800000000000ull) return 0;
    for (unsigned i = 0; i < maps; ++i) {
        if ((map_va[i] & ~4095ull) == (va & ~4095ull) && (map_flags[i] & 4) &&
            (!write_access || (map_flags[i] & 2))) return map_pa[i] + (va & 4095ull);
    }
    return 0;
}
uint64_t fos_timer_ticks(void) { return 0; }
int fos_vmm_switch_space(uint64_t root) { return root != 0; }
void fos_tss_set_rsp0(uint64_t top) { (void)top; }
uint64_t fos_cpu_xsave_mask(void) { return 0; }
size_t fos_cpu_xsave_size(void) { return 512; }
void *fos_stack_top(void) { return (void *)0x800000; }
static unsigned simulated_switches;
static int scheduler_sim_error;
void fos_user_exit_trampoline(void) {}
void fos_user_start(uint64_t *frame) {
    uint64_t *current = fos_process_schedule(frame, 1); /* timer preemption */
    if (!current || current == frame) { scheduler_sim_error = 1; return; }
    ++simulated_switches;
    for (unsigned step = 0; step < 16; ++step) {
        current[14] = 39; /* getpid */
        fos_process_syscall(current);
        uint64_t pid = current[14];
        current[14] = 60; /* exit with PID as the test status */
        current[9] = pid;
        fos_process_syscall(current);
        uint64_t *next = fos_process_schedule(current, 0);
        if (!next) { scheduler_sim_error = 1; return; }
        if (next[17] == (uint64_t)(uintptr_t)fos_user_exit_trampoline) {
            if (next[18] != 0x08) scheduler_sim_error = 1;
            return;
        }
        if (next == current) { scheduler_sim_error = 1; return; }
        ++simulated_switches;
        current = next;
    }
    scheduler_sim_error = 1;
}
uint64_t fos_user_resume_rsp;

int main(int argc, char **argv) {
    if (argc < 2 || argc > 3) return 2;
    FILE *f = fopen(argv[1], "rb");
    if (!f) return 3;
    fseek(f, 0, SEEK_END); long length = ftell(f); rewind(f);
    if (length <= 0) return 4;
    unsigned char *image = malloc((size_t)length);
    if (!image || fread(image, 1, (size_t)length, f) != (size_t)length) return 5;
    fclose(f);
    FosProcess p;
    if (!fos_process_load_elf(image, (size_t)length, &p)) return 6;
    int pie = argc == 3 && !strcmp(argv[2], "pie");
    if (p.entry != (pie ? 0x40000100ull : 0x400000ull) || p.state != 1 || p.pid != 1 || !p.cr3 || !p.kernel_stack_top) return 7;
    if (maps < 9) return 8; /* at least one PT_LOAD page, eight user stack pages */
    int saw_user = 0, saw_exec = 0, saw_stack_nx = 0;
    for (unsigned i = 0; i < maps; ++i) {
        if (map_flags[i] & 4) saw_user = 1;
        if ((map_flags[i] & 4) && !(map_flags[i] & (1ull << 63)) && !(map_flags[i] & 2)) saw_exec = 1;
        if ((map_flags[i] & 4) && (map_flags[i] & 2) && (map_flags[i] & (1ull << 63))) saw_stack_nx = 1;
    }
    if (!saw_user || !saw_exec || !saw_stack_nx) return 9;
    if (pie) {
        uint64_t physical = fos_vmm_user_translate(p.cr3, 0x40001380ull, 0);
        if (!physical || *(uint64_t *)(uintptr_t)physical != 0x40001234ull) return 10;
    }
    int pid2 = fos_process_spawn_elf(image, (size_t)length);
    int pid3 = fos_process_spawn_elf(image, (size_t)length);
    if (pid2 != 2 || pid3 != 3) return 11; /* multiple independent process images can be queued */
    int run_status = fos_process_run_elf_bytes(image, (size_t)length);
    if (run_status != 4 || scheduler_sim_error || simulated_switches < 3) return 12;
    printf("ELF loader + scheduler host test: PASS (%u mappings, entry 0x%llx; queued pids %d,%d; preemptive switches %u)\n",
           maps, (unsigned long long)p.entry, pid2, pid3, simulated_switches);
    free(image);
    return 0;
}
