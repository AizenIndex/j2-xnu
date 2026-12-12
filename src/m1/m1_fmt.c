#include "m1_fmt.h"

size_t m1_strlen(const char *s)
{
    size_t n = 0;
    if (!s) return 0;
    while (s[n]) n++;
    return n;
}

int m1_strcmp(const char *a, const char *b)
{
    while (*a && *a == *b) {
        a++;
        b++;
    }
    return (unsigned char)*a - (unsigned char)*b;
}

int m1_strncmp(const char *a, const char *b, size_t n)
{
    for (size_t i = 0; i < n; i++) {
        if (a[i] != b[i] || a[i] == '\0') {
            return (unsigned char)a[i] - (unsigned char)b[i];
        }
    }
    return 0;
}

void m1_memset(void *dst, uint8_t val, size_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)dst;
    for (size_t i = 0; i < n; i++) {
        p[i] = val;
    }
}

typedef struct {
    char *buf;
    size_t cap;
    size_t pos;
} fmt_out_t;

static void out_ch(fmt_out_t *o, char c)
{
    if (o->pos + 1 < o->cap) {
        o->buf[o->pos] = c;
    }
    o->pos++;
}

static void out_uint(fmt_out_t *o, uint32_t v, uint32_t base, int width, char pad, int upper, int neg)
{
    char tmp[32];
    int len = 0;
    if (v == 0) {
        tmp[len++] = '0';
    } else {
        while (v > 0) {
            uint32_t d = v % base;
            v /= base;
            if (d < 10u) {
                tmp[len++] = (char)('0' + d);
            } else {
                tmp[len++] = (char)((upper ? 'A' : 'a') + (d - 10u));
            }
        }
    }
    int total = len + (neg ? 1 : 0);
    if (neg && pad == '0') {
        out_ch(o, '-');
    }
    for (int i = total; i < width; i++) {
        out_ch(o, pad);
    }
    if (neg && pad != '0') {
        out_ch(o, '-');
    }
    while (len > 0) {
        out_ch(o, tmp[--len]);
    }
}

int m1_vsnprintf(char *buf, size_t cap, const char *fmt, va_list ap)
{
    fmt_out_t o;
    o.buf = buf;
    o.cap = cap;
    o.pos = 0;

    if (!fmt) {
        if (cap > 0) buf[0] = '\0';
        return 0;
    }

    while (*fmt) {
        if (*fmt != '%') {
            out_ch(&o, *fmt++);
            continue;
        }
        fmt++;
        char pad = ' ';
        if (*fmt == '0') {
            pad = '0';
            fmt++;
        }
        int width = 0;
        while (*fmt >= '0' && *fmt <= '9') {
            width = width * 10 + (*fmt - '0');
            fmt++;
        }
        int is_long = 0;
        if (*fmt == 'l') {
            is_long = 1;
            fmt++;
            if (*fmt == 'l') {
                fmt++;
            }
        }
        (void)is_long;
        char spec = *fmt ? *fmt++ : '\0';
        if (!spec) break;

        if (spec == '%') {
            out_ch(&o, '%');
        } else if (spec == 'c') {
            int c = va_arg(ap, int);
            out_ch(&o, (char)c);
        } else if (spec == 's') {
            const char *s = va_arg(ap, const char *);
            if (!s) s = "(null)";
            size_t slen = m1_strlen(s);
            for (size_t i = slen; (int)i < width; i++) out_ch(&o, ' ');
            while (*s) out_ch(&o, *s++);
        } else if (spec == 'd' || spec == 'i') {
            int32_t sv = va_arg(ap, int32_t);
            int neg = sv < 0;
            uint32_t uv = neg ? (uint32_t)(-(int64_t)sv) : (uint32_t)sv;
            out_uint(&o, uv, 10u, width, pad, 0, neg);
        } else if (spec == 'u') {
            uint32_t uv = va_arg(ap, uint32_t);
            out_uint(&o, uv, 10u, width, pad, 0, 0);
        } else if (spec == 'x' || spec == 'X') {
            uint32_t uv = va_arg(ap, uint32_t);
            out_uint(&o, uv, 16u, width, pad, spec == 'X', 0);
        } else if (spec == 'p') {
            uintptr_t pv = (uintptr_t)va_arg(ap, void *);
            out_ch(&o, '0');
            out_ch(&o, 'x');
            out_uint(&o, (uint32_t)pv, 16u, 8, '0', 1, 0);
        } else {
            out_ch(&o, '%');
            out_ch(&o, spec);
        }
    }

    if (cap > 0) {
        size_t term = (o.pos < cap) ? o.pos : (cap - 1);
        buf[term] = '\0';
    }
    return (int)o.pos;
}

int m1_snprintf(char *buf, size_t cap, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int r = m1_vsnprintf(buf, cap, fmt, ap);
    va_end(ap);
    return r;
}
