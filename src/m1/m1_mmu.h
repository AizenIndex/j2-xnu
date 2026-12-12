#ifndef M1_MMU_H
#define M1_MMU_H

#include "m1_console.h"
#include <stdint.h>

typedef int (*m1_phys_read32_fn)(uint32_t phys_addr, uint32_t *out_val, void *ctx);

typedef struct {
    uint32_t va;
    uint32_t l1_desc;
    uint32_t pa_base;
    int valid;
    int is_lpae;
    int is_section;
    int is_table;
    int is_identity;
    int cacheable;
    int bufferable;
    int tex;
    int xn;
} m1_mmu_probe_t;

int m1_mmu_probe_va(uint32_t va,
                    uint32_t ttbr0,
                    uint32_t ttbr1,
                    uint32_t ttbcr,
                    m1_phys_read32_fn reader,
                    void *ctx,
                    m1_mmu_probe_t *out);

void m1_mmu_dump_regions(m1_console_t *con,
                         uint32_t sctlr,
                         uint32_t ttbr0,
                         uint32_t ttbr1,
                         uint32_t ttbcr,
                         m1_phys_read32_fn reader,
                         void *ctx);

void m1_mmu_dump_full_map(m1_console_t *con,
                          uint32_t ttbr0,
                          uint32_t ttbcr,
                          m1_phys_read32_fn reader,
                          void *ctx);

#endif /* M1_MMU_H */
