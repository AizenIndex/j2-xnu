#ifndef M1_FDT_H
#define M1_FDT_H

#include "m1_console.h"
#include <stdint.h>

typedef struct {
    int valid;
    uint32_t magic;
    uint32_t totalsize;
    uint32_t memory_banks;
    uint32_t reserved_nodes;
    int has_chosen;
    int has_bootargs;
    int has_fb_node;
    char bootargs[256];
} m1_fdt_summary_t;

int m1_fdt_dump(m1_console_t *con,
                const uint8_t *fdt_ptr,
                uint32_t phys_addr,
                uint32_t ram_base,
                uint32_t ram_end,
                uint32_t max_bytes,
                m1_fdt_summary_t *out_summary);

int m1_fdt_dump_m1b(m1_console_t *con,
                    const uint8_t *fdt_ptr,
                    uint32_t phys_addr,
                    uint32_t ram_base,
                    uint32_t ram_end,
                    uint32_t max_bytes);

#endif /* M1_FDT_H */
