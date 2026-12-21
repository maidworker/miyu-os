#include "fos.h"

static inline int font_ifloor(float x) { int i = (int)x; return (float)i > x ? i - 1 : i; }
static inline int font_iceil(float x) { int i = (int)x; return (float)i < x ? i + 1 : i; }
static inline float font_cos(float x) { (void)x; return 1.0f; }

#define STBTT_malloc(x, u) ((void)(u), kmalloc(x))
#define STBTT_free(x, u) ((void)(u), kfree(x))
#define STBTT_assert(x) ((void)0)
#define STBTT_ifloor(x) font_ifloor((float)(x))
#define STBTT_iceil(x) font_iceil((float)(x))
#define STBTT_sqrt(x) __builtin_sqrt(x)
#define STBTT_pow(x, y) (x)
#define STBTT_fmod(x, y) (x)
#define STBTT_cos(x) font_cos((float)(x))
#define STBTT_acos(x) font_cos((float)(x))
#define STBTT_fabs(x) __builtin_fabs(x)
#define STBTT_strlen(x) strlen(x)
#define STBTT_memcpy memcpy
#define STBTT_memset memset
#define STB_TRUETYPE_IMPLEMENTATION
#include "../third_party/stb_truetype.h"

struct Font {
    stbtt_fontinfo info;
    int ascent, descent, gap;
};

typedef struct {
    Font *font;
    int px, cp, w, h, xoff, yoff;
    float adv;
    uint8_t *bmp;
} Glyph;

#define CACHE_SIZE 2048
static Glyph cache[CACHE_SIZE];
static int cache_count;

Font *font_load(const uint8_t *data, size_t size) {
    (void)size;
    Font *f = kzalloc(sizeof(Font));
    if (!f) return 0;
    int offset = stbtt_GetFontOffsetForIndex(data, 0);
    if (offset < 0 || !stbtt_InitFont(&f->info, data, offset)) { kfree(f); return 0; }
    stbtt_GetFontVMetrics(&f->info, &f->ascent, &f->descent, &f->gap);
    return f;
}

static float scale_for(Font *f, int px) { return stbtt_ScaleForMappingEmToPixels(&f->info, (float)px); }

int font_ascent(Font *f, int px) { return (int)((float)f->ascent * scale_for(f, px) + 0.5f); }

int font_line(Font *f, int px) {
    return (int)((float)(f->ascent - f->descent + f->gap) * scale_for(f, px) + 0.5f);
}

static Glyph *glyph_get(Font *f, int px, int cp) {
    uint32_t h = (uint32_t)(((uintptr_t)f >> 4) * 2654435761u) ^ (uint32_t)(px * 40503) ^ (uint32_t)(cp * 2246822519u);
    for (int i = 0; i < CACHE_SIZE; ++i) {
        Glyph *g = &cache[(h + (uint32_t)i) & (CACHE_SIZE - 1)];
        if (g->font == f && g->px == px && g->cp == cp) return g;
        if (!g->font) {
            float s = scale_for(f, px);
            int adv, lsb;
            stbtt_GetCodepointHMetrics(&f->info, cp, &adv, &lsb);
            g->font = f;
            g->px = px;
            g->cp = cp;
            g->adv = (float)adv * s;
            g->bmp = stbtt_GetCodepointBitmap(&f->info, s, s, cp, &g->w, &g->h, &g->xoff, &g->yoff);
            if (!g->bmp) { g->w = 0; g->h = 0; }
            ++cache_count;
            return g;
        }
    }
    return 0;
}

int font_glyph_cache_size(void) { return cache_count; }

static int utf8_next(const char **p) {
    const uint8_t *s = (const uint8_t *)*p;
    int c = s[0];
    if (c < 0x80) { *p += 1; return c; }
    if ((c & 0xe0) == 0xc0 && (s[1] & 0xc0) == 0x80) { *p += 2; return ((c & 0x1f) << 6) | (s[1] & 0x3f); }
    if ((c & 0xf0) == 0xe0 && (s[1] & 0xc0) == 0x80 && (s[2] & 0xc0) == 0x80) {
        *p += 3;
        return ((c & 0x0f) << 12) | ((s[1] & 0x3f) << 6) | (s[2] & 0x3f);
    }
    *p += 1;
    return '?';
}

int font_width(Font *f, int px, const char *s) {
    float w = 0;
    while (*s) {
        int cp = utf8_next(&s);
        Glyph *g = glyph_get(f, px, cp);
        if (g) w += g->adv;
    }
    return (int)(w + 0.5f);
}

int font_fit(Font *f, int px, const char *s, int max_w, char *out, int cap) {
    if (font_width(f, px, s) <= max_w) {
        int n = (int)strlen(s);
        if (n >= cap) n = cap - 1;
        memcpy(out, s, (size_t)n);
        out[n] = 0;
        return 0;
    }
    int ell = font_width(f, px, "\xe2\x80\xa6");
    float w = 0;
    int n = 0;
    const char *p = s;
    while (*p) {
        const char *q = p;
        int cp = utf8_next(&q);
        Glyph *g = glyph_get(f, px, cp);
        float adv = g ? g->adv : 0;
        if ((int)(w + adv) + ell > max_w) break;
        int len = (int)(q - p);
        if (n + len + 4 >= cap) break;
        memcpy(out + n, p, (size_t)len);
        n += len;
        w += adv;
        p = q;
    }
    memcpy(out + n, "\xe2\x80\xa6", 4);
    return 1;
}

int gfx_text(Font *f, int px, int x, int y, const char *s, uint32_t c) {
    if (!f) return x;
    Rect clip = gfx_get_clip();
    int baseline = y + font_ascent(f, px);
    float pen = (float)x;
    int alpha = (int)(c >> 24);
    int cr = (int)((c >> 16) & 255), cg = (int)((c >> 8) & 255), cb = (int)(c & 255);
    while (*s) {
        int cp = utf8_next(&s);
        Glyph *g = glyph_get(f, px, cp);
        if (!g) continue;
        int gx = (int)(pen + 0.5f) + g->xoff, gy = baseline + g->yoff;
        pen += g->adv;
        if (!g->bmp) continue;
        int x0 = gx < clip.x ? clip.x : gx, y0 = gy < clip.y ? clip.y : gy;
        int x1 = gx + g->w > clip.x + clip.w ? clip.x + clip.w : gx + g->w;
        int y1 = gy + g->h > clip.y + clip.h ? clip.y + clip.h : gy + g->h;
        for (int yy = y0; yy < y1; ++yy) {
            const uint8_t *m = g->bmp + (size_t)(yy - gy) * (size_t)g->w + (size_t)(x0 - gx);
            uint32_t *d = gfx_px + (size_t)yy * (size_t)gfx_w + x0;
            for (int xx = x0; xx < x1; ++xx, ++m, ++d) {
                int a = *m;
                if (!a) continue;
                a = a * alpha / 255;
                uint32_t dp = *d;
                int dr = (int)((dp >> 16) & 255), dg = (int)((dp >> 8) & 255), db = (int)(dp & 255);
                int t;
                t = cr * a + dr * (255 - a) + 128; dr = (t + (t >> 8)) >> 8;
                t = cg * a + dg * (255 - a) + 128; dg = (t + (t >> 8)) >> 8;
                t = cb * a + db * (255 - a) + 128; db = (t + (t >> 8)) >> 8;
                *d = 0xff000000u | ((uint32_t)dr << 16) | ((uint32_t)dg << 8) | (uint32_t)db;
            }
        }
    }
    return (int)(pen + 0.5f);
}

void gfx_text_shadow(Font *f, int px, int x, int y, const char *s, uint32_t c, uint32_t shadow) {
    gfx_text(f, px, x + 1, y + 1, s, shadow);
    gfx_text(f, px, x, y, s, c);
}
