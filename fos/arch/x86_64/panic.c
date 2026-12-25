#include "boot.h"

extern const uint8_t fos_fallback_font[96][16];
void fos_panic_pixel_fill(int x, int y, int w, int h, uint32_t argb);
int fos_panic_display(int *w, int *h);

static const char *const names[32] = {
    "Divide error", "Debug", "Non-maskable interrupt", "Breakpoint", "Overflow", "Bound range exceeded",
    "Invalid opcode", "Device not available", "Double fault", "Coprocessor overrun", "Invalid TSS",
    "Segment not present", "Stack fault", "General protection fault", "Page fault", "Reserved",
    "x87 floating point", "Alignment check", "Machine check", "SIMD floating point", "Virtualization",
    "Control protection", "Reserved", "Reserved", "Reserved", "Reserved", "Reserved", "Reserved",
    "Hypervisor injection", "VMM communication", "Security exception", "Reserved"
};

static int cx, cy, scale = 2, right;

static void glyph(int x, int y, int ch, uint32_t color) {
    if (ch < 32 || ch > 127) ch = '?';
    const uint8_t *g = fos_fallback_font[ch - 32];
    for (int yy = 0; yy < 16; ++yy)
        for (int xx = 0; xx < 8; ++xx)
            if (g[yy] & (0x80u >> xx)) fos_panic_pixel_fill(x + xx * scale, y + yy * scale, scale, scale, color);
}

static void puts_at(const char *s, uint32_t color) {
    for (; *s; ++s) {
        if (*s == '\n' || cx + 8 * scale > right) { cx = 48; cy += 16 * scale + 4; if (*s == '\n') continue; }
        glyph(cx, cy, (uint8_t)*s, color);
        cx += 8 * scale;
    }
}

static void begin(void) {
    int w, h;
    if (!fos_panic_display(&w, &h)) for (;;) __asm__ volatile("hlt");
    scale = w >= 1100 ? 2 : 1;
    right = w - 48;
    fos_panic_pixel_fill(0, 0, w, h, 0xff12161f);
    fos_panic_pixel_fill(0, 0, w, 8, 0xffda4453);
    cx = 48; cy = 48;
}

void fos_panic_text(const char *msg) {
    begin();
    puts_at("FOS cannot continue", 0xffffffff);
    cy += 16 * scale; cx = 48;
    puts_at(msg, 0xffc8d0dc);
    for (;;) __asm__ volatile("cli\n\thlt");
}

void fos_panic(uint64_t vector, uint64_t *frame) {
    static const char *const reg[16] = { "R15", "R14", "R13", "R12", "R11", "R10", "R9 ", "R8 ", "RBP", "RDI", "RSI", "RDX", "RCX", "RBX", "RAX", "   " };
    char line[160];
    begin();
    puts_at("FOS has stopped", 0xffffffff);
    cy += 24 * scale; cx = 48;
    kfmt(line, sizeof line, "Exception %lu: %s\n", (unsigned long)vector, vector < 32 ? names[vector] : "Unknown");
    puts_at(line, 0xffffb86c);
    cy += 8 * scale; cx = 48;
    uint64_t cr2 = 0, cr3 = 0;
    __asm__ volatile("mov %%cr2, %0" : "=r"(cr2));
    __asm__ volatile("mov %%cr3, %0" : "=r"(cr3));
    kfmt(line, sizeof line, "RIP %016llx   CS %04llx   RFLAGS %08llx\n", (unsigned long long)frame[17], (unsigned long long)frame[18], (unsigned long long)frame[19]);
    puts_at(line, 0xffe6ebf2);
    kfmt(line, sizeof line, "RSP %016llx   SS %04llx   ERR %llx\n", (unsigned long long)frame[20], (unsigned long long)frame[21], (unsigned long long)frame[16]);
    puts_at(line, 0xffe6ebf2);
    kfmt(line, sizeof line, "CR2 %016llx   CR3 %016llx\n", (unsigned long long)cr2, (unsigned long long)cr3);
    puts_at(line, 0xffe6ebf2);
    cy += 8 * scale; cx = 48;
    for (int i = 0; i < 15; i += 2) {
        kfmt(line, sizeof line, "%s %016llx   %s %016llx\n", reg[i], (unsigned long long)frame[i],
             i + 1 < 15 ? reg[i + 1] : "   ", i + 1 < 15 ? (unsigned long long)frame[i + 1] : 0ull);
        puts_at(line, 0xff9aa5b8);
    }
    if (frame[17] > 4096 && frame[17] < (4ull << 30)) {
        cy += 8 * scale; cx = 48;
        const uint8_t *code = (const uint8_t *)(uintptr_t)frame[17];
        char hex[80];
        int n = 0;
        for (int i = 0; i < 16; ++i) n += kfmt(hex + n, (size_t)(sizeof hex - (size_t)n), "%02x ", code[i]);
        kfmt(line, sizeof line, "Code at RIP: %s\n", hex);
        puts_at(line, 0xff9aa5b8);
    }
    cy += 16 * scale; cx = 48;
    puts_at("Reset the machine to continue.", 0xffffffff);
    for (;;) __asm__ volatile("cli\n\thlt");
}
