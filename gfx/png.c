#include "fos.h"

typedef struct {
    uint16_t count[16];
    uint16_t symbol[288];
} Huff;

typedef struct {
    const uint8_t *in;
    size_t len, pos;
    uint32_t bitbuf;
    int bitcnt;
    uint8_t *out;
    size_t cap, n;
    int err;
} Z;

static int zbits(Z *s, int need) {
    uint32_t v = s->bitbuf;
    while (s->bitcnt < need) {
        if (s->pos >= s->len) { s->err = 1; return 0; }
        v |= (uint32_t)s->in[s->pos++] << s->bitcnt;
        s->bitcnt += 8;
    }
    s->bitbuf = v >> need;
    s->bitcnt -= need;
    return (int)(v & ((1u << need) - 1u));
}

static void huff_build(Huff *h, const uint8_t *lengths, int n) {
    uint16_t offs[16];
    for (int i = 0; i < 16; ++i) h->count[i] = 0;
    for (int i = 0; i < n; ++i) h->count[lengths[i]]++;
    offs[1] = 0;
    for (int i = 1; i < 15; ++i) offs[i + 1] = (uint16_t)(offs[i] + h->count[i]);
    for (int i = 0; i < n; ++i)
        if (lengths[i]) h->symbol[offs[lengths[i]]++] = (uint16_t)i;
}

static int huff_decode(Z *s, const Huff *h) {
    int code = 0, first = 0, index = 0;
    for (int len = 1; len <= 15; ++len) {
        code |= zbits(s, 1);
        if (s->err) return -1;
        int count = h->count[len];
        if (code - count < first) return h->symbol[index + (code - first)];
        index += count;
        first += count;
        first <<= 1;
        code <<= 1;
    }
    return -1;
}

static const uint16_t len_base[29] = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258};
static const uint8_t len_extra[29] = {0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0};
static const uint16_t dist_base[30] = {1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577};
static const uint8_t dist_extra[30] = {0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13};

static int inflate_codes(Z *s, const Huff *lit, const Huff *dist) {
    for (;;) {
        int sym = huff_decode(s, lit);
        if (sym < 0) return 1;
        if (sym < 256) {
            if (s->n >= s->cap) return 1;
            s->out[s->n++] = (uint8_t)sym;
        } else if (sym == 256) {
            return 0;
        } else {
            sym -= 257;
            if (sym >= 29) return 1;
            int len = len_base[sym] + zbits(s, len_extra[sym]);
            int ds = huff_decode(s, dist);
            if (ds < 0 || ds >= 30) return 1;
            size_t d = (size_t)dist_base[ds] + (size_t)zbits(s, dist_extra[ds]);
            if (s->err || d > s->n || s->n + (size_t)len > s->cap) return 1;
            for (int i = 0; i < len; ++i, ++s->n) s->out[s->n] = s->out[s->n - d];
        }
    }
}

static int inflate_block_dynamic(Z *s) {
    static const uint8_t order[19] = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15};
    uint8_t lengths[320];
    Huff lit, dist, lencode;
    int nlen = zbits(s, 5) + 257, ndist = zbits(s, 5) + 1, ncode = zbits(s, 4) + 4;
    if (s->err || nlen > 286 || ndist > 30) return 1;
    for (int i = 0; i < 19; ++i) lengths[i] = 0;
    for (int i = 0; i < ncode; ++i) lengths[order[i]] = (uint8_t)zbits(s, 3);
    huff_build(&lencode, lengths, 19);
    int idx = 0;
    while (idx < nlen + ndist) {
        int sym = huff_decode(s, &lencode);
        if (sym < 0) return 1;
        if (sym < 16) {
            lengths[idx++] = (uint8_t)sym;
        } else {
            int prev = 0, rep;
            if (sym == 16) {
                if (idx == 0) return 1;
                prev = lengths[idx - 1];
                rep = 3 + zbits(s, 2);
            } else if (sym == 17) {
                rep = 3 + zbits(s, 3);
            } else {
                rep = 11 + zbits(s, 7);
            }
            if (idx + rep > nlen + ndist) return 1;
            while (rep--) lengths[idx++] = (uint8_t)prev;
        }
    }
    huff_build(&lit, lengths, nlen);
    huff_build(&dist, lengths + nlen, ndist);
    return inflate_codes(s, &lit, &dist);
}

static int inflate_block_fixed(Z *s) {
    uint8_t lengths[320];
    Huff lit, dist;
    int i = 0;
    for (; i < 144; ++i) lengths[i] = 8;
    for (; i < 256; ++i) lengths[i] = 9;
    for (; i < 280; ++i) lengths[i] = 7;
    for (; i < 288; ++i) lengths[i] = 8;
    huff_build(&lit, lengths, 288);
    for (i = 0; i < 30; ++i) lengths[i] = 5;
    huff_build(&dist, lengths, 30);
    return inflate_codes(s, &lit, &dist);
}

static int zlib_inflate(const uint8_t *in, size_t in_len, uint8_t *out, size_t cap) {
    if (in_len < 2) return 1;
    Z s = { in, in_len, 2, 0, 0, out, cap, 0, 0 };
    int last;
    do {
        last = zbits(&s, 1);
        int type = zbits(&s, 2);
        if (s.err) return 1;
        if (type == 0) {
            s.bitbuf = 0;
            s.bitcnt = 0;
            if (s.pos + 4 > s.len) return 1;
            unsigned len = s.in[s.pos] | (s.in[s.pos + 1] << 8);
            s.pos += 4;
            if (s.pos + len > s.len || s.n + len > s.cap) return 1;
            memcpy(s.out + s.n, s.in + s.pos, len);
            s.pos += len;
            s.n += len;
        } else if (type == 1) {
            if (inflate_block_fixed(&s)) return 1;
        } else if (type == 2) {
            if (inflate_block_dynamic(&s)) return 1;
        } else {
            return 1;
        }
    } while (!last);
    return s.n == cap ? 0 : 1;
}

static uint32_t be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static int paeth(int a, int b, int c) {
    int p = a + b - c;
    int pa = p > a ? p - a : a - p, pb = p > b ? p - b : b - p, pc = p > c ? p - c : c - p;
    if (pa <= pb && pa <= pc) return a;
    return pb <= pc ? b : c;
}

Image *image_new(int w, int h) {
    if (w <= 0 || h <= 0) return 0;
    Image *img = kmalloc(sizeof(Image));
    if (!img) return 0;
    img->px = kmalloc((size_t)w * (size_t)h * 4u);
    if (!img->px) { kfree(img); return 0; }
    img->w = w;
    img->h = h;
    return img;
}

void image_free(Image *img) {
    if (!img) return;
    kfree(img->px);
    kfree(img);
}

Image *png_decode(const uint8_t *d, size_t n) {
    static const uint8_t sig[8] = {137, 80, 78, 71, 13, 10, 26, 10};
    if (n < 33 || memcmp(d, sig, 8)) return 0;
    uint32_t w = 0, h = 0;
    int depth = 0, ctype = 0;
    uint8_t pal[768], trans[256];
    memset(pal, 0, sizeof pal);
    memset(trans, 255, sizeof trans);
    uint8_t *idat = 0;
    size_t idat_len = 0;
    size_t pos = 8;
    while (pos + 12 <= n) {
        uint32_t len = be32(d + pos);
        const uint8_t *type = d + pos + 4, *body = d + pos + 8;
        if (pos + 12 + (size_t)len > n) break;
        if (!memcmp(type, "IHDR", 4) && len >= 13) {
            w = be32(body);
            h = be32(body + 4);
            depth = body[8];
            ctype = body[9];
            if (body[12] != 0) return 0;
        } else if (!memcmp(type, "PLTE", 4)) {
            memcpy(pal, body, len > 768 ? 768 : len);
        } else if (!memcmp(type, "tRNS", 4) && ctype == 3) {
            memcpy(trans, body, len > 256 ? 256 : len);
        } else if (!memcmp(type, "IDAT", 4)) {
            uint8_t *grown = kmalloc(idat_len + len);
            if (!grown) { kfree(idat); return 0; }
            if (idat) { memcpy(grown, idat, idat_len); kfree(idat); }
            memcpy(grown + idat_len, body, len);
            idat = grown;
            idat_len += len;
        } else if (!memcmp(type, "IEND", 4)) {
            break;
        }
        pos += 12 + (size_t)len;
    }
    int channels = ctype == 0 ? 1 : ctype == 2 ? 3 : ctype == 3 ? 1 : ctype == 4 ? 2 : ctype == 6 ? 4 : 0;
    if (!idat || !w || !h || w > 4096 || h > 4096 || !channels || (depth != 8 && depth != 16) || (ctype == 3 && depth != 8)) {
        kfree(idat);
        return 0;
    }
    int bytes_per_sample = depth / 8;
    size_t bpp = (size_t)channels * (size_t)bytes_per_sample;
    size_t stride = (size_t)w * bpp;
    size_t raw_size = (stride + 1) * h;
    uint8_t *raw = kmalloc(raw_size);
    if (!raw) { kfree(idat); return 0; }
    int bad = zlib_inflate(idat, idat_len, raw, raw_size);
    kfree(idat);
    if (bad) { kfree(raw); return 0; }
    for (uint32_t y = 0; y < h; ++y) {
        uint8_t *row = raw + y * (stride + 1);
        uint8_t filter = row[0];
        uint8_t *cur = row + 1;
        const uint8_t *prev = y ? raw + (y - 1) * (stride + 1) + 1 : 0;
        for (size_t i = 0; i < stride; ++i) {
            int a = i >= bpp ? cur[i - bpp] : 0;
            int b = prev ? prev[i] : 0;
            int c = (prev && i >= bpp) ? prev[i - bpp] : 0;
            int add = 0;
            switch (filter) {
                case 1: add = a; break;
                case 2: add = b; break;
                case 3: add = (a + b) >> 1; break;
                case 4: add = paeth(a, b, c); break;
                default: break;
            }
            cur[i] = (uint8_t)(cur[i] + add);
        }
    }
    Image *img = image_new((int)w, (int)h);
    if (!img) { kfree(raw); return 0; }
    for (uint32_t y = 0; y < h; ++y) {
        const uint8_t *row = raw + y * (stride + 1) + 1;
        uint32_t *out = img->px + (size_t)y * w;
        for (uint32_t x = 0; x < w; ++x) {
            const uint8_t *p = row + (size_t)x * bpp;
            int r, g, b, a = 255;
            int step = bytes_per_sample;
            if (ctype == 0) { r = g = b = p[0]; }
            else if (ctype == 4) { r = g = b = p[0]; a = p[step]; }
            else if (ctype == 2) { r = p[0]; g = p[step]; b = p[2 * step]; }
            else if (ctype == 6) { r = p[0]; g = p[step]; b = p[2 * step]; a = p[3 * step]; }
            else { r = pal[p[0] * 3]; g = pal[p[0] * 3 + 1]; b = pal[p[0] * 3 + 2]; a = trans[p[0]]; }
            out[x] = argb(a, r, g, b);
        }
    }
    kfree(raw);
    return img;
}

static Image *resample(const Image *src, float cx, float cy, float cw, float ch, int w, int h) {
    Image *dst = image_new(w, h);
    if (!dst) return 0;
    float sx = cw / (float)w, sy = ch / (float)h;
    int kx = (int)sx + (sx > (float)(int)sx ? 1 : 0), ky = (int)sy + (sy > (float)(int)sy ? 1 : 0);
    if (kx < 1) kx = 1;
    if (ky < 1) ky = 1;
    if (kx > 4) kx = 4;
    if (ky > 4) ky = 4;
    float inv = 1.0f / (float)(kx * ky);
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            float sa = 0, sr = 0, sg = 0, sb = 0;
            for (int j = 0; j < ky; ++j) {
                float fy = cy + ((float)y + ((float)j + 0.5f) / (float)ky) * sy - 0.5f;
                int y0 = (int)fy;
                if (fy < 0) { y0 = 0; fy = 0; }
                float ty = fy - (float)y0;
                int y1 = y0 + 1;
                if (y0 >= src->h) { y0 = src->h - 1; ty = 0; }
                if (y1 >= src->h) y1 = src->h - 1;
                for (int i = 0; i < kx; ++i) {
                    float fx = cx + ((float)x + ((float)i + 0.5f) / (float)kx) * sx - 0.5f;
                    int x0 = (int)fx;
                    if (fx < 0) { x0 = 0; fx = 0; }
                    float tx = fx - (float)x0;
                    int x1 = x0 + 1;
                    if (x0 >= src->w) { x0 = src->w - 1; tx = 0; }
                    if (x1 >= src->w) x1 = src->w - 1;
                    uint32_t p[4] = {
                        src->px[(size_t)y0 * src->w + x0], src->px[(size_t)y0 * src->w + x1],
                        src->px[(size_t)y1 * src->w + x0], src->px[(size_t)y1 * src->w + x1]
                    };
                    float wgt[4] = { (1 - tx) * (1 - ty), tx * (1 - ty), (1 - tx) * ty, tx * ty };
                    for (int k = 0; k < 4; ++k) {
                        float a = (float)(p[k] >> 24) * wgt[k];
                        sa += a;
                        sr += (float)((p[k] >> 16) & 255) * a;
                        sg += (float)((p[k] >> 8) & 255) * a;
                        sb += (float)(p[k] & 255) * a;
                    }
                }
            }
            uint32_t out = 0;
            if (sa > 0.0001f) {
                int a = (int)(sa * inv + 0.5f);
                int r = (int)(sr / sa + 0.5f), g = (int)(sg / sa + 0.5f), b = (int)(sb / sa + 0.5f);
                if (a > 255) a = 255;
                if (r > 255) r = 255;
                if (g > 255) g = 255;
                if (b > 255) b = 255;
                out = argb(a, r, g, b);
            }
            dst->px[(size_t)y * w + x] = out;
        }
    }
    return dst;
}

Image *image_resize(const Image *src, int w, int h) {
    return resample(src, 0, 0, (float)src->w, (float)src->h, w, h);
}

Image *image_cover(const Image *src, int w, int h) {
    float scale_x = (float)w / (float)src->w, scale_y = (float)h / (float)src->h;
    float scale = scale_x > scale_y ? scale_x : scale_y;
    float cw = (float)w / scale, ch = (float)h / scale;
    return resample(src, ((float)src->w - cw) * 0.5f, ((float)src->h - ch) * 0.5f, cw, ch, w, h);
}
