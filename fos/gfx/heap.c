#include "fos.h"

typedef struct Block {
    size_t size;
    struct Block *next;
    size_t free;
    size_t pad;
} Block;

static Block *head;
static size_t total, used;

void heap_init(void *base, size_t size) {
    uintptr_t start = ((uintptr_t)base + 15u) & ~(uintptr_t)15u;
    size -= start - (uintptr_t)base;
    head = (Block *)start;
    head->size = size - sizeof(Block);
    head->next = 0;
    head->free = 1;
    total = size;
    used = 0;
}

void *kmalloc(size_t n) {
    if (!head) return 0;
    n = (n + 15u) & ~(size_t)15u;
    if (!n) n = 16;
    for (Block *b = head; b; b = b->next) {
        if (!b->free || b->size < n) continue;
        if (b->size >= n + sizeof(Block) + 16) {
            Block *rest = (Block *)((uint8_t *)(b + 1) + n);
            rest->size = b->size - n - sizeof(Block);
            rest->next = b->next;
            rest->free = 1;
            b->size = n;
            b->next = rest;
        }
        b->free = 0;
        used += b->size;
        return b + 1;
    }
    return 0;
}

void *kzalloc(size_t n) {
    void *p = kmalloc(n);
    if (p) memset(p, 0, n);
    return p;
}

void kfree(void *p) {
    if (!p) return;
    Block *b = (Block *)p - 1;
    if (b->free) return;
    b->free = 1;
    used -= b->size;
    for (Block *c = head; c; c = c->next) {
        while (c->free && c->next && c->next->free) {
            c->size += sizeof(Block) + c->next->size;
            c->next = c->next->next;
        }
    }
}

size_t heap_used(void) { return used; }
size_t heap_size(void) { return total; }
