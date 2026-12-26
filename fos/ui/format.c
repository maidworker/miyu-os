#include "fos.h"
#include <stdarg.h>

static int put_num(char *buf, size_t cap, size_t pos, uint64_t v, int base, int width, int zero) {
    char tmp[24];
    int n = 0;
    do {
        int d = (int)(v % (uint64_t)base);
        tmp[n++] = (char)(d < 10 ? '0' + d : 'a' + d - 10);
        v /= (uint64_t)base;
    } while (v && n < 23);
    while (n < width && n < 23) tmp[n++] = zero ? '0' : ' ';
    while (n) {
        if (pos + 1 < cap) buf[pos] = tmp[--n]; else --n;
        ++pos;
    }
    return (int)pos;
}

int kfmt(char *buf, size_t cap, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    size_t pos = 0;
    while (*fmt) {
        if (*fmt != '%') {
            if (pos + 1 < cap) buf[pos] = *fmt;
            ++pos;
            ++fmt;
            continue;
        }
        ++fmt;
        int zero = 0, width = 0, longs = 0;
        if (*fmt == '0') { zero = 1; ++fmt; }
        while (*fmt >= '0' && *fmt <= '9') width = width * 10 + (*fmt++ - '0');
        while (*fmt == 'l') { ++longs; ++fmt; }
        char c = *fmt++;
        if (c == 's') {
            const char *s = va_arg(ap, const char *);
            if (!s) s = "(null)";
            while (*s) {
                if (pos + 1 < cap) buf[pos] = *s;
                ++pos;
                ++s;
            }
        } else if (c == 'c') {
            char ch = (char)va_arg(ap, int);
            if (pos + 1 < cap) buf[pos] = ch;
            ++pos;
        } else if (c == 'd') {
            int64_t v = longs ? va_arg(ap, int64_t) : (int64_t)va_arg(ap, int);
            if (v < 0) {
                if (pos + 1 < cap) buf[pos] = '-';
                ++pos;
                v = -v;
            }
            pos = (size_t)put_num(buf, cap, pos, (uint64_t)v, 10, width, zero);
        } else if (c == 'u' || c == 'x') {
            uint64_t v = longs ? va_arg(ap, uint64_t) : (uint64_t)va_arg(ap, unsigned);
            pos = (size_t)put_num(buf, cap, pos, v, c == 'x' ? 16 : 10, width, zero);
        } else if (c == '%') {
            if (pos + 1 < cap) buf[pos] = '%';
            ++pos;
        } else if (!c) {
            break;
        }
    }
    va_end(ap);
    if (cap) buf[pos < cap ? pos : cap - 1] = 0;
    return (int)pos;
}

#ifndef FOS_FABRIC_RUNTIME
void fmt_kib(char *buf, size_t cap, uint64_t kib) {
    if (kib >= 1024ull * 1024ull) {
        uint64_t tenths = kib * 10ull / (1024ull * 1024ull);
        kfmt(buf, cap, "%lu.%lu GiB", tenths / 10, tenths % 10);
    } else if (kib >= 1024) {
        uint64_t tenths = kib * 10ull / 1024ull;
        kfmt(buf, cap, "%lu.%lu MiB", tenths / 10, tenths % 10);
    } else {
        kfmt(buf, cap, "%lu KiB", kib);
    }
}

void fmt_size(char *buf, size_t cap, uint64_t bytes) {
    if (bytes >= 1024 * 1024) fmt_kib(buf, cap, bytes / 1024);
    else if (bytes >= 1024) kfmt(buf, cap, "%lu KiB", (bytes + 512) / 1024);
    else kfmt(buf, cap, "%lu B", bytes);
}

#endif
