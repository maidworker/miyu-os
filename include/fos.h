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
typedef struct { int w, h; uint32_t *px; } Image;
typedef struct Font Font;
typedef struct { const char *name; const uint8_t *data; size_t size; } FosModule;
typedef struct { int hour, minute, second, day, month, year; } FosTime;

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

Image *png_decode(const uint8_t *data, size_t size);
Image *image_new(int w, int h);
Image *image_resize(const Image *src, int w, int h);
Image *image_cover(const Image *src, int w, int h);
void image_free(Image *img);

Font *font_load(const uint8_t *data, size_t size);
int font_ascent(Font *f, int px);
int font_line(Font *f, int px);
int font_width(Font *f, int px, const char *s);
int font_fit(Font *f, int px, const char *s, int max_w, char *out, int cap);
int font_glyph_cache_size(void);

extern uint32_t *gfx_px;
extern int gfx_w, gfx_h;
void gfx_init(int w, int h);
void gfx_set_clip(Rect r);
Rect gfx_get_clip(void);
Rect rect_intersect(Rect a, Rect b);
Rect rect_union(Rect a, Rect b);
int rect_empty(Rect r);
int rect_hit(Rect r, int x, int y);
Rect rect_inflate(Rect r, int d);

static inline uint32_t argb(int a, int r, int g, int b) {
    return ((uint32_t)a << 24) | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
}
static inline uint32_t rgb(int r, int g, int b) { return argb(255, r, g, b); }
static inline uint32_t with_alpha(uint32_t c, int a) { return (c & 0xffffffu) | ((uint32_t)a << 24); }

uint32_t mix(uint32_t a, uint32_t b, int t);
void gfx_fill(int x, int y, int w, int h, uint32_t c);
void gfx_shape(int x, int y, int w, int h, int rtl, int rtr, int rbr, int rbl, uint32_t fill, int bw, uint32_t border);
void gfx_round(int x, int y, int w, int h, int r, uint32_t c);
void gfx_round_border(int x, int y, int w, int h, int r, uint32_t fill, uint32_t border);
void gfx_circle(int cx, int cy, int r, uint32_t c);
void gfx_shadow(int x, int y, int w, int h, int r, int blur, int dy, int alpha);
void gfx_line(float x0, float y0, float x1, float y1, uint32_t c);
void gfx_gradient_v(int x, int y, int w, int h, uint32_t top, uint32_t bottom);
void gfx_image(const Image *img, int x, int y);
void gfx_image_tint(const Image *img, int x, int y, uint32_t c);
void gfx_copy_image(const Image *img, int x, int y);
int gfx_text(Font *f, int px, int x, int y, const char *s, uint32_t c);
void gfx_text_shadow(Font *f, int px, int x, int y, const char *s, uint32_t c, uint32_t shadow);
void gfx_present(Rect r, const Image *cursor, int cx, int cy);
void gfx_cursor_overlay(Rect r, const Image *cursor, int cx, int cy);

extern const uint8_t fos_fallback_font[96][16];
void gfx_fallback_text(uint32_t *dst, int stride, int x, int y, const char *s, uint32_t c);

void desktop_main(void);
