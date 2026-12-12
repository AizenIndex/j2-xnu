#ifndef M2_MACHO_H
#define M2_MACHO_H

#include <stddef.h>
#include <stdint.h>

#define M2_MAX_SEGS 16u

typedef struct {
    char     name[17];
    uint32_t vmaddr;
    uint32_t pa;
    uint32_t vmsize;
    uint32_t filesize;
    uint32_t crc32;     /* IEEE 802.3 CRC32 over filesize bytes in destination RAM */
} m2_seg_info_t;

typedef struct {
    uint32_t virt_base;
    uint32_t phys_base;
    uint32_t min_va;
    uint32_t max_va;
    uint32_t entry_va;
    uint32_t entry_pa;
    uint32_t end_kern_pa;   /* 4 KiB aligned end of loaded segments in physical RAM */
    uint32_t seg_count;
    m2_seg_info_t segs[M2_MAX_SEGS];
} m2_macho_info_t;

/* IEEE 802.3 CRC32 (poly 0xEDB88320). */
uint32_t m2_crc32(const uint8_t *buf, uint32_t len);

/*
 * Scan a 32-bit ARM Mach-O header and LC_SEGMENTs at `blob` (bounded by `max_bytes`)
 * and return total payload size = max(28 + sizeofcmds, max(fileoff + filesize)).
 * Returns 0 on validation failure.
 */
uint32_t m2_macho_scan_size(const uint8_t *blob, uint32_t max_bytes);

typedef void (*m2_progress_fn)(uint32_t seg_idx, const char *seg_name, const char *phase, void *ctx);

/*
 * Parse and unpack a 32-bit ARM Mach-O executable from `blob[0..blob_size)`.
 * If `dst_ram != NULL`, copies segments into `dst_ram` at offset `(PA - phys_base)`
 * where `PA = VA - virt_base + phys_base` and zeroes BSS tails cleanly.
 * If `dst_ram == NULL` (phone identity map), writes directly to physical addresses.
 * Returns 0 on success, negative error code on validation failure.
 */
int m2_macho_load(const uint8_t *blob,
                  uint32_t blob_size,
                  uint32_t virt_base,
                  uint32_t phys_base,
                  uint32_t phys_limit,
                  uint8_t *dst_ram,
                  m2_macho_info_t *out);

int m2_macho_load_cb(const uint8_t *blob,
                     uint32_t blob_size,
                     uint32_t virt_base,
                     uint32_t phys_base,
                     uint32_t phys_limit,
                     uint8_t *dst_ram,
                     m2_macho_info_t *out,
                     m2_progress_fn cb,
                     void *cb_ctx);

#endif /* M2_MACHO_H */
