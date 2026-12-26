#include <stdint.h>
#include <stddef.h>
#include "process.h"

#define IDT_ENTRIES 256u
#define INPUT_CAPACITY 256u

struct __attribute__((packed)) idt_entry {
    uint16_t offset_low;
    uint16_t selector;
    uint8_t ist;
    uint8_t attributes;
    uint16_t offset_middle;
    uint32_t offset_high;
    uint32_t reserved;
};

struct __attribute__((packed)) idtr {
    uint16_t limit;
    uint64_t base;
};

static struct idt_entry idt[IDT_ENTRIES] __attribute__((aligned(16)));
static volatile uint8_t keyboard_queue[INPUT_CAPACITY];
static volatile uint8_t mouse_queue[INPUT_CAPACITY];
static volatile uint32_t keyboard_head, keyboard_tail;
static volatile uint32_t mouse_head, mouse_tail;
static volatile uint64_t timer_ticks;
void fos_panic(uint64_t vector, uint64_t *frame);
volatile uint64_t fos_last_exception_vector;
volatile uint64_t fos_last_exception_error;
volatile uint64_t fos_last_exception_address;

extern void fos_irq0(void);
extern void fos_irq1(void);
extern void fos_irq12(void);
extern void fos_irq128(void);
#define DECLARE_EXCEPTION(n) extern void fos_exception_##n(void)
DECLARE_EXCEPTION(0); DECLARE_EXCEPTION(1); DECLARE_EXCEPTION(2); DECLARE_EXCEPTION(3);
DECLARE_EXCEPTION(4); DECLARE_EXCEPTION(5); DECLARE_EXCEPTION(6); DECLARE_EXCEPTION(7);
DECLARE_EXCEPTION(8); DECLARE_EXCEPTION(9); DECLARE_EXCEPTION(10); DECLARE_EXCEPTION(11);
DECLARE_EXCEPTION(12); DECLARE_EXCEPTION(13); DECLARE_EXCEPTION(14); DECLARE_EXCEPTION(15);
DECLARE_EXCEPTION(16); DECLARE_EXCEPTION(17); DECLARE_EXCEPTION(18); DECLARE_EXCEPTION(19);
DECLARE_EXCEPTION(20); DECLARE_EXCEPTION(21); DECLARE_EXCEPTION(22); DECLARE_EXCEPTION(23);
DECLARE_EXCEPTION(24); DECLARE_EXCEPTION(25); DECLARE_EXCEPTION(26); DECLARE_EXCEPTION(27);
DECLARE_EXCEPTION(28); DECLARE_EXCEPTION(29); DECLARE_EXCEPTION(30); DECLARE_EXCEPTION(31);

static inline void outb(uint16_t port, uint8_t value) {
    __asm__ volatile("outb %0, %1" :: "a"(value), "Nd"(port));
}

static inline uint8_t inb(uint16_t port) {
    uint8_t value;
    __asm__ volatile("inb %1, %0" : "=a"(value) : "Nd"(port));
    return value;
}

static inline void io_wait(void) { outb(0x80, 0); }

static void idt_set_ist(uint8_t vector, void (*handler)(void), uint8_t ist);

static void idt_set(uint8_t vector, void (*handler)(void)) {
    idt_set_ist(vector, handler, 0);
}

static void idt_set_user(uint8_t vector, void (*handler)(void)) {
    idt_set_ist(vector, handler, 0);
    idt[vector].attributes = 0xee; /* present, DPL3, 64-bit interrupt gate */
}

static void idt_set_ist(uint8_t vector, void (*handler)(void), uint8_t ist) {
    uint64_t address = (uint64_t)(uintptr_t)handler;
    idt[vector].offset_low = (uint16_t)address;
    idt[vector].selector = 0x08;
    idt[vector].ist = ist;
    idt[vector].attributes = 0x8e;
    idt[vector].offset_middle = (uint16_t)(address >> 16);
    idt[vector].offset_high = (uint32_t)(address >> 32);
    idt[vector].reserved = 0;
}

static void pic_remap(void) {
    uint8_t master = inb(0x21), slave = inb(0xa1);
    outb(0x20, 0x11); io_wait();
    outb(0xa0, 0x11); io_wait();
    outb(0x21, 0x20); io_wait();
    outb(0xa1, 0x28); io_wait();
    outb(0x21, 0x04); io_wait();
    outb(0xa1, 0x02); io_wait();
    outb(0x21, 0x01); io_wait();
    outb(0xa1, 0x01); io_wait();
    (void)master; (void)slave;
    outb(0x21, 0xf8); /* IRQ0, IRQ1 and cascade */
    outb(0xa1, 0xef); /* IRQ12 (slave IRQ4) */
}

static void pit_init(void) {
    const uint16_t divisor = 11932; /* 100 Hz from 1,193,182 Hz */
    outb(0x43, 0x36);
    outb(0x40, (uint8_t)(divisor & 0xff));
    outb(0x40, (uint8_t)(divisor >> 8));
}

static void ps2_irq_enable(void) {
    for (unsigned i = 0; i < 100000; ++i) {
        if ((inb(0x64) & 2u) == 0) break;
        __asm__ volatile("pause");
    }
    outb(0x64, 0x20);
    uint8_t config = 0;
    for (unsigned i = 0; i < 100000; ++i) {
        if (inb(0x64) & 1u) { config = inb(0x60); break; }
        __asm__ volatile("pause");
    }
    config |= 0x03;  /* keyboard IRQ and auxiliary-device IRQ */
    config &= (uint8_t)~0x30; /* enable both clock lines */
    for (unsigned i = 0; i < 100000; ++i) {
        if ((inb(0x64) & 2u) == 0) break;
        __asm__ volatile("pause");
    }
    outb(0x64, 0x60);
    for (unsigned i = 0; i < 100000; ++i) {
        if ((inb(0x64) & 2u) == 0) break;
        __asm__ volatile("pause");
    }
    outb(0x60, config);
}

void fos_platform_init(void) {
    for (unsigned i = 0; i < IDT_ENTRIES; ++i) {
        ((volatile uint64_t *)&idt[i])[0] = 0;
        ((volatile uint64_t *)&idt[i])[1] = 0;
    }
    idt_set(0, fos_exception_0); idt_set(1, fos_exception_1);
    idt_set_ist(2, fos_exception_2, 1); idt_set(3, fos_exception_3);
    idt_set(4, fos_exception_4); idt_set(5, fos_exception_5);
    idt_set(6, fos_exception_6); idt_set(7, fos_exception_7);
    idt_set_ist(8, fos_exception_8, 2); idt_set(9, fos_exception_9);
    idt_set(10, fos_exception_10); idt_set(11, fos_exception_11);
    idt_set(12, fos_exception_12); idt_set(13, fos_exception_13);
    idt_set(14, fos_exception_14); idt_set(15, fos_exception_15);
    idt_set(16, fos_exception_16); idt_set(17, fos_exception_17);
    idt_set_ist(18, fos_exception_18, 3); idt_set(19, fos_exception_19);
    idt_set(20, fos_exception_20); idt_set(21, fos_exception_21);
    idt_set(22, fos_exception_22); idt_set(23, fos_exception_23);
    idt_set(24, fos_exception_24); idt_set(25, fos_exception_25);
    idt_set(26, fos_exception_26); idt_set(27, fos_exception_27);
    idt_set(28, fos_exception_28); idt_set(29, fos_exception_29);
    idt_set(30, fos_exception_30); idt_set(31, fos_exception_31);
    idt_set(32, fos_irq0);
    idt_set(33, fos_irq1);
    idt_set(44, fos_irq12);
    idt_set_user(128, fos_irq128);
    struct idtr descriptor = { (uint16_t)(sizeof(idt) - 1), (uint64_t)(uintptr_t)idt };
    __asm__ volatile("lidt %0" :: "m"(descriptor));
    pic_remap();
    pit_init();
    ps2_irq_enable();
    __asm__ volatile("sti" ::: "memory");
}

static void queue_byte(volatile uint8_t *queue, volatile uint32_t *head,
                       volatile uint32_t *tail, uint8_t value) {
    uint32_t next = (*head + 1u) & (INPUT_CAPACITY - 1u);
    if (next == *tail) return;
    queue[*head] = value;
    *head = next;
}

uint64_t *fos_irq_dispatch(uint64_t vector, uint64_t *frame) {
    if (vector == 128) {
        fos_process_syscall(frame);
        return fos_process_schedule(frame, 0);
    }
    if (vector < 32) {
        if (frame && (frame[18] & 3ull) == 3ull) {
            fos_process_fault(vector, frame);
            return fos_process_schedule(frame, 0);
        }
        fos_last_exception_vector = vector;
        fos_last_exception_error = frame[16];
        if (vector == 14) {
            __asm__ volatile("mov %%cr2, %0" : "=r"(fos_last_exception_address));
        }
        __asm__ volatile("cli" ::: "memory");
        fos_panic(vector, frame);
        for (;;) __asm__ volatile("hlt");
    }
    if (vector == 32) {
        ++timer_ticks;
    } else if (vector == 33) {
        queue_byte(keyboard_queue, &keyboard_head, &keyboard_tail, inb(0x60));
    } else if (vector == 44) {
        queue_byte(mouse_queue, &mouse_head, &mouse_tail, inb(0x60));
    }
    if (vector >= 40) outb(0xa0, 0x20);
    outb(0x20, 0x20);
    if (vector == 32) return fos_process_schedule(frame, 1);
    return frame;
}

int fos_keyboard_read(void) {
    uint32_t tail = keyboard_tail;
    if (tail == keyboard_head) return -1;
    uint8_t value = keyboard_queue[tail];
    keyboard_tail = (tail + 1u) & (INPUT_CAPACITY - 1u);
    return value;
}

int fos_mouse_read(void) {
    uint32_t tail = mouse_tail;
    if (tail == mouse_head) return -1;
    uint8_t value = mouse_queue[tail];
    mouse_tail = (tail + 1u) & (INPUT_CAPACITY - 1u);
    return value;
}

uint64_t fos_timer_ticks(void) { return timer_ticks; }
