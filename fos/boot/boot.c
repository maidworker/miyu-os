#include "boot.h"

#define MAX_MODULES 128
#define MAX_REGIONS 64
#define ARENA_MIN (24ull << 20)
#define STACK_SIZE (1ull << 20)
#define PAYLOAD_MODULE "desktop.bin"

struct __attribute__((packed)) mmap_entry { uint32_t size; uint64_t base; uint64_t length; uint32_t type; };
struct __attribute__((packed)) mod_entry { uint32_t start, end, string, reserved; };
typedef struct { uint64_t start, end; } Span;

static FosModule modules[MAX_MODULES];
static int module_n;
static FosRegion regions[MAX_REGIONS];
static int region_n;
static FosFb fb;
static uint64_t ram_kib, ram_high_kib;
static uint8_t *bump, *bump_end;
static void *stack_top, *heap_base;
static uint64_t heap_bytes;
static uint8_t *page_pool_cursor, *page_pool_end;
static void *page_free_head;
static uint64_t page_pool_free_count;
#define PROCESS_PAGE_POOL_BYTES (8ull << 20)
static void (*payload_entry)(const FosApi *);
static int ready;

static uint32_t rd32(uint64_t addr) { return *(volatile uint32_t *)(uintptr_t)addr; }
static uint8_t rd8(uint64_t addr) { return *(volatile uint8_t *)(uintptr_t)addr; }
static int overlaps(uint64_t a0, uint64_t a1, uint64_t b0, uint64_t b1) { return a0 < b1 && b0 < a1; }

static int inside_usable(uint64_t start, uint64_t end) {
    for (int i = 0; i < region_n; ++i)
        if (regions[i].type == 1 && start >= regions[i].base && end <= regions[i].base + regions[i].length) return 1;
    return 0;
}

static int span_free(const Span *spans, int n, uint64_t start, uint64_t end) {
    for (int i = 0; i < n; ++i)
        if (overlaps(start, end, spans[i].start, spans[i].end)) return 0;
    return inside_usable(start, end);
}

static void *bump_alloc(size_t size, size_t align) {
    uintptr_t p = ((uintptr_t)bump + align - 1) & ~(uintptr_t)(align - 1);
    if (p + size > (uintptr_t)bump_end) return 0;
    bump = (uint8_t *)(p + size);
    return (void *)p;
}

static void payload_load(const FosModule *m) {
    if (!m || m->size < sizeof(FosPayloadHeader)) return;
    const FosPayloadHeader *h = (const FosPayloadHeader *)m->data;
    if (memcmp(h->magic, "FOSPAY02", 8)) return;
    size_t reloc_bytes = (size_t)h->reloc_count * 12;
    if (sizeof *h + (size_t)h->image_size + reloc_bytes > m->size || h->mem_size < h->image_size || h->entry >= h->mem_size) return;
    uint8_t *base = bump_alloc(h->mem_size, 4096);
    if (!base) return;
    memcpy(base, m->data + sizeof *h, h->image_size);
    memset(base + h->image_size, 0, h->mem_size - h->image_size);
    const uint32_t *rel = (const uint32_t *)(const void *)(m->data + sizeof *h + h->image_size);
    for (uint32_t i = 0; i < h->reloc_count; ++i) {
        uint32_t kind = rel[i * 3];
        uint32_t off = rel[i * 3 + 1];
        uint32_t value = rel[i * 3 + 2];
        uintptr_t address = (uintptr_t)base + value;
        if (kind == 1) {
            if (off > h->mem_size || h->mem_size - off < 8u) return;
            *(uint64_t *)(void *)(base + off) = (uint64_t)address;
        } else if (kind == 11) {
            if (off > h->mem_size || h->mem_size - off < 4u || address > INT32_MAX) return;
            *(int32_t *)(void *)(base + off) = (int32_t)address;
        } else {
            return;
        }
    }
    payload_entry = (void (*)(const FosApi *))(void *)(base + h->entry);
}

double fos_boot_init(double info_value) {
    uint64_t info = (uint64_t)info_value;
    if (!info || ready) return ready ? 1.0 : 0.0;
    Span spans[3 * MAX_MODULES + 8];
    int span_n = 0;
    uint32_t flags = rd32(info);
    spans[span_n++] = (Span){info, info + 128};
    if (flags & (1u << 6)) {
        uint32_t len = rd32(info + 44), addr = rd32(info + 48);
        spans[span_n++] = (Span){addr, (uint64_t)addr + len};
        uint32_t pos = 0;
        while (pos + sizeof(struct mmap_entry) <= len && region_n < MAX_REGIONS) {
            const struct mmap_entry *e = (const struct mmap_entry *)(uintptr_t)(addr + pos);
            regions[region_n++] = (FosRegion){e->base, e->length, e->type};
            if (e->type == 1) {
                ram_kib += e->length / 1024;
                uint64_t lo = e->base > (4ull << 30) ? e->base : (4ull << 30), hi = e->base + e->length;
                if (hi > lo) ram_high_kib += (hi - lo) / 1024;
            }
            pos += e->size + 4;
        }
    }
    uint32_t mod_count = 0, mod_addr = 0;
    if (flags & (1u << 3)) {
        mod_count = rd32(info + 20);
        mod_addr = rd32(info + 24);
        if (mod_count > MAX_MODULES) mod_count = MAX_MODULES;
        spans[span_n++] = (Span){mod_addr, (uint64_t)mod_addr + 16u * mod_count};
        for (uint32_t i = 0; i < mod_count; ++i) {
            const struct mod_entry *m = (const struct mod_entry *)(uintptr_t)(mod_addr + 16u * i);
            spans[span_n++] = (Span){m->start, m->end};
            spans[span_n++] = (Span){m->string, (uint64_t)m->string + 160};
        }
    }
    if (flags & (1u << 12)) {
        fb.addr = (uint64_t)rd32(info + 88) | ((uint64_t)rd32(info + 92) << 32);
        fb.pitch = rd32(info + 96);
        fb.width = rd32(info + 100);
        fb.height = rd32(info + 104);
        fb.bpp = rd8(info + 108);
        fb.rshift = 16; fb.gshift = 8; fb.bshift = 0;
        if (rd8(info + 109) == 1) {
            fb.rshift = rd8(info + 112);
            fb.gshift = rd8(info + 114);
            fb.bshift = rd8(info + 116);
        }
        fb.valid = fb.addr && fb.pitch && fb.width && fb.height;
    }

    uint64_t need = 0;
    for (uint32_t i = 0; i < mod_count; ++i) {
        const struct mod_entry *m = (const struct mod_entry *)(uintptr_t)(mod_addr + 16u * i);
        need += (uint64_t)(m->end - m->start) + 4096;
    }
    uint64_t arena = 0, arena_size = 0;
    need = (need + 0xfffffull) & ~0xfffffull;
    uint64_t sizes[3] = { need + (48ull << 20), need + (32ull << 20), need + ARENA_MIN };
    for (int s = 0; s < 3 && !arena; ++s) {
        uint64_t cands[3 * MAX_MODULES + 10];
        int cn = 0;
        cands[cn++] = 16ull << 20;
        for (int i = 0; i < span_n && cn < (int)(sizeof cands / sizeof cands[0]); ++i) cands[cn++] = (spans[i].end + 0xfffffull) & ~0xfffffull;
        for (int i = 0; i < cn; ++i) {
            uint64_t base = cands[i];
            if (base < (16ull << 20) || base + sizes[s] > (4ull << 30)) continue;
            if (span_free(spans, span_n, base, base + sizes[s])) { arena = base; arena_size = sizes[s]; break; }
        }
    }
    if (!arena) return 0.0;

    bump = (uint8_t *)(uintptr_t)arena;
    bump_end = bump + arena_size - STACK_SIZE;
    stack_top = (void *)(uintptr_t)(arena + arena_size);

    for (uint32_t i = 0; i < mod_count && module_n < MAX_MODULES; ++i) {
        const struct mod_entry *m = (const struct mod_entry *)(uintptr_t)(mod_addr + 16u * i);
        const char *str = (const char *)(uintptr_t)m->string;
        const char *logical = str;
        for (const char *p = str; *p; ++p) {
            if (*p == ' ') { logical = p + 1; while (*logical == ' ') ++logical; break; }
        }
        size_t nlen = strlen(logical), size = m->end - m->start;
        char *name = bump_alloc(nlen + 1, 8);
        uint8_t *data = bump_alloc(size ? size : 1, 16);
        if (!name || !data) break;
        memcpy(name, logical, nlen + 1);
        memcpy(data, (const void *)(uintptr_t)m->start, size);
        modules[module_n++] = (FosModule){name, data, size};
    }
    payload_load(fos_module_find(PAYLOAD_MODULE));
    bump = (uint8_t *)(((uintptr_t)bump + 4095) & ~(uintptr_t)4095);
    page_pool_cursor = page_pool_end = 0;
    page_free_head = 0;
    page_pool_free_count = 0;
    if ((uint64_t)(bump_end - bump) > PROCESS_PAGE_POOL_BYTES + (4ull << 20)) {
        page_pool_cursor = (uint8_t *)(((uintptr_t)bump_end - PROCESS_PAGE_POOL_BYTES) & ~(uintptr_t)4095);
        page_pool_end = bump_end;
    }
    heap_base = bump;
    heap_bytes = (uint64_t)((page_pool_cursor ? page_pool_cursor : bump_end) - bump);
    ready = payload_entry != 0;
    return ready ? 1.0 : 0.0;
}

int fos_boot_ready(void) { return ready; }
int fos_region_count(void) { return region_n; }
const FosRegion *fos_region(int i) { return &regions[i]; }
const FosFb *fos_fb(void) { return &fb; }
void *fos_stack_top(void) { return stack_top; }
void *fos_heap_base(void) { return heap_base; }
uint64_t fos_heap_bytes(void) { return heap_bytes; }
void (*fos_payload_entry(void))(const FosApi *) { return payload_entry; }
uint64_t fos_ram_kib(void) { return ram_kib; }
uint64_t fos_ram_above_4g_kib(void) { return ram_high_kib; }
int fos_module_count(void) { return module_n; }
const FosModule *fos_module_at(int i) { return &modules[i]; }

const FosModule *fos_module_find(const char *name) {
    for (int i = 0; i < module_n; ++i)
        if (!strcmp(modules[i].name, name)) return &modules[i];
    return 0;
}

void *fos_phys_alloc_pages(size_t count) {
    if (!count || !page_pool_cursor || count > (size_t)((page_pool_end - page_pool_cursor) / 4096)) return 0;
    void *pages = page_pool_cursor;
    page_pool_cursor += count * 4096;
    memset(pages, 0, count * 4096);
    return pages;
}

void *fos_phys_alloc_page(void) {
    void *page;
    if (page_free_head) {
        page = page_free_head;
        page_free_head = *(void **)page;
        if (page_pool_free_count) --page_pool_free_count;
        memset(page, 0, 4096);
        return page;
    }
    return fos_phys_alloc_pages(1);
}

void fos_phys_free_page(void *page) {
    if (!page || !page_pool_cursor || !page_pool_end) return;
    uintptr_t address = (uintptr_t)page;
    if ((address & 4095u) || address < (uintptr_t)(((uintptr_t)page_pool_end - PROCESS_PAGE_POOL_BYTES) & ~(uintptr_t)4095u) ||
        address >= (uintptr_t)page_pool_cursor) return;
    for (void *free_page = page_free_head; free_page; free_page = *(void **)free_page)
        if (free_page == page) return;
    *(void **)page = page_free_head;
    page_free_head = page;
    ++page_pool_free_count;
}

uint64_t fos_phys_pages_free(void) {
    if (!page_pool_cursor || !page_pool_end) return page_pool_free_count;
    return (uint64_t)(page_pool_end - page_pool_cursor) / 4096 + page_pool_free_count;
}
