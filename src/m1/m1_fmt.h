#ifndef M1_FMT_H
#define M1_FMT_H

#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>

size_t m1_strlen(const char *s);
int m1_strcmp(const char *a, const char *b);
int m1_strncmp(const char *a, const char *b, size_t n);
void m1_memset(void *dst, uint8_t val, size_t n);

int m1_vsnprintf(char *buf, size_t cap, const char *fmt, va_list ap);
int m1_snprintf(char *buf, size_t cap, const char *fmt, ...);

#endif /* M1_FMT_H */
