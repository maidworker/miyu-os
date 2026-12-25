#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef FOS_HOST
#include <string.h>
#else
void *memcpy(void *, const void *, size_t);
void *memmove(void *, const void *, size_t);
void *memset(void *, int, size_t);
int memcmp(const void *, const void *, size_t);
size_t strlen(const char *);
int strcmp(const char *, const char *);
int strncmp(const char *, const char *, size_t);
#endif

#define FOS_VERSION "0.6.0-dev"

typedef struct { int x, y, w, h; } Rect;
typedef struct Font Font;
typedef struct { const char *name; const uint8_t *data; size_t size; } FosModule;
typedef struct { int hour, minute, second, day, month, year; } FosTime;
typedef struct {
    char model[32];
    uint8_t mac[6];
    uint8_t reserved[2];
    uint32_t vendor;
    uint32_t device;
    uint32_t nic_count;
    uint32_t ready;
} FosNetInfo;

enum {
    CPU_SSE2 = 1, CPU_SSE41 = 2, CPU_SSE42 = 4, CPU_AVX = 8, CPU_AVX2 = 16,
    CPU_NX = 32, CPU_PAT = 64, CPU_APIC = 128, CPU_RDRAND = 256, CPU_1GPAGES = 512
};

typedef struct {
    char vendor[13];
    char brand[49];
    uint32_t features;
    uint64_t ram_kib, ram_above_4g_kib, mapped_high_kib;
    int fb_w, fb_h, fb_pitch, fb_bpp, fb_wc;
    uint64_t tsc_khz;
} FosSysInfo;

int kfmt(char *buf, size_t cap, const char *fmt, ...);

#define FOS_API_VERSION 1u
typedef struct {
    uint32_t version;
    uint64_t (*ms)(void);
    uint64_t (*timer_ticks)(void);
    int (*keyboard_read)(void);
    int (*mouse_read)(void);
    void (*idle)(void);
    void (*rtc)(FosTime *);
    void (*reboot)(void);
    void (*poweroff)(void);
    void (*crash)(void);
    int (*module_count)(void);
    const FosModule *(*module_at)(int);
    const FosModule *(*module_find)(const char *);
    void (*sysinfo)(FosSysInfo *);
    void (*display_size)(int *, int *);
    void (*display_blit)(const uint32_t *, int, int, int, int, int);
    void *heap_base;
    uint64_t heap_size;
    void (*network_status)(FosNetInfo *);
} FosApi;

typedef struct {
    char magic[8];
    uint32_t image_size, mem_size, entry, reloc_count;
} FosPayloadHeader;

void heap_init(void *base, size_t size);
void *kmalloc(size_t size);
void *kzalloc(size_t size);
void kfree(void *p);
size_t heap_used(void);
size_t heap_size(void);

uint64_t fos_ms(void);
uint64_t fos_timer_ticks(void);
int fos_keyboard_read(void);
int fos_mouse_read(void);
void fos_idle(void);
void fos_rtc(FosTime *t);
void fos_reboot(void);
void fos_poweroff(void);
void fos_crash(void);
int fos_module_count(void);
const FosModule *fos_module_at(int i);
const FosModule *fos_module_find(const char *name);
void fos_sysinfo(FosSysInfo *s);
void fos_display_size(int *w, int *h);
void fos_display_blit(const uint32_t *src, int stride, int x, int y, int w, int h);
void fos_network_status(FosNetInfo *status);

Font *font_load(const uint8_t *data, size_t size);
int font_ascent(Font *f, int px);
int font_line(Font *f, int px);
int font_width(Font *f, int px, const char *s);
int font_fit(Font *f, int px, const char *s, int max_w, char *out, int cap);
int font_glyph_cache_size(void);

int gfx_text(Font *f, int px, int x, int y, const char *s, uint32_t c);
