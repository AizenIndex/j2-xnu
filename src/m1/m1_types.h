#ifndef M1_TYPES_H
#define M1_TYPES_H

#include <stdint.h>

typedef struct {
    uint32_t load_base;   /* +0x00 */
    uint32_t sp;          /* +0x04 */
    uint32_t r0;          /* +0x08 */
    uint32_t r1;          /* +0x0C */
    uint32_t r2;          /* +0x10 */
    uint32_t orig_cpsr;   /* +0x14 */
    uint32_t orig_sctlr;  /* +0x18 */
    uint32_t now_sctlr;   /* +0x1C */
    uint32_t orig_vbar;   /* +0x20 */
    uint32_t now_vbar;    /* +0x24 */
    uint32_t stack_top;   /* +0x28 */
    uint32_t panic_top;   /* +0x2C */
    uint32_t got0;        /* +0x30 */
    uint32_t img_size;    /* +0x34 */
} m1_boot_info_t;

typedef struct {
    uint32_t exc_type;    /* +0x00 */
    uint32_t r[13];       /* +0x04..+0x34 */
    uint32_t lr;          /* +0x38 */
    uint32_t spsr;        /* +0x3C */
    uint32_t dfsr;        /* +0x40 */
    uint32_t dfar;        /* +0x44 */
    uint32_t ifsr;        /* +0x48 */
    uint32_t ifar;        /* +0x4C */
    uint32_t sctlr;       /* +0x50 */
    uint32_t sp_exc;      /* +0x54 */
} m1_panic_frame_t;

static inline int m1_got_entry_valid(uint32_t got0, uint32_t load_base, uint32_t img_size)
{
    if (img_size == 0u || load_base > (0xFFFFFFFFu - img_size)) return 0;
    return (got0 >= load_base) && (got0 < load_base + img_size);
}

#endif /* M1_TYPES_H */
