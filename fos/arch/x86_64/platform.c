#include <emmintrin.h>
#include "boot.h"
#include "process.h"

static uint32_t *fb_base;
static uint32_t fb_pitch, fb_w, fb_h, fb_bpp;
static int fb_rs = 16, fb_gs = 8, fb_bs;
static int fb_native;

static inline void outb(uint16_t port, uint8_t v) { __asm__ volatile("outb %0, %1" :: "a"(v), "Nd"(port)); }
static inline void outw(uint16_t port, uint16_t v) { __asm__ volatile("outw %0, %1" :: "a"(v), "Nd"(port)); }
static inline uint8_t inb(uint16_t port) { uint8_t v; __asm__ volatile("inb %1, %0" : "=a"(v) : "Nd"(port)); return v; }

int fos_display_init(uint64_t addr, uint64_t pitch, uint64_t width, uint64_t height, uint64_t bpp) {
    if (!addr || !pitch || !width || !height || (bpp != 32 && bpp != 24)) return 0;
    fb_base = (uint32_t *)(uintptr_t)addr;
    fb_pitch = (uint32_t)pitch;
    fb_w = (uint32_t)width;
    fb_h = (uint32_t)height;
    fb_bpp = (uint32_t)bpp;
    const FosFb *fb = fos_fb();
    if (fb->valid && fb->addr == addr) { fb_rs = fb->rshift; fb_gs = fb->gshift; fb_bs = fb->bshift; }
    fb_native = fb_bpp == 32 && fb_rs == 16 && fb_gs == 8 && fb_bs == 0;
    return 1;
}

void fos_display_size(int *w, int *h) { *w = (int)fb_w; *h = (int)fb_h; }

void fos_display_blit(const uint32_t *src, int stride, int x, int y, int w, int h) {
    if (!fb_base || x < 0 || y < 0 || w <= 0 || h <= 0) return;
    if ((uint32_t)(x + w) > fb_w) w = (int)fb_w - x;
    if ((uint32_t)(y + h) > fb_h) h = (int)fb_h - y;
    if (w <= 0 || h <= 0) return;
    for (int j = 0; j < h; ++j) {
        const uint32_t *s = src + (size_t)j * (size_t)stride;
        uint8_t *row = (uint8_t *)fb_base + (size_t)(y + j) * fb_pitch;
        if (fb_native) {
            uint32_t *d = (uint32_t *)row + x;
            int i = 0;
            while (i < w && ((uintptr_t)(d + i) & 15u)) { d[i] = s[i]; ++i; }
            for (; i + 4 <= w; i += 4) _mm_store_si128((__m128i *)(d + i), _mm_loadu_si128((const __m128i *)(s + i)));
            for (; i < w; ++i) d[i] = s[i];
        } else if (fb_bpp == 32) {
            uint32_t *d = (uint32_t *)row + x;
            for (int i = 0; i < w; ++i) {
                uint32_t p = s[i];
                d[i] = (((p >> 16) & 255u) << fb_rs) | (((p >> 8) & 255u) << fb_gs) | ((p & 255u) << fb_bs);
            }
        } else {
            uint8_t *d = row + (size_t)x * 3;
            for (int i = 0; i < w; ++i) {
                uint32_t p = s[i];
                uint32_t v = (((p >> 16) & 255u) << fb_rs) | (((p >> 8) & 255u) << fb_gs) | ((p & 255u) << fb_bs);
                d[i * 3] = (uint8_t)v; d[i * 3 + 1] = (uint8_t)(v >> 8); d[i * 3 + 2] = (uint8_t)(v >> 16);
            }
        }
    }
}

void fos_panic_pixel_fill(int x, int y, int w, int h, uint32_t argb) {
    uint32_t v = (((argb >> 16) & 255u) << fb_rs) | (((argb >> 8) & 255u) << fb_gs) | ((argb & 255u) << fb_bs);
    for (int j = 0; j < h; ++j) {
        if ((uint32_t)(y + j) >= fb_h) break;
        uint8_t *row = (uint8_t *)fb_base + (size_t)(y + j) * fb_pitch;
        for (int i = 0; i < w; ++i) {
            if ((uint32_t)(x + i) >= fb_w) break;
            if (fb_bpp == 32) ((uint32_t *)row)[x + i] = v;
            else { uint8_t *d = row + (size_t)(x + i) * 3; d[0] = (uint8_t)v; d[1] = (uint8_t)(v >> 8); d[2] = (uint8_t)(v >> 16); }
        }
    }
}

int fos_panic_display(int *w, int *h) { *w = (int)fb_w; *h = (int)fb_h; return fb_base != 0; }

void fos_idle(void) { __asm__ volatile("sti\n\thlt" ::: "memory"); }

static uint8_t cmos(uint8_t reg) { outb(0x70, reg); return inb(0x71); }
static int bcd(uint8_t v, int is_bcd) { return is_bcd ? (v & 15) + (v >> 4) * 10 : v; }

void fos_rtc(FosTime *t) {
    uint8_t a, h, m, s, d, mo, y, c = 0;
    uint8_t h2, m2, s2, d2, mo2, y2;
    unsigned guard = 0;
    do { a = cmos(0x0a); } while ((a & 0x80) && ++guard < 100000);
    h = cmos(4); m = cmos(2); s = cmos(0); d = cmos(7); mo = cmos(8); y = cmos(9);
    do {
        h2 = h; m2 = m; s2 = s; d2 = d; mo2 = mo; y2 = y;
        a = cmos(0x0a);
        h = cmos(4); m = cmos(2); s = cmos(0); d = cmos(7); mo = cmos(8); y = cmos(9);
    } while ((h != h2 || m != m2 || s != s2 || d != d2 || mo != mo2 || y != y2) && ++guard < 8);
    uint8_t b = cmos(0x0b);
    c = cmos(0x32);
    int is_bcd = !(b & 4);
    int pm = h & 0x80;
    h &= 0x7f;
    int hour = bcd(h, is_bcd);
    if (!(b & 2)) {
        if (pm) hour = (hour % 12) + 12;
        else if (hour == 12) hour = 0;
    }
    int century = c ? bcd(c, is_bcd) : 20;
    t->hour = hour;
    t->minute = bcd(m, is_bcd);
    t->second = bcd(s, is_bcd);
    t->day = bcd(d, is_bcd);
    t->month = bcd(mo, is_bcd);
    t->year = century * 100 + bcd(y, is_bcd);
}

void fos_reboot(void) {
    __asm__ volatile("cli");
    for (unsigned i = 0; i < 100000; ++i) {
        if (!(inb(0x64) & 2u)) break;
    }
    outb(0x64, 0xfe);
    outb(0xcf9, 0x06);
    struct { uint16_t limit; uint64_t base; } __attribute__((packed)) empty = {0, 0};
    __asm__ volatile("lidt %0\n\tint3" :: "m"(empty));
    for (;;) __asm__ volatile("hlt");
}

void fos_poweroff(void) {
    outw(0x604, 0x2000);
    outw(0xb004, 0x2000);
    outw(0x4004, 0x3400);
    __asm__ volatile("cli");
    for (;;) __asm__ volatile("hlt");
}

void fos_crash(void) { __asm__ volatile("ud2"); }

void fos_sysinfo(FosSysInfo *s) {
    memset(s, 0, sizeof *s);
    fos_cpu_info(s);
    s->ram_kib = fos_ram_kib();
    s->ram_above_4g_kib = fos_ram_above_4g_kib();
    s->mapped_high_kib = fos_mapped_high_kib;
    s->fb_w = (int)fb_w; s->fb_h = (int)fb_h; s->fb_pitch = (int)fb_pitch; s->fb_bpp = (int)fb_bpp;
    s->fb_wc = fos_fb_wc;
}

void fos_panic_text(const char *msg);
int fos_keyboard_read(void);
int fos_mouse_read(void);

static FosApi api;
_Static_assert(offsetof(FosApi, process_run_elf) == 144, "Fabric os::run_elf ABI offset changed");
_Static_assert(offsetof(FosApi, process_spawn_elf) == 152, "Fabric os::spawn_elf ABI offset changed");

static void desktop_entry(void) { fos_payload_entry()(&api); }

double fos_desktop_run(double address, double pitch, double width, double height, double bpp) {
    uint64_t a = (uint64_t)address, p = (uint64_t)pitch, w = (uint64_t)width, h = (uint64_t)height, b = (uint64_t)bpp;
    const FosFb *fb = fos_fb();
    if (fb->valid && (!a || !w)) { a = fb->addr; p = fb->pitch; w = fb->width; h = fb->height; b = fb->bpp; }
    fos_display_init(a, p, w, h, b);
    fos_cpu_init();
    fos_vmm_init();
    fos_platform_init();
    if (!fos_boot_ready()) {
        fos_panic_text("The desktop could not be started.\n\nNo desktop.bin boot module was found, or no RAM above 16 MiB was reported.\nRebuild the ISO with run.sh or run.ps1 so grub.cfg lists build/iso/boot/assets.");
    }
    fos_tsc_calibrate();
    fos_map_high_memory();
    fos_fb_enable_wc();
    api = (FosApi){
        FOS_API_VERSION, fos_ms, fos_timer_ticks, fos_keyboard_read, fos_mouse_read, fos_idle, fos_rtc,
        fos_reboot, fos_poweroff, fos_crash, fos_module_count, fos_module_at, fos_module_find,
        fos_sysinfo, fos_display_size, fos_display_blit, fos_heap_base(), fos_heap_bytes(), fos_process_run_elf_api,
        fos_process_spawn_elf_api
    };
    fos_run_on_stack(desktop_entry, fos_stack_top());
    return 0.0;
}
