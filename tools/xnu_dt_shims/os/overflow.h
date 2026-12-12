#ifndef SHIM_OS_OVERFLOW_H
#define SHIM_OS_OVERFLOW_H
#include <stdint.h>
static inline int os_add3_overflow(uintptr_t a, uint32_t b, size_t c, uintptr_t *out) {
    uintptr_t tmp;
    if (__builtin_add_overflow(a, (uintptr_t)b, &tmp)) return 1;
    if (__builtin_add_overflow(tmp, (uintptr_t)c, out)) return 1;
    return 0;
}
#endif
