#include "boot.h"
#include "process.h"
#include <stdint.h>
#include <stddef.h>
#include <string.h>

#define PAGE 4096ull
#define USER 0x004ull
#define WRITE 0x002ull
#define NX (1ull << 63)
#define PF_X 1u
#define PF_W 2u
#define PT_LOAD 1u
#define PT_DYNAMIC 2u
#define ET_EXEC 2u
#define ET_DYN 3u
#define EM_X86_64 62u
#define USER_MIN 0x10000ull
#define USER_LIMIT 0x0000800000000000ull
#define USER_STACK_BASE 0x00007fffffe00000ull
#define USER_STACK_PAGES 8u
#define KERNEL_STACK_PAGES 4u
#define ET_DYN_BASE 0x0000000040000000ull
#define DT_NULL 0
#define DT_NEEDED 1
#define DT_PLTRELSZ 2
#define DT_RELA 7
#define DT_RELASZ 8
#define DT_RELAENT 9
#define DT_JMPREL 23
#define DT_PLTREL 20
#define R_X86_64_RELATIVE 8u
#define ENOSYS 38
#define EFAULT 14
#define EINVAL 22
#define EIO 5
#define MAX_WRITE 4096u
#define MAX_PROCESSES 16u

struct __attribute__((packed)) elf64_ehdr {
    unsigned char ident[16];
    uint16_t type, machine;
    uint32_t version;
    uint64_t entry, phoff, shoff;
    uint32_t flags;
    uint16_t ehsize, phentsize, phnum, shentsize, shnum, shstrndx;
};
struct __attribute__((packed)) elf64_phdr {
    uint32_t type, flags;
    uint64_t offset, vaddr, paddr, filesz, memsz, align;
};
struct __attribute__((packed)) elf64_dyn { int64_t tag; uint64_t value; };
struct __attribute__((packed)) elf64_rela { uint64_t offset, info; int64_t addend; };
struct FosTimespec { int64_t seconds, nanoseconds; };

static FosProcess process_table[MAX_PROCESSES];
static FosProcess *active_process;
static uint64_t next_pid = 1;
static uint64_t kernel_root;
static int current_slot = -1;
static int scheduler_started;
static int reschedule_requested;
static uint64_t scheduler_return_stack;
static uint8_t kernel_fp_state[1024] __attribute__((aligned(64)));
static uint64_t fp_state_mask;
extern void fos_user_start(uint64_t *frame);
extern void fos_user_exit_trampoline(void);

static int range_ok(uint64_t start, uint64_t length, uint64_t limit) {
    return length <= limit && start <= limit - length;
}
static int user_range(uint64_t start, uint64_t length) {
    return start >= USER_MIN && range_ok(start, length, USER_LIMIT);
}
static int map_zeroed(uint64_t root, uint64_t va, uint64_t flags) {
    void *page = fos_phys_alloc_page();
    if (!page) return 0;
    return fos_vmm_map_in(root, va, (uint64_t)(uintptr_t)page, flags);
}
static uint64_t translate(uint64_t root, uint64_t va, int write_access) {
    return fos_vmm_user_translate(root, va, write_access);
}
static int copy_user_in(uint64_t root, void *dst, uint64_t src, size_t length) {
    uint8_t *out = (uint8_t *)dst;
    while (length) {
        uint64_t physical = translate(root, src, 0);
        if (!physical) return 0;
        size_t chunk = PAGE - (size_t)(src & (PAGE - 1u));
        if (chunk > length) chunk = length;
        memcpy(out, (const void *)(uintptr_t)physical, chunk);
        out += chunk; src += chunk; length -= chunk;
    }
    return 1;
}
static int copy_user_out(uint64_t root, uint64_t dst, const void *src, size_t length) {
    const uint8_t *in = (const uint8_t *)src;
    while (length) {
        uint64_t physical = translate(root, dst, 1);
        if (!physical) return 0;
        size_t chunk = PAGE - (size_t)(dst & (PAGE - 1u));
        if (chunk > length) chunk = length;
        memcpy((void *)(uintptr_t)physical, in, chunk);
        in += chunk; dst += chunk; length -= chunk;
    }
    return 1;
}
static void debug_putc(char c) {
    __asm__ volatile("outb %0, $0xe9" :: "a"((uint8_t)c));
}

static void fp_state_save(void *state) {
    if (fp_state_mask) {
        uint32_t lo = (uint32_t)fp_state_mask, hi = (uint32_t)(fp_state_mask >> 32);
        __asm__ volatile("xsave64 (%0)" :: "r"(state), "a"(lo), "d"(hi) : "memory");
    } else {
        __asm__ volatile("fxsave64 (%0)" :: "r"(state) : "memory");
    }
}

static void fp_state_restore(const void *state) {
    if (fp_state_mask) {
        uint32_t lo = (uint32_t)fp_state_mask, hi = (uint32_t)(fp_state_mask >> 32);
        __asm__ volatile("xrstor64 (%0)" :: "r"(state), "a"(lo), "d"(hi) : "memory");
    } else {
        __asm__ volatile("fxrstor64 (%0)" :: "r"(state) : "memory");
    }
}

static void fp_state_initialize(void *state) {
    uint8_t saved[1024] __attribute__((aligned(64)));
    memset(state, 0, 1024);
    fp_state_save(saved);
    uint32_t mxcsr = 0x1f80;
    __asm__ volatile("fninit\n\tldmxcsr %0" :: "m"(mxcsr) : "memory");
    fp_state_save(state);
    fp_state_restore(saved);
}

/* Supports static ET_EXEC and self-contained PIE (ET_DYN) using RELATIVE
   relocations. DT_NEEDED and PLT relocations are rejected rather than ignored. */
int fos_process_load_elf(const void *image, size_t size, FosProcess *out) {
    if (!image || !out || size < sizeof(struct elf64_ehdr)) return 0;
    const uint8_t *bytes = (const uint8_t *)image;
    const struct elf64_ehdr *eh = (const struct elf64_ehdr *)image;
    if (eh->ident[0] != 0x7f || eh->ident[1] != 'E' || eh->ident[2] != 'L' || eh->ident[3] != 'F' ||
        eh->ident[4] != 2 || eh->ident[5] != 1 || eh->ident[6] != 1 ||
        (eh->type != ET_EXEC && eh->type != ET_DYN) ||
        eh->machine != EM_X86_64 || eh->version != 1 || eh->ehsize != sizeof(*eh) ||
        eh->phentsize != sizeof(struct elf64_phdr) || eh->phnum == 0 || eh->phnum > 128 ||
        !range_ok(eh->phoff, (uint64_t)eh->phnum * eh->phentsize, size)) return 0;

    const uint64_t bias = eh->type == ET_DYN ? ET_DYN_BASE : 0;
    if (eh->entry > UINT64_MAX - bias) return 0;
    uint64_t root = fos_vmm_create_space();
    if (!root) return 0;
    int entry_executable = 0;
    const struct elf64_phdr *ph = (const struct elf64_phdr *)(bytes + eh->phoff);
    const struct elf64_phdr *dynamic = 0;

    for (uint16_t n = 0; n < eh->phnum; ++n) {
        if (ph[n].type == PT_DYNAMIC) dynamic = &ph[n];
        if (ph[n].type != PT_LOAD) continue;
        if (ph[n].memsz < ph[n].filesz || !range_ok(ph[n].offset, ph[n].filesz, size) ||
            ((ph[n].offset ^ ph[n].vaddr) & (PAGE - 1u)) ||
            ph[n].memsz == 0 || ph[n].vaddr > UINT64_MAX - bias ||
            !user_range(ph[n].vaddr + bias, ph[n].memsz) ||
            ph[n].vaddr + bias + ph[n].memsz >= USER_STACK_BASE ||
            (ph[n].align > 1 && ((ph[n].align & (ph[n].align - 1u)) ||
             ((ph[n].vaddr - ph[n].offset) & (ph[n].align - 1u))))) return 0;

        uint64_t seg_start = ph[n].vaddr + bias;
        uint64_t seg_end = seg_start + ph[n].memsz;
        if ((ph[n].flags & PF_X) && eh->entry + bias >= seg_start && eh->entry + bias < seg_end)
            entry_executable = 1;
        uint64_t first = seg_start & ~(PAGE - 1u);
        uint64_t end = (seg_end + PAGE - 1u) & ~(PAGE - 1u);
        uint64_t flags = USER | ((ph[n].flags & PF_W) ? WRITE : 0) | ((ph[n].flags & PF_X) ? 0 : NX);
        for (uint64_t va = first; va < end; va += PAGE) {
            void *frame = fos_phys_alloc_page();
            if (!frame || !fos_vmm_map_in(root, va, (uint64_t)(uintptr_t)frame, flags)) return 0;
            uint64_t copy_start = va > seg_start ? va : seg_start;
            uint64_t file_end = seg_start + ph[n].filesz;
            uint64_t copy_end = va + PAGE < file_end ? va + PAGE : file_end;
            if (copy_end > copy_start) {
                uint64_t source = ph[n].offset + (copy_start - seg_start);
                memcpy((uint8_t *)frame + (copy_start - va), bytes + source, (size_t)(copy_end - copy_start));
            }
        }
    }
    if (!entry_executable) return 0;

    if (eh->type == ET_DYN && dynamic) {
        if (dynamic->filesz > dynamic->memsz || dynamic->filesz % sizeof(struct elf64_dyn) ||
            !range_ok(dynamic->offset, dynamic->filesz, size)) return 0;
        uint64_t rela_va = 0, rela_size = 0, rela_ent = sizeof(struct elf64_rela);
        uint64_t plt_size = 0, jmprel = 0, needed = 0;
        const struct elf64_dyn *dyn = (const struct elf64_dyn *)(bytes + dynamic->offset);
        size_t count = (size_t)(dynamic->filesz / sizeof(*dyn));
        int terminated = 0;
        for (size_t i = 0; i < count; ++i) {
            if (dyn[i].tag == DT_NULL) { terminated = 1; break; }
            if (dyn[i].tag == DT_NEEDED) needed++;
            else if (dyn[i].tag == DT_RELA) rela_va = dyn[i].value;
            else if (dyn[i].tag == DT_RELASZ) rela_size = dyn[i].value;
            else if (dyn[i].tag == DT_RELAENT) rela_ent = dyn[i].value;
            else if (dyn[i].tag == DT_PLTRELSZ) plt_size = dyn[i].value;
            else if (dyn[i].tag == DT_JMPREL) jmprel = dyn[i].value;
        }
        if (!terminated || needed || plt_size || jmprel ||
            (rela_size && (!rela_va || rela_ent != sizeof(struct elf64_rela) ||
             rela_size % sizeof(struct elf64_rela)))) return 0;
        if (rela_size) {
            if (rela_va > UINT64_MAX - bias) return 0;
            uint64_t table = rela_va + bias;
            if (!user_range(table, rela_size)) return 0;
            for (uint64_t off = 0; off < rela_size; off += sizeof(struct elf64_rela)) {
                struct elf64_rela rela;
                if (!copy_user_in(root, &rela, table + off, sizeof(rela))) return 0;
                uint32_t type = (uint32_t)rela.info;
                uint32_t symbol = (uint32_t)(rela.info >> 32);
                if (type != R_X86_64_RELATIVE || symbol != 0 || rela.offset > UINT64_MAX - bias)
                    return 0;
                uint64_t target = rela.offset + bias;
                if (!user_range(target, sizeof(uint64_t))) return 0;
                uint64_t value = bias + (uint64_t)rela.addend;
                if (!copy_user_out(root, target, &value, sizeof(value))) return 0;
            }
        }
    } else if (eh->type == ET_DYN) {
        return 0;
    }

    for (unsigned i = 0; i < USER_STACK_PAGES; ++i)
        if (!map_zeroed(root, USER_STACK_BASE + (uint64_t)i * PAGE, USER | WRITE | NX)) return 0;
    uint8_t *kernel_stack = (uint8_t *)fos_phys_alloc_pages(KERNEL_STACK_PAGES);
    if (!kernel_stack) return 0;
    uint64_t kernel_base = (uint64_t)(uintptr_t)kernel_stack;

    memset(out, 0, sizeof(*out));
    fp_state_initialize(out->fp_state);
    out->cr3 = root;
    out->entry = eh->entry + bias;
    out->user_stack = USER_STACK_BASE + (uint64_t)USER_STACK_PAGES * PAGE - 16;
    out->kernel_stack_base = kernel_base;
    out->kernel_stack_top = kernel_base + (uint64_t)KERNEL_STACK_PAGES * PAGE;
    out->pid = next_pid++;
    out->state = 1;
    return 1;
}

static int find_next_runnable(int from) {
    for (unsigned step = 1; step <= MAX_PROCESSES; ++step) {
        unsigned index = (unsigned)(from + (int)step + (int)MAX_PROCESSES) % MAX_PROCESSES;
        if (process_table[index].state == 1 && process_table[index].saved_frame)
            return (int)index;
    }
    return -1;
}

int fos_process_spawn_elf(const void *image, size_t size) {
    if (scheduler_started) return -1;
    unsigned slot;
    for (slot = 0; slot < MAX_PROCESSES; ++slot)
        if (process_table[slot].state == 0) break;
    if (slot == MAX_PROCESSES) return -1;

    FosProcess process;
    if (!fos_process_load_elf(image, size, &process)) return -1;
    uint64_t *frame = (uint64_t *)(uintptr_t)(process.kernel_stack_top - 22u * sizeof(uint64_t));
    memset(frame, 0, 22u * sizeof(uint64_t));
    frame[15] = 32; /* synthetic timer vector; not consumed by iret */
    frame[16] = 0;
    frame[17] = process.entry;
    frame[18] = 0x33; /* user code selector */
    frame[19] = 0x202; /* IF=1, reserved bit */
    frame[20] = process.user_stack;
    frame[21] = 0x2b; /* user data selector */
    process.saved_frame = frame;
    process.state = 1;
    process_table[slot] = process;
    return (int)process.pid;
}

uint64_t *fos_process_schedule(uint64_t *frame, int force) {
    if (!scheduler_started || !frame) return frame;
    if (active_process && (frame[18] & 3ull) == 3ull) {
        fp_state_save(active_process->fp_state);
        if (active_process->state == 1) active_process->saved_frame = frame;
    }

    if (!force && active_process && active_process->state == 1 && !reschedule_requested)
        return frame;
    reschedule_requested = 0;

    int next = find_next_runnable(current_slot);
    if (next < 0) {
        if (active_process && active_process->state == 1) return frame;

        /* No user task remains. Return through the saved kernel continuation.
           The current task stack is still mapped in the shared kernel half. */
        scheduler_started = 0;
        active_process = 0;
        current_slot = -1;
        (void)fos_vmm_switch_space(kernel_root);
        fos_tss_set_rsp0(scheduler_return_stack);
        fp_state_restore(kernel_fp_state);
        frame[17] = (uint64_t)(uintptr_t)fos_user_exit_trampoline;
        frame[18] = 0x08;
        frame[19] = 0x202;
        frame[14] = 0;
        return frame;
    }

    if (next == current_slot) return frame;
    FosProcess *selected = &process_table[next];
    if (!fos_vmm_switch_space(selected->cr3)) {
        selected->state = 2;
        selected->exit_code = -5;
        return fos_process_schedule(frame, 1);
    }
    current_slot = next;
    active_process = selected;
    fos_tss_set_rsp0(selected->kernel_stack_top);
    fp_state_restore(selected->fp_state);
    return selected->saved_frame;
}

void fos_process_syscall(uint64_t *frame) {
    if (!frame || !active_process || active_process->state != 1) return;
    uint64_t number = frame[14];
    uint64_t root = active_process->cr3;
    if (number == 0 || number == 60 || number == 231) { /* read is not yet wired; exit / exit_group */
        if (number == 0) { frame[14] = (uint64_t)-(int64_t)ENOSYS; return; }
        active_process->exit_code = (int32_t)frame[9];
        active_process->state = 2;
        reschedule_requested = 1;
        frame[14] = 0;
    } else if (number == 1) { /* write(fd, buf, count), stdout/stderr via debugcon */
        uint64_t fd = frame[9], address = frame[10], count = frame[11];
        if (fd != 1 && fd != 2) { frame[14] = (uint64_t)-(int64_t)EIO; return; }
        if (count > MAX_WRITE || !user_range(address, count)) {
            frame[14] = (uint64_t)-(int64_t)EFAULT; return;
        }
        char buffer[MAX_WRITE];
        if (!copy_user_in(root, buffer, address, (size_t)count)) {
            frame[14] = (uint64_t)-(int64_t)EFAULT; return;
        }
        for (uint64_t i = 0; i < count; ++i) debug_putc(buffer[i]);
        frame[14] = count;
    } else if (number == 39 || number == 186) { /* getpid / gettid */
        frame[14] = active_process->pid;
    } else if (number == 102 || number == 104 || number == 107 || number == 108) {
        frame[14] = 0; /* single-user root identity */
    } else if (number == 228) { /* clock_gettime(CLOCK_MONOTONIC, timespec*) */
        uint64_t clock_id = frame[9], address = frame[10];
        if (clock_id != 1 && clock_id != 4) { frame[14] = (uint64_t)-(int64_t)EINVAL; return; }
        uint64_t ticks = fos_timer_ticks();
        struct FosTimespec ts = {(int64_t)(ticks / 100), (int64_t)((ticks % 100) * 10000000ull)};
        if (!copy_user_out(root, address, &ts, sizeof(ts))) frame[14] = (uint64_t)-(int64_t)EFAULT;
        else frame[14] = 0;
    } else if (number == 24) { /* sched_yield */
        frame[14] = 0;
        reschedule_requested = 1;
    } else {
        frame[14] = (uint64_t)-(int64_t)ENOSYS;
    }
}

void fos_process_fault(uint64_t vector, uint64_t *frame) {
    if (!frame || !active_process || active_process->state != 1 || (frame[18] & 3ull) != 3ull) return;
    active_process->exit_code = -(int32_t)(128u + (uint32_t)vector);
    active_process->state = 2;
    reschedule_requested = 1;
}

static void reap_processes(uint64_t wanted_pid, int *wanted_status) {
    (void)fos_vmm_switch_space(kernel_root);
    for (unsigned i = 0; i < MAX_PROCESSES; ++i) {
        FosProcess *p = &process_table[i];
        if (p->state == 0) continue;
        if (p->state != 2) continue;
        if (p->pid == wanted_pid && wanted_status) *wanted_status = p->exit_code;
        if (p->cr3) (void)fos_vmm_destroy_space(p->cr3);
        if (p->kernel_stack_base) {
            for (unsigned page = 0; page < KERNEL_STACK_PAGES; ++page)
                fos_phys_free_page((void *)(uintptr_t)(p->kernel_stack_base + (uint64_t)page * PAGE));
        }
        memset(p, 0, sizeof(*p));
    }
}

int fos_process_run_elf_bytes(const void *image, size_t size) {
    int pid = fos_process_spawn_elf(image, size);
    if (pid < 0) return -1;

    kernel_root = fos_vmm_active_root();
    scheduler_return_stack = (uint64_t)(uintptr_t)fos_stack_top();
    fp_state_mask = fos_cpu_xsave_mask();
    fp_state_save(kernel_fp_state);
    int first = find_next_runnable(-1);
    if (first < 0) return -1;

    current_slot = first;
    active_process = &process_table[first];
    scheduler_started = 1;
    reschedule_requested = 0;
    if (!fos_vmm_switch_space(active_process->cr3)) {
        active_process->state = 2;
        scheduler_started = 0;
        reap_processes((uint64_t)pid, 0);
        return -2;
    }
    fos_tss_set_rsp0(active_process->kernel_stack_top);
    fp_state_restore(active_process->fp_state);
    fos_user_start(active_process->saved_frame);

    /* The last exiting task returned here on the original kernel stack. */
    int status = -1;
    reap_processes((uint64_t)pid, &status);
    active_process = 0;
    current_slot = -1;
    return status;
}

int fos_process_run_elf_api(const void *image, size_t size) {
    return fos_process_run_elf_bytes(image, size);
}

int fos_process_spawn_elf_api(const void *image, size_t size) {
    return fos_process_spawn_elf(image, size);
}
