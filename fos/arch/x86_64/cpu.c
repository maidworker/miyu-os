#include "boot.h"

struct __attribute__((packed)) gdtr { uint16_t limit; uint64_t base; };
struct __attribute__((packed)) tss {
    uint32_t reserved0;
    uint64_t rsp[3];
    uint64_t reserved1;
    uint64_t ist[7];
    uint64_t reserved2;
    uint16_t reserved3, iopb;
};

#define IST_SIZE 16384
static uint64_t gdt[7] __attribute__((aligned(16)));
static struct tss tss __attribute__((aligned(16)));
static uint8_t ist_stacks[3][IST_SIZE] __attribute__((aligned(16)));
static uint64_t tsc_khz, tsc_base;
static uint64_t xsave_mask;
static size_t xsave_size = 512;
static char cpu_vendor[13], cpu_brand[49];
static uint32_t cpu_features;
uint64_t fos_mapped_high_kib;
int fos_fb_wc;

static inline void cpuid(uint32_t leaf, uint32_t sub, uint32_t *a, uint32_t *b, uint32_t *c, uint32_t *d) {
    __asm__ volatile("cpuid" : "=a"(*a), "=b"(*b), "=c"(*c), "=d"(*d) : "a"(leaf), "c"(sub));
}

static inline uint64_t rdmsr(uint32_t msr) {
    uint32_t lo, hi;
    __asm__ volatile("rdmsr" : "=a"(lo), "=d"(hi) : "c"(msr));
    return ((uint64_t)hi << 32) | lo;
}

static inline void wrmsr(uint32_t msr, uint64_t v) {
    __asm__ volatile("wrmsr" :: "c"(msr), "a"((uint32_t)v), "d"((uint32_t)(v >> 32)));
}

static inline uint64_t rdtsc(void) {
    uint32_t lo, hi;
    __asm__ volatile("rdtsc" : "=a"(lo), "=d"(hi));
    return ((uint64_t)hi << 32) | lo;
}

static void cpu_identify(void) {
    uint32_t a, b, c, d;
    cpuid(0, 0, &a, &b, &c, &d);
    uint32_t max_leaf = a;
    memcpy(cpu_vendor, &b, 4);
    memcpy(cpu_vendor + 4, &d, 4);
    memcpy(cpu_vendor + 8, &c, 4);
    cpu_vendor[12] = 0;
    cpuid(0x80000000u, 0, &a, &b, &c, &d);
    uint32_t max_ext = a;
    if (max_ext >= 0x80000004u) {
        for (uint32_t i = 0; i < 3; ++i) {
            cpuid(0x80000002u + i, 0, &a, &b, &c, &d);
            memcpy(cpu_brand + i * 16, &a, 4);
            memcpy(cpu_brand + i * 16 + 4, &b, 4);
            memcpy(cpu_brand + i * 16 + 8, &c, 4);
            memcpy(cpu_brand + i * 16 + 12, &d, 4);
        }
        cpu_brand[48] = 0;
        char *p = cpu_brand;
        while (*p == ' ') ++p;
        if (p != cpu_brand) memmove(cpu_brand, p, strlen(p) + 1);
    }
    if (max_leaf >= 1) {
        cpuid(1, 0, &a, &b, &c, &d);
        if (d & (1u << 26)) cpu_features |= CPU_SSE2;
        if (c & (1u << 19)) cpu_features |= CPU_SSE41;
        if (c & (1u << 20)) cpu_features |= CPU_SSE42;
        if (c & (1u << 28)) cpu_features |= CPU_AVX;
        if (c & (1u << 30)) cpu_features |= CPU_RDRAND;
        if (d & (1u << 16)) cpu_features |= CPU_PAT;
        if (d & (1u << 9)) cpu_features |= CPU_APIC;
    }
    if (max_leaf >= 7) {
        cpuid(7, 0, &a, &b, &c, &d);
        if (b & (1u << 5)) cpu_features |= CPU_AVX2;
    }
    if (max_ext >= 0x80000001u) {
        cpuid(0x80000001u, 0, &a, &b, &c, &d);
        if (d & (1u << 20)) cpu_features |= CPU_NX;
        if (d & (1u << 26)) cpu_features |= CPU_1GPAGES;
    }
}

void fos_cpu_init(void) {
    cpu_identify();
    for (int i = 0; i < 3; ++i) tss.ist[i] = (uint64_t)(uintptr_t)(ist_stacks[i] + IST_SIZE);
    tss.iopb = sizeof tss;
    uint64_t base = (uint64_t)(uintptr_t)&tss;
    uint64_t limit = sizeof tss - 1;
    gdt[0] = 0;
    gdt[1] = 0x00af9b000000ffffull;
    gdt[2] = 0x00cf93000000ffffull;
    gdt[3] = (limit & 0xffffull) | ((base & 0xffffffull) << 16) | (0x89ull << 40) | (((limit >> 16) & 0xfull) << 48) | (((base >> 24) & 0xffull) << 56);
    gdt[4] = base >> 32;
    gdt[5] = 0x00cff2000000ffffull; /* ring-3 writable data, selector 0x2b */
    gdt[6] = 0x00affa000000ffffull; /* ring-3 64-bit code, selector 0x33 */
    struct gdtr descriptor = { (uint16_t)(sizeof gdt - 1), (uint64_t)(uintptr_t)gdt };
    __asm__ volatile(
        "lgdt %0\n\t"
        "pushq $0x08\n\t"
        "leaq 1f(%%rip), %%rax\n\t"
        "pushq %%rax\n\t"
        "lretq\n"
        "1:\n\t"
        "movw $0x10, %%ax\n\t"
        "movw %%ax, %%ds\n\t"
        "movw %%ax, %%es\n\t"
        "movw %%ax, %%ss\n\t"
        "xorl %%eax, %%eax\n\t"
        "movw %%ax, %%fs\n\t"
        "movw %%ax, %%gs\n\t"
        "movw $0x18, %%ax\n\t"
        "ltr %%ax"
        :: "m"(descriptor) : "rax", "memory");
    uint64_t cr0, cr4;
    __asm__ volatile("mov %%cr0, %0" : "=r"(cr0));
    cr0 |= 1ull << 16;
    __asm__ volatile("mov %0, %%cr0" :: "r"(cr0));
    __asm__ volatile("mov %%cr4, %0" : "=r"(cr4));
    cr4 |= (1ull << 9) | (1ull << 10);
    __asm__ volatile("mov %0, %%cr4" :: "r"(cr4));

    /* Enable x87/SSE/AVX extended state when the processor supports XSAVE.
       AVX-512 and supervisor-managed state are intentionally not enabled. */
    uint32_t a, b, c, d;
    cpuid(1, 0, &a, &b, &c, &d);
    uint32_t leaf1_ecx = c;
    if (leaf1_ecx & (1u << 26)) {
        cr4 |= 1ull << 18; /* CR4.OSXSAVE */
        __asm__ volatile("mov %0, %%cr4" :: "r"(cr4));
        cpuid(0x0d, 0, &a, &b, &c, &d);
        uint64_t supported = ((uint64_t)d << 32) | a;
        uint64_t requested = 3ull | ((leaf1_ecx & (1u << 28)) ? 4ull : 0ull);
        requested &= supported;
        if ((requested & 3ull) == 3ull) {
            uint32_t lo = (uint32_t)requested, hi = (uint32_t)(requested >> 32);
            __asm__ volatile("xsetbv" :: "c"(0), "a"(lo), "d"(hi) : "memory");
            cpuid(0x0d, 0, &a, &b, &c, &d);
            if (b >= 512 && b <= 1024) { xsave_mask = requested; xsave_size = b; }
        }
    }
    if (cpu_features & CPU_PAT) {
        uint64_t pat = rdmsr(0x277);
        pat = (pat & ~(0xffull << 8)) | (0x01ull << 8);
        wrmsr(0x277, pat);
    }
    if (cpu_features & CPU_NX) {
        uint64_t efer = rdmsr(0xc0000080u);
        wrmsr(0xc0000080u, efer | (1ull << 11));
    }
}

void fos_fb_enable_wc(void) {
    const FosFb *fb = fos_fb();
    if (!fb->valid || !(cpu_features & CPU_PAT)) return;
    uint64_t start = fb->addr & ~((2ull << 20) - 1), end = (fb->addr + (uint64_t)fb->pitch * fb->height + (2ull << 20) - 1) & ~((2ull << 20) - 1);
    for (int i = 0; i < fos_region_count(); ++i) {
        const FosRegion *r = fos_region(i);
        if (r->type == 1 && start < r->base + r->length && r->base < end) return;
    }
    __asm__ volatile("wbinvd" ::: "memory");
    for (uint64_t a = start; a < end; a += 2ull << 20)
        if (!fos_vmm_map_large(a, a, 0x08)) return;
    uint64_t cr3;
    __asm__ volatile("mov %%cr3, %0\n\tmov %0, %%cr3" : "=r"(cr3) :: "memory");
    fos_fb_wc = 1;
}

void fos_map_high_memory(void) {
    uint64_t total = 0, limit = 64ull << 30;
    for (int i = 0; i < fos_region_count(); ++i) {
        const FosRegion *r = fos_region(i);
        if (r->type != 1) continue;
        uint64_t lo = r->base > (4ull << 30) ? r->base : (4ull << 30), hi = r->base + r->length;
        lo = (lo + (2ull << 20) - 1) & ~((2ull << 20) - 1);
        hi &= ~((2ull << 20) - 1);
        if (hi > limit) hi = limit;
        for (uint64_t a = lo; a < hi; a += 2ull << 20) {
            if (!fos_vmm_map_large(a, a, 0x00)) { fos_mapped_high_kib = total / 1024; return; }
            total += 2ull << 20;
        }
    }
    fos_mapped_high_kib = total / 1024;
}


void fos_tsc_calibrate(void) {
    uint64_t t = fos_timer_ticks();
    unsigned guard = 0;
    while (fos_timer_ticks() == t && ++guard < 200000000u) __asm__ volatile("pause");
    if (fos_timer_ticks() == t) return;
    t = fos_timer_ticks();
    uint64_t t0 = rdtsc();
    guard = 0;
    while (fos_timer_ticks() < t + 10 && ++guard < 400000000u) __asm__ volatile("pause");
    uint64_t t1 = rdtsc();
    if (fos_timer_ticks() >= t + 10) {
        uint64_t khz = (t1 - t0) / 100;
        if (khz >= 100000 && khz <= 10000000) { tsc_khz = khz; tsc_base = t1; }
    }
}

uint64_t fos_ms(void) {
    if (tsc_khz) return (rdtsc() - tsc_base) / tsc_khz;
    return fos_timer_ticks() * 10;
}

uint64_t fos_cpu_xsave_mask(void) { return xsave_mask; }
size_t fos_cpu_xsave_size(void) { return xsave_size; }

void fos_cpu_info(FosSysInfo *s) {
    memcpy(s->vendor, cpu_vendor, sizeof s->vendor);
    memcpy(s->brand, cpu_brand, sizeof s->brand);
    s->features = cpu_features;
    s->tsc_khz = tsc_khz;
}

void fos_tss_set_rsp0(uint64_t stack_top) {
    tss.rsp[0] = stack_top;
}

int fos_entropy_get(void *output, size_t length) {
    if (!(cpu_features & CPU_RDRAND) || (!output && length)) return 0;
    uint8_t *out = (uint8_t *)output;
    while (length) {
        uint64_t value = 0;
        unsigned char ok = 0;
        for (unsigned retry = 0; retry < 10 && !ok; ++retry)
            __asm__ volatile("rdrand %0; setc %1" : "=r"(value), "=qm"(ok));
        if (!ok) return 0;
        size_t take = length < sizeof value ? length : sizeof value;
        memcpy(out, &value, take);
        out += take;
        length -= take;
    }
    return 1;
}
