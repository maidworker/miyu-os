#include <stdint.h>
#include <stddef.h>
#include "boot.h"

#define PAGE_SIZE 4096ull
#define PAGE_MASK 0x000ffffffffff000ull
#define PRESENT 0x001ull
#define WRITABLE 0x002ull
#define HUGE 0x080ull
#define TABLE_POOL_COUNT 192u

static uint64_t table_pool[TABLE_POOL_COUNT][512] __attribute__((aligned(4096)));
static uint32_t table_pool_used;
static uint16_t table_pool_free[TABLE_POOL_COUNT];
static uint32_t table_pool_free_count;
static uint64_t *active_pml4;

static inline uint64_t read_cr3(void) {
    uint64_t value;
    __asm__ volatile("mov %%cr3, %0" : "=r"(value));
    return value;
}

static inline void invalidate(uint64_t address) {
    __asm__ volatile("invlpg (%0)" :: "r"((void *)(uintptr_t)address) : "memory");
}

static uint64_t *allocate_table(void) {
    uint32_t index;
    if (table_pool_free_count) index = table_pool_free[--table_pool_free_count];
    else {
        if (table_pool_used >= TABLE_POOL_COUNT) return 0;
        index = table_pool_used++;
    }
    uint64_t *table = table_pool[index];
    for (unsigned i = 0; i < 512; ++i) table[i] = 0;
    return table;
}

static void release_table(uint64_t *table) {
    uintptr_t base = (uintptr_t)&table_pool[0][0];
    uintptr_t address = (uintptr_t)table;
    uintptr_t bytes = sizeof(table_pool);
    if (address < base || address >= base + bytes || ((address - base) % PAGE_SIZE) != 0 ||
        table_pool_free_count >= TABLE_POOL_COUNT) return;
    uint32_t index = (uint32_t)((address - base) / PAGE_SIZE);
    for (uint32_t i = 0; i < table_pool_free_count; ++i)
        if (table_pool_free[i] == index) return;
    table_pool_free[table_pool_free_count++] = (uint16_t)index;
}

static uint64_t *next_table(uint64_t *parent, unsigned index, int split_huge, int user) {
    uint64_t entry = parent[index];
    if (!(entry & PRESENT)) {
        uint64_t *created = allocate_table();
        if (!created) return 0;
        parent[index] = ((uint64_t)(uintptr_t)created & PAGE_MASK) | PRESENT | WRITABLE | (user ? 4ull : 0ull);
        return created;
    }
    if ((entry & HUGE) && split_huge) {
        uint64_t *created = allocate_table();
        if (!created) return 0;
        uint64_t base = entry & 0x000fffffffe00000ull;
        uint64_t inherited = entry & (0x1full | (1ull << 5) | (1ull << 6) | (1ull << 8) | (1ull << 63));
        for (unsigned i = 0; i < 512; ++i)
            created[i] = (base + (uint64_t)i * PAGE_SIZE) | inherited | PRESENT;
        parent[index] = ((uint64_t)(uintptr_t)created & PAGE_MASK) | PRESENT | WRITABLE | (user ? 4ull : 0ull);
        return created;
    }
    if (user && !(entry & 4ull)) parent[index] = entry | 4ull;
    return (uint64_t *)(uintptr_t)(entry & PAGE_MASK);
}

double fos_vmm_init(void) {
    if (active_pml4) return 1.0;
    uint64_t cr3 = read_cr3();
    if (!cr3 || (cr3 & (PAGE_SIZE - 1u))) return 0.0;
    active_pml4 = (uint64_t *)(uintptr_t)(cr3 & PAGE_MASK);
    table_pool_used = 0;
    table_pool_free_count = 0;
    return 1.0;
}

int fos_vmm_map_large(uint64_t va, uint64_t pa, uint64_t flags) {
    if (!active_pml4 && fos_vmm_init() == 0.0) return 0;
    if ((va | pa) & 0x1fffffull) return 0;
    unsigned i4 = (unsigned)((va >> 39) & 511u);
    unsigned i3 = (unsigned)((va >> 30) & 511u);
    unsigned i2 = (unsigned)((va >> 21) & 511u);
    uint64_t *pdpt = next_table(active_pml4, i4, 0, 0);
    if (!pdpt) return 0;
    if ((pdpt[i3] & PRESENT) && (pdpt[i3] & HUGE)) return 0;
    uint64_t *pd = next_table(pdpt, i3, 0, 0);
    if (!pd) return 0;
    pd[i2] = (pa & 0x000fffffffe00000ull) | PRESENT | WRITABLE | HUGE | (flags & 0x18ull);
    invalidate(va);
    return 1;
}

static uint64_t *clone_subtree(uint64_t *source, unsigned level) {
    uint64_t *copy = allocate_table();
    if (!copy) return 0;
    for (unsigned i = 0; i < 512; ++i) {
        uint64_t entry = source[i];
        copy[i] = entry;
        if (!(entry & PRESENT) || (entry & HUGE) || level <= 1) continue;
        uint64_t *child = clone_subtree((uint64_t *)(uintptr_t)(entry & PAGE_MASK), level - 1);
        if (!child) return 0;
        copy[i] = ((uint64_t)(uintptr_t)child & PAGE_MASK) | (entry & ~PAGE_MASK);
    }
    return copy;
}

uint64_t fos_vmm_active_root(void) {
    return (uint64_t)(uintptr_t)active_pml4;
}

uint64_t fos_vmm_create_space(void) {
    if (!active_pml4 && fos_vmm_init() == 0.0) return 0;
    uint64_t *root = allocate_table();
    if (!root) return 0;
    for (unsigned i = 0; i < 512; ++i) {
        uint64_t entry = active_pml4[i];
        if (!(entry & PRESENT) || i >= 256) {
            root[i] = entry;
            continue;
        }
        uint64_t *child = clone_subtree((uint64_t *)(uintptr_t)(entry & PAGE_MASK), 3);
        if (!child) return 0;
        root[i] = ((uint64_t)(uintptr_t)child & PAGE_MASK) | (entry & ~PAGE_MASK);
    }
    return (uint64_t)(uintptr_t)root;
}

static int map_page_root(uint64_t *root, uint64_t va, uint64_t pa, uint64_t flags) {
    if (!root || ((va | pa) & (PAGE_SIZE - 1u))) return 0;
    unsigned i4 = (unsigned)((va >> 39) & 511u);
    unsigned i3 = (unsigned)((va >> 30) & 511u);
    unsigned i2 = (unsigned)((va >> 21) & 511u);
    unsigned i1 = (unsigned)((va >> 12) & 511u);
    int user = (flags & 4ull) != 0;
    uint64_t *pdpt = next_table(root, i4, 0, user);
    if (!pdpt) return 0;
    uint64_t *pd = next_table(pdpt, i3, 0, user);
    if (!pd) return 0;
    uint64_t *pt = next_table(pd, i2, 1, user);
    if (!pt) return 0;
    if ((pt[i1] & (PRESENT | 4ull)) == (PRESENT | 4ull)) return 0;
    pt[i1] = (pa & PAGE_MASK) | (flags & (0xfffull | (1ull << 63))) | PRESENT;
    if (root == active_pml4) invalidate(va);
    return 1;
}

int fos_vmm_map_in(uint64_t root_address, uint64_t va, uint64_t pa, uint64_t flags) {
    return map_page_root((uint64_t *)(uintptr_t)root_address, va, pa, flags);
}

int fos_vmm_switch_space(uint64_t root_address) {
    if (!root_address || (root_address & (PAGE_SIZE - 1u))) return 0;
    active_pml4 = (uint64_t *)(uintptr_t)root_address;
    __asm__ volatile("mov %0, %%cr3" :: "r"(root_address) : "memory");
    return 1;
}

static void destroy_user_subtree(uint64_t *table, unsigned level) {
    if (!table) return;
    for (unsigned i = 0; i < 512; ++i) {
        uint64_t entry = table[i];
        if (!(entry & PRESENT)) continue;
        if (level == 1) {
            if ((entry & 4ull) && !(entry & HUGE))
                fos_phys_free_page((void *)(uintptr_t)(entry & PAGE_MASK));
            continue;
        }
        if (!(entry & HUGE)) {
            uint64_t *child = (uint64_t *)(uintptr_t)(entry & PAGE_MASK);
            destroy_user_subtree(child, level - 1);
            release_table(child);
        }
    }
}

int fos_vmm_destroy_space(uint64_t root_address) {
    if (!root_address || (root_address & (PAGE_SIZE - 1u)) ||
        root_address == (uint64_t)(uintptr_t)active_pml4) return 0;
    uint64_t *root = (uint64_t *)(uintptr_t)root_address;
    /* Lower-half page-table trees are private clones; upper-half kernel mappings
       are shared and intentionally left untouched. */
    for (unsigned i = 0; i < 256; ++i) {
        uint64_t entry = root[i];
        if (!(entry & PRESENT) || (entry & HUGE)) continue;
        uint64_t *child = (uint64_t *)(uintptr_t)(entry & PAGE_MASK);
        destroy_user_subtree(child, 3);
        release_table(child);
        root[i] = 0;
    }
    release_table(root);
    return 1;
}

double fos_vmm_map(double virtual_address, double physical_address, double flags_value) {
    if (!active_pml4) return 0.0;
    uint64_t va = (uint64_t)virtual_address, pa = (uint64_t)physical_address;
    uint64_t flags = (uint64_t)flags_value;
    return map_page_root(active_pml4, va, pa, flags) ? 1.0 : 0.0;
}

double fos_vmm_unmap(double virtual_address) {
    if (!active_pml4) return 0.0;
    uint64_t va = (uint64_t)virtual_address;
    if (va & (PAGE_SIZE - 1u)) return 0.0;
    unsigned i4 = (unsigned)((va >> 39) & 511u);
    unsigned i3 = (unsigned)((va >> 30) & 511u);
    unsigned i2 = (unsigned)((va >> 21) & 511u);
    unsigned i1 = (unsigned)((va >> 12) & 511u);
    uint64_t e4 = active_pml4[i4]; if (!(e4 & PRESENT)) return 0.0;
    uint64_t *pdpt = (uint64_t *)(uintptr_t)(e4 & PAGE_MASK);
    uint64_t e3 = pdpt[i3]; if (!(e3 & PRESENT)) return 0.0;
    uint64_t *pd = (uint64_t *)(uintptr_t)(e3 & PAGE_MASK);
    uint64_t e2 = pd[i2]; if (!(e2 & PRESENT)) return 0.0;
    uint64_t *pt;
    if (e2 & HUGE) pt = next_table(pd, i2, 1, 0);
    else pt = (uint64_t *)(uintptr_t)(e2 & PAGE_MASK);
    if (!pt || !(pt[i1] & PRESENT)) return 0.0;
    pt[i1] = 0;
    invalidate(va);
    return 1.0;
}

double fos_vmm_translate(double virtual_address) {
    if (!active_pml4) return 0.0;
    uint64_t va = (uint64_t)virtual_address;
    unsigned i4 = (unsigned)((va >> 39) & 511u);
    unsigned i3 = (unsigned)((va >> 30) & 511u);
    unsigned i2 = (unsigned)((va >> 21) & 511u);
    unsigned i1 = (unsigned)((va >> 12) & 511u);
    uint64_t e4 = active_pml4[i4]; if (!(e4 & PRESENT)) return 0.0;
    uint64_t *pdpt = (uint64_t *)(uintptr_t)(e4 & PAGE_MASK);
    uint64_t e3 = pdpt[i3]; if (!(e3 & PRESENT)) return 0.0;
    uint64_t *pd = (uint64_t *)(uintptr_t)(e3 & PAGE_MASK);
    uint64_t e2 = pd[i2]; if (!(e2 & PRESENT)) return 0.0;
    if (e2 & HUGE) return (double)((e2 & 0x000fffffffe00000ull) + (va & 0x1fffffull));
    uint64_t *pt = (uint64_t *)(uintptr_t)(e2 & PAGE_MASK);
    uint64_t e1 = pt[i1]; if (!(e1 & PRESENT)) return 0.0;
    return (double)((e1 & PAGE_MASK) | (va & (PAGE_SIZE - 1u)));
}


uint64_t fos_vmm_user_translate(uint64_t root_address, uint64_t virtual_address, int write_access) {
    uint64_t *root = (uint64_t *)(uintptr_t)root_address;
    uint64_t va = virtual_address;
    if (!root || va >= 0x0000800000000000ull) return 0;
    unsigned i4 = (unsigned)((va >> 39) & 511u);
    unsigned i3 = (unsigned)((va >> 30) & 511u);
    unsigned i2 = (unsigned)((va >> 21) & 511u);
    unsigned i1 = (unsigned)((va >> 12) & 511u);
    uint64_t e4 = root[i4];
    if ((e4 & (PRESENT | 4ull)) != (PRESENT | 4ull)) return 0;
    uint64_t *pdpt = (uint64_t *)(uintptr_t)(e4 & PAGE_MASK);
    uint64_t e3 = pdpt[i3];
    if ((e3 & (PRESENT | 4ull)) != (PRESENT | 4ull)) return 0;
    uint64_t *pd = (uint64_t *)(uintptr_t)(e3 & PAGE_MASK);
    uint64_t e2 = pd[i2];
    if ((e2 & (PRESENT | 4ull)) != (PRESENT | 4ull)) return 0;
    if (write_access && !(e2 & WRITABLE)) return 0;
    if (e2 & HUGE) return 0; /* User huge pages are deliberately unsupported. */
    uint64_t *pt = (uint64_t *)(uintptr_t)(e2 & PAGE_MASK);
    uint64_t e1 = pt[i1];
    if ((e1 & (PRESENT | 4ull)) != (PRESENT | 4ull)) return 0;
    if (write_access && !(e1 & WRITABLE)) return 0;
    return (e1 & PAGE_MASK) | (va & (PAGE_SIZE - 1u));
}
