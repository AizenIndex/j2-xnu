#include "m2_macho.h"

#define MH_MAGIC        0xFEEDFACEu
#define CPU_TYPE_ARM    12u
#define MH_EXECUTE      2u
#define LC_SEGMENT      0x1u
#define LC_UNIXTHREAD   0x5u
#define ARM_THREAD_STATE 1u

static uint32_t rd_le32(const uint8_t *p)
{
    return (uint32_t)p[0] |
           ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

static void zero_bytes(uint8_t *dst, uint32_t n)
{
    uint32_t i = 0u;
    if (((uintptr_t)dst & 3u) == 0u) {
        uint32_t *d32 = (uint32_t *)(void *)dst;
        uint32_t words = n >> 2;
        for (uint32_t w = 0u; w < words; w++) {
            d32[w] = 0u;
        }
        i = words << 2;
    }
    for (; i < n; i++) {
        dst[i] = 0u;
    }
}

static void copy_bytes(uint8_t *dst, const uint8_t *src, uint32_t n)
{
    uint32_t i = 0u;
    if ((((uintptr_t)dst | (uintptr_t)src) & 3u) == 0u) {
        uint32_t *d32 = (uint32_t *)(void *)dst;
        const uint32_t *s32 = (const uint32_t *)(const void *)src;
        uint32_t words = n >> 2;
        uint32_t w = 0u;
        for (; w + 8u <= words; w += 8u) {
            uint32_t a0 = s32[w + 0u];
            uint32_t a1 = s32[w + 1u];
            uint32_t a2 = s32[w + 2u];
            uint32_t a3 = s32[w + 3u];
            uint32_t a4 = s32[w + 4u];
            uint32_t a5 = s32[w + 5u];
            uint32_t a6 = s32[w + 6u];
            uint32_t a7 = s32[w + 7u];
            d32[w + 0u] = a0;
            d32[w + 1u] = a1;
            d32[w + 2u] = a2;
            d32[w + 3u] = a3;
            d32[w + 4u] = a4;
            d32[w + 5u] = a5;
            d32[w + 6u] = a6;
            d32[w + 7u] = a7;
        }
        for (; w < words; w++) {
            d32[w] = s32[w];
        }
        i = words << 2;
    }
    for (; i < n; i++) {
        dst[i] = src[i];
    }
}

static int str_eq16(const uint8_t *p, const char *lit)
{
    for (uint32_t i = 0; i < 16u; i++) {
        uint8_t a = p[i];
        uint8_t b = (uint8_t)lit[i];
        if (a != b) return 0;
        if (a == 0u) return 1;
    }
    return 1;
}

static void copy_segname(char dst[17], const uint8_t *src)
{
    uint32_t i = 0;
    for (; i < 16u && src[i] != 0u; i++) {
        dst[i] = (char)src[i];
    }
    dst[i] = '\0';
}

uint32_t m2_crc32(const uint8_t *buf, uint32_t len)
{
    static const uint32_t nib_tab[16] = {
        0x00000000u, 0x1DB71064u, 0x3B6E20C8u, 0x26D930ACu,
        0x76DC4190u, 0x6B6B51F4u, 0x4DB26158u, 0x5005713Cu,
        0xEDB88320u, 0xF00F9344u, 0xD6D6A3E8u, 0xCB61B38Cu,
        0x9B64C2B0u, 0x86D3D2D4u, 0xA00AE278u, 0xBDBDF21Cu
    };
    uint32_t crc = 0xFFFFFFFFu;
    for (uint32_t i = 0; i < len; i++) {
        crc ^= (uint32_t)buf[i];
        crc = (crc >> 4) ^ nib_tab[crc & 0x0Fu];
        crc = (crc >> 4) ^ nib_tab[crc & 0x0Fu];
    }
    return crc ^ 0xFFFFFFFFu;
}

uint32_t m2_macho_scan_size(const uint8_t *blob, uint32_t max_bytes)
{
    if (!blob || max_bytes < 28u) return 0u;
    if (rd_le32(blob + 0u) != MH_MAGIC) return 0u;
    if (rd_le32(blob + 4u) != CPU_TYPE_ARM) return 0u;
    if (rd_le32(blob + 12u) != MH_EXECUTE) return 0u;

    uint32_t ncmds = rd_le32(blob + 16u);
    uint32_t sizeofcmds = rd_le32(blob + 20u);
    if (ncmds > 256u || sizeofcmds > max_bytes - 28u) return 0u;

    uint32_t cmds_end = 28u + sizeofcmds;
    uint32_t max_end = cmds_end;
    uint32_t off = 28u;
    for (uint32_t i = 0; i < ncmds; i++) {
        if (off + 8u > cmds_end) return 0u;
        uint32_t cmd = rd_le32(blob + off);
        uint32_t cmdsize = rd_le32(blob + off + 4u);
        if (cmdsize < 8u || (cmdsize & 3u) != 0u || cmdsize > cmds_end - off) {
            return 0u;
        }
        if (cmd == LC_SEGMENT) {
            if (cmdsize < 56u) return 0u;
            uint32_t fileoff  = rd_le32(blob + off + 32u);
            uint32_t filesize = rd_le32(blob + off + 36u);
            if (filesize != 0u) {
                if (fileoff > max_bytes || filesize > max_bytes - fileoff) {
                    return 0u;
                }
                uint32_t seg_end = fileoff + filesize;
                if (seg_end > max_end) max_end = seg_end;
            }
        }
        off += cmdsize;
    }
    return max_end;
}

int m2_macho_load(const uint8_t *blob,
                  uint32_t blob_size,
                  uint32_t virt_base,
                  uint32_t phys_base,
                  uint32_t phys_limit,
                  uint8_t *dst_ram,
                  m2_macho_info_t *out)
{
    return m2_macho_load_cb(blob, blob_size, virt_base, phys_base, phys_limit, dst_ram, out, (m2_progress_fn)0, (void *)0);
}

int m2_macho_load_cb(const uint8_t *blob,
                     uint32_t blob_size,
                     uint32_t virt_base,
                     uint32_t phys_base,
                     uint32_t phys_limit,
                     uint8_t *dst_ram,
                     m2_macho_info_t *out,
                     m2_progress_fn cb,
                     void *cb_ctx)
{
    if (!blob || blob_size < 28u || phys_limit <= phys_base || !out) {
        return -1;
    }
    if (rd_le32(blob + 0u) != MH_MAGIC) return -2;
    if (rd_le32(blob + 4u) != CPU_TYPE_ARM) return -3;
    if (rd_le32(blob + 12u) != MH_EXECUTE) return -4;

    uint32_t ncmds = rd_le32(blob + 16u);
    uint32_t sizeofcmds = rd_le32(blob + 20u);
    if (ncmds > 256u || sizeofcmds > blob_size - 28u) {
        return -5;
    }

    uint32_t min_va = 0xFFFFFFFFu;
    uint32_t max_va = 0u;
    uint32_t entry_va = 0u;
    int has_entry = 0;
    uint32_t seg_count = 0u;

    /* Pass 1: validate all commands & compute spans */
    uint32_t off = 28u;
    uint32_t cmds_end = 28u + sizeofcmds;
    for (uint32_t i = 0; i < ncmds; i++) {
        if (off + 8u > cmds_end) return -6;
        uint32_t cmd = rd_le32(blob + off);
        uint32_t cmdsize = rd_le32(blob + off + 4u);
        if (cmdsize < 8u || (cmdsize & 3u) != 0u || cmdsize > cmds_end - off) {
            return -7;
        }
        if (cmd == LC_SEGMENT) {
            if (cmdsize < 56u) return -8;
            const uint8_t *segname = blob + off + 8u;
            uint32_t vmaddr   = rd_le32(blob + off + 24u);
            uint32_t vmsize   = rd_le32(blob + off + 28u);
            uint32_t fileoff  = rd_le32(blob + off + 32u);
            uint32_t filesize = rd_le32(blob + off + 36u);

            if (vmsize != 0u && !str_eq16(segname, "__PAGEZERO")) {
                if (vmaddr < virt_base) return -9;
                if (filesize > vmsize) return -10;
                if (fileoff > blob_size || filesize > blob_size - fileoff) return -11;
                if (vmsize > 0xFFFFFFFFu - vmaddr) return -12;

                uint32_t vend = vmaddr + vmsize;
                uint32_t pa_off = vmaddr - virt_base;
                if (pa_off > (phys_limit - phys_base) || vmsize > (phys_limit - phys_base - pa_off)) {
                    return -13;
                }
                if (vmaddr < min_va) min_va = vmaddr;
                if (vend > max_va) max_va = vend;
                seg_count++;
            }
        } else if (cmd == LC_UNIXTHREAD) {
            if (cmdsize < 8u + 17u * 4u) return -14;
            uint32_t flavor = rd_le32(blob + off + 8u);
            uint32_t count  = rd_le32(blob + off + 12u);
            if (flavor == ARM_THREAD_STATE && count >= 17u && cmdsize >= 16u + 17u * 4u) {
                /* arm_thread_state32_t: r0..r12 (0..12), sp (13), lr (14), pc (15), cpsr (16) */
                entry_va = rd_le32(blob + off + 16u + 15u * 4u);
                has_entry = 1;
            }
        }
        off += cmdsize;
    }

    if (seg_count == 0u || !has_entry || entry_va < min_va || entry_va >= max_va) {
        return -15;
    }

    /* Zero low vector reservation page [phys_base .. first segment PA) cleanly */
    uint8_t *ram_base = dst_ram ? dst_ram : (uint8_t *)(uintptr_t)phys_base;
    if (min_va > virt_base) {
        zero_bytes(ram_base, min_va - virt_base);
    }

    /* Pass 2: copy segments, zero BSS, and compute RAM CRC32 */
    uint32_t seg_idx = 0u;
    off = 28u;
    for (uint32_t i = 0; i < ncmds; i++) {
        uint32_t cmd = rd_le32(blob + off);
        uint32_t cmdsize = rd_le32(blob + off + 4u);
        if (cmd == LC_SEGMENT) {
            const uint8_t *segname = blob + off + 8u;
            uint32_t vmaddr   = rd_le32(blob + off + 24u);
            uint32_t vmsize   = rd_le32(blob + off + 28u);
            uint32_t fileoff  = rd_le32(blob + off + 32u);
            uint32_t filesize = rd_le32(blob + off + 36u);

            if (vmsize != 0u && !str_eq16(segname, "__PAGEZERO")) {
                uint8_t *seg_dst = ram_base + (vmaddr - virt_base);
                char sname[17];
                copy_segname(sname, segname);
                if (cb) cb(seg_idx, sname, "COPY", cb_ctx);
                if (filesize != 0u) {
                    copy_bytes(seg_dst, blob + fileoff, filesize);
                }
                if (vmsize > filesize) {
                    zero_bytes(seg_dst + filesize, vmsize - filesize);
                }
                if (cb) cb(seg_idx, sname, "CRC", cb_ctx);
                uint32_t seg_crc = (filesize != 0u) ? m2_crc32(seg_dst, filesize) : 0u;
                if (seg_idx < M2_MAX_SEGS) {
                    m2_seg_info_t *si = &out->segs[seg_idx];
                    copy_segname(si->name, segname);
                    si->vmaddr = vmaddr;
                    si->pa = phys_base + (vmaddr - virt_base);
                    si->vmsize = vmsize;
                    si->filesize = filesize;
                    si->crc32 = seg_crc;
                }
                seg_idx++;
            }
        }
        off += cmdsize;
    }

    uint32_t raw_end_pa = phys_base + (max_va - virt_base);
    out->virt_base = virt_base;
    out->phys_base = phys_base;
    out->min_va = min_va;
    out->max_va = max_va;
    out->entry_va = entry_va;
    out->entry_pa = phys_base + (entry_va - virt_base);
    out->end_kern_pa = (raw_end_pa + 4095u) & ~4095u;
    out->seg_count = seg_count;
    return 0;
}
