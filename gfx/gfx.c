#include "fos.h"
#include <emmintrin.h>

uint32_t *gfx_px;
int gfx_w, gfx_h;
static Rect clip;

void gfx_init(int w, int h) {
    gfx_w = w;
    gfx_h = h;
    gfx_px = kzalloc((size_t)w * (size_t)h * 4u);
    clip = (Rect){0, 0, w, h};
}

void gfx_set_clip(Rect r) { clip = rect_intersect(r, (Rect){0, 0, gfx_w, gfx_h}); }
Rect gfx_get_clip(void) { return clip; }

Rect rect_intersect(Rect a, Rect b) {
    int x0 = a.x > b.x ? a.x : b.x, y0 = a.y > b.y ? a.y : b.y;
    int x1 = a.x + a.w < b.x + b.w ? a.x + a.w : b.x + b.w;
    int y1 = a.y + a.h < b.y + b.h ? a.y + a.h : b.y + b.h;
    if (x1 <= x0 || y1 <= y0) return (Rect){0, 0, 0, 0};
    return (Rect){x0, y0, x1 - x0, y1 - y0};
}

Rect rect_union(Rect a, Rect b) {
    if (rect_empty(a)) return b;
    if (rect_empty(b)) return a;
    int x0 = a.x < b.x ? a.x : b.x, y0 = a.y < b.y ? a.y : b.y;
    int x1 = a.x + a.w > b.x + b.w ? a.x + a.w : b.x + b.w;
    int y1 = a.y + a.h > b.y + b.h ? a.y + a.h : b.y + b.h;
    return (Rect){x0, y0, x1 - x0, y1 - y0};
}

int rect_empty(Rect r) { return r.w <= 0 || r.h <= 0; }
int rect_hit(Rect r, int x, int y) { return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h; }
Rect rect_inflate(Rect r, int d) { return (Rect){r.x - d, r.y - d, r.w + 2 * d, r.h + 2 * d}; }

static inline int blend_channel(int s, int d, int a) {
    int t = s * a + d * (255 - a) + 128;
    return (t + (t >> 8)) >> 8;
}

static inline uint32_t over(uint32_t d, uint32_t c, int a) {
    if (a >= 255) return 0xff000000u | (c & 0xffffffu);
    if (a <= 0) return d;
    int r = blend_channel((int)((c >> 16) & 255), (int)((d >> 16) & 255), a);
    int g = blend_channel((int)((c >> 8) & 255), (int)((d >> 8) & 255), a);
    int b = blend_channel((int)(c & 255), (int)(d & 255), a);
    return 0xff000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
}

uint32_t mix(uint32_t a, uint32_t b, int t) {
    int ch[4];
    for (int i = 0; i < 4; ++i) {
        int s = (int)((a >> (i * 8)) & 255), e = (int)((b >> (i * 8)) & 255);
        ch[i] = s + (e - s) * t / 255;
    }
    return ((uint32_t)ch[3] << 24) | ((uint32_t)ch[2] << 16) | ((uint32_t)ch[1] << 8) | (uint32_t)ch[0];
}

void gfx_fill(int x, int y, int w, int h, uint32_t c) {
    Rect r = rect_intersect((Rect){x, y, w, h}, clip);
    if (rect_empty(r)) return;
    int a = (int)(c >> 24);
    if (a == 0) return;
    if (a == 255) {
        uint32_t v = c | 0xff000000u;
        for (int yy = r.y; yy < r.y + r.h; ++yy) {
            uint32_t *d = gfx_px + (size_t)yy * (size_t)gfx_w + r.x;
            for (int xx = 0; xx < r.w; ++xx) d[xx] = v;
        }
        return;
    }
    for (int yy = r.y; yy < r.y + r.h; ++yy) {
        uint32_t *d = gfx_px + (size_t)yy * (size_t)gfx_w + r.x;
        for (int xx = 0; xx < r.w; ++xx) d[xx] = over(d[xx], c, a);
    }
}

static inline float clamp01(float v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }
static inline float fabs_f(float v) { return v < 0 ? -v : v; }

static inline void put_cov(int x, int y, uint32_t c, float cov) {
    int a = (int)((float)(c >> 24) * cov + 0.5f);
    if (a <= 0) return;
    uint32_t *d = gfx_px + (size_t)y * (size_t)gfx_w + x;
    *d = over(*d, c, a);
}

typedef struct {
    float cx, cy, hw, hh, rtl, rtr, rbr, rbl;
    int bw;
    uint32_t fill, border;
} Shape;

static void shape_pixel(const Shape *s, int xx, int yy) {
    float px = (float)xx + 0.5f - s->cx, py = (float)yy + 0.5f - s->cy;
    float r = px < 0 ? (py < 0 ? s->rtl : s->rbl) : (py < 0 ? s->rtr : s->rbr);
    float qx = fabs_f(px) - s->hw + r, qy = fabs_f(py) - s->hh + r;
    float mx = qx > 0 ? qx : 0, my = qy > 0 ? qy : 0;
    float inside = qx > qy ? qx : qy;
    if (inside > 0) inside = 0;
    float d = __builtin_sqrtf(mx * mx + my * my) + inside - r;
    float outer = clamp01(0.5f - d);
    if (outer <= 0) return;
    if (s->bw > 0) {
        float inner = clamp01(0.5f - (d + (float)s->bw));
        if (s->fill >> 24) put_cov(xx, yy, s->fill, outer);
        put_cov(xx, yy, s->border, outer - inner);
    } else {
        put_cov(xx, yy, s->fill, outer);
    }
}

void gfx_shape(int x, int y, int w, int h, int rtl, int rtr, int rbr, int rbl, uint32_t fill, int bw, uint32_t border) {
    Rect r = rect_intersect((Rect){x, y, w, h}, clip);
    if (rect_empty(r)) return;
    Shape s = { (float)x + (float)w * 0.5f, (float)y + (float)h * 0.5f, (float)w * 0.5f, (float)h * 0.5f,
                (float)rtl, (float)rtr, (float)rbr, (float)rbl, bw, fill, border };
    int top = rtl > rtr ? rtl : rtr, bottom = rbl > rbr ? rbl : rbr;
    for (int yy = r.y; yy < r.y + r.h; ++yy) {
        int ry = yy - y;
        int side = ry < top ? top : (ry >= h - bottom ? bottom : 0);
        if (side < bw) side = bw;
        if (ry < bw || ry >= h - bw) side = w;
        if (side * 2 >= w) {
            for (int xx = r.x; xx < r.x + r.w; ++xx) shape_pixel(&s, xx, yy);
            continue;
        }
        int xa = x + side, xb = x + w - side;
        int x1 = r.x + r.w;
        for (int xx = r.x; xx < xa && xx < x1; ++xx) shape_pixel(&s, xx, yy);
        int sa = xa > r.x ? xa : r.x, sb = xb < x1 ? xb : x1;
        if (sb > sa && (fill >> 24)) {
            int a = (int)(fill >> 24);
            uint32_t *d = gfx_px + (size_t)yy * (size_t)gfx_w;
            if (a == 255) {
                for (int xx = sa; xx < sb; ++xx) d[xx] = fill | 0xff000000u;
            } else {
                for (int xx = sa; xx < sb; ++xx) d[xx] = over(d[xx], fill, a);
            }
        }
        for (int xx = xb > r.x ? xb : r.x; xx < x1; ++xx) shape_pixel(&s, xx, yy);
    }
}

void gfx_round(int x, int y, int w, int h, int r, uint32_t c) { gfx_shape(x, y, w, h, r, r, r, r, c, 0, 0); }

void gfx_round_border(int x, int y, int w, int h, int r, uint32_t fill, uint32_t border) {
    gfx_shape(x, y, w, h, r, r, r, r, fill, 1, border);
}

void gfx_circle(int cx, int cy, int r, uint32_t c) { gfx_shape(cx - r, cy - r, 2 * r, 2 * r, r, r, r, r, c, 0, 0); }

void gfx_shadow(int x, int y, int w, int h, int r, int blur, int dy, int alpha) {
    Rect outer = rect_intersect((Rect){x - blur, y - blur + dy, w + 2 * blur, h + 2 * blur}, clip);
    if (rect_empty(outer)) return;
    Rect skip = {x + r, y + r, w - 2 * r, h - 2 * r};
    float cx = (float)x + (float)w * 0.5f, cy = (float)y + (float)dy + (float)h * 0.5f;
    float hw = (float)w * 0.5f, hh = (float)h * 0.5f, fr = (float)r, inv = 1.0f / (float)blur;
    for (int yy = outer.y; yy < outer.y + outer.h; ++yy) {
        int in_rows = yy >= skip.y && yy < skip.y + skip.h;
        for (int xx = outer.x; xx < outer.x + outer.w; ++xx) {
            if (in_rows && xx >= skip.x && xx < skip.x + skip.w) { xx = skip.x + skip.w - 1; continue; }
            float px = (float)xx + 0.5f - cx, py = (float)yy + 0.5f - cy;
            float qx = fabs_f(px) - hw + fr, qy = fabs_f(py) - hh + fr;
            float mx = qx > 0 ? qx : 0, my = qy > 0 ? qy : 0;
            float inside = qx > qy ? qx : qy;
            if (inside > 0) inside = 0;
            float d = __builtin_sqrtf(mx * mx + my * my) + inside - fr;
            float t = clamp01(d * inv);
            float a = (float)alpha * (1.0f - t) * (1.0f - t);
            int ia = (int)(a + 0.5f);
            if (ia <= 0) continue;
            uint32_t *p = gfx_px + (size_t)yy * (size_t)gfx_w + xx;
            *p = over(*p, 0xff000000u, ia);
        }
    }
}

static void plot(int x, int y, uint32_t c, float cov) {
    if (x < clip.x || y < clip.y || x >= clip.x + clip.w || y >= clip.y + clip.h) return;
    put_cov(x, y, c, cov);
}

void gfx_line(float x0, float y0, float x1, float y1, uint32_t c) {
    int steep = fabs_f(y1 - y0) > fabs_f(x1 - x0);
    if (steep) { float t = x0; x0 = y0; y0 = t; t = x1; x1 = y1; y1 = t; }
    if (x0 > x1) { float t = x0; x0 = x1; x1 = t; t = y0; y0 = y1; y1 = t; }
    float dx = x1 - x0, dy = y1 - y0;
    float grad = dx == 0 ? 1.0f : dy / dx;
    int xa = (int)(x0 + 0.5f), xb = (int)(x1 + 0.5f);
    float y = y0 + grad * ((float)xa - x0);
    for (int x = xa; x <= xb; ++x) {
        int iy = (int)y;
        float f = y - (float)iy;
        if (steep) {
            plot(iy, x, c, 1.0f - f);
            plot(iy + 1, x, c, f);
        } else {
            plot(x, iy, c, 1.0f - f);
            plot(x, iy + 1, c, f);
        }
        y += grad;
    }
}

void gfx_gradient_v(int x, int y, int w, int h, uint32_t top, uint32_t bottom) {
    for (int i = 0; i < h; ++i) gfx_fill(x, y + i, w, 1, mix(top, bottom, h > 1 ? i * 255 / (h - 1) : 0));
}

void gfx_image(const Image *img, int x, int y) {
    Rect r = rect_intersect((Rect){x, y, img->w, img->h}, clip);
    if (rect_empty(r)) return;
    for (int yy = r.y; yy < r.y + r.h; ++yy) {
        const uint32_t *s = img->px + (size_t)(yy - y) * (size_t)img->w + (size_t)(r.x - x);
        uint32_t *d = gfx_px + (size_t)yy * (size_t)gfx_w + r.x;
        for (int xx = 0; xx < r.w; ++xx) {
            int a = (int)(s[xx] >> 24);
            if (a == 255) d[xx] = s[xx];
            else if (a) d[xx] = over(d[xx], s[xx], a);
        }
    }
}

void gfx_image_tint(const Image *img, int x, int y, uint32_t c) {
    Rect r = rect_intersect((Rect){x, y, img->w, img->h}, clip);
    if (rect_empty(r)) return;
    int ca = (int)(c >> 24);
    for (int yy = r.y; yy < r.y + r.h; ++yy) {
        const uint32_t *s = img->px + (size_t)(yy - y) * (size_t)img->w + (size_t)(r.x - x);
        uint32_t *d = gfx_px + (size_t)yy * (size_t)gfx_w + r.x;
        for (int xx = 0; xx < r.w; ++xx) {
            int a = (int)(s[xx] >> 24) * ca / 255;
            if (a) d[xx] = over(d[xx], c, a);
        }
    }
}

void gfx_copy_image(const Image *img, int x, int y) {
    Rect r = rect_intersect((Rect){x, y, img->w, img->h}, clip);
    if (rect_empty(r)) return;
    for (int yy = r.y; yy < r.y + r.h; ++yy) {
        const uint32_t *s = img->px + (size_t)(yy - y) * (size_t)img->w + (size_t)(r.x - x);
        uint32_t *d = gfx_px + (size_t)yy * (size_t)gfx_w + r.x;
        int n = r.w, i = 0;
        for (; i + 4 <= n; i += 4) _mm_storeu_si128((__m128i *)(d + i), _mm_loadu_si128((const __m128i *)(s + i)));
        for (; i < n; ++i) d[i] = s[i];
    }
}

void gfx_cursor_overlay(Rect r, const Image *cursor, int cx, int cy) {
    if (!cursor) return;
    Rect cr = rect_intersect(rect_intersect((Rect){cx, cy, cursor->w, cursor->h}, r), (Rect){0, 0, gfx_w, gfx_h});
    if (rect_empty(cr)) return;
    static uint32_t tmp[64 * 64];
    if (cr.w > 64 || cr.h > 64) return;
    for (int yy = 0; yy < cr.h; ++yy) {
        const uint32_t *bb = gfx_px + (size_t)(cr.y + yy) * (size_t)gfx_w + cr.x;
        const uint32_t *cs = cursor->px + (size_t)(cr.y + yy - cy) * (size_t)cursor->w + (size_t)(cr.x - cx);
        for (int xx = 0; xx < cr.w; ++xx) {
            int a = (int)(cs[xx] >> 24);
            tmp[yy * cr.w + xx] = a == 255 ? cs[xx] : (a ? over(bb[xx], cs[xx], a) : bb[xx]);
        }
    }
    fos_display_blit(tmp, cr.w, cr.x, cr.y, cr.w, cr.h);
}

void gfx_present(Rect r, const Image *cursor, int cx, int cy) {
    r = rect_intersect(r, (Rect){0, 0, gfx_w, gfx_h});
    if (rect_empty(r)) return;
    fos_display_blit(gfx_px + (size_t)r.y * (size_t)gfx_w + r.x, gfx_w, r.x, r.y, r.w, r.h);
    gfx_cursor_overlay(r, cursor, cx, cy);
}

void gfx_fallback_text(uint32_t *dst, int stride, int x, int y, const char *s, uint32_t c) {
    for (; *s; ++s, x += 8) {
        int ch = (uint8_t)*s;
        if (ch < 32 || ch > 127) ch = '?';
        const uint8_t *g = fos_fallback_font[ch - 32];
        for (int yy = 0; yy < 16; ++yy)
            for (int xx = 0; xx < 8; ++xx)
                if (g[yy] & (0x80u >> xx)) dst[(size_t)(y + yy) * (size_t)stride + (size_t)(x + xx)] = c;
    }
}
