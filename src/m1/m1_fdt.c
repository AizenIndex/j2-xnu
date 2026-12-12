#include "m1_fdt.h"
#include "m1_fmt.h"

#define FDT_MAGIC        0xD00DFEEDu
#define FDT_BEGIN_NODE   1u
#define FDT_END_NODE     2u
#define FDT_PROP         3u
#define FDT_NOP          4u
#define FDT_END          9u
#define FDT_MAX_DEPTH    16u
#define FDT_MAX_SIZE     (4u * 1024u * 1024u)

static uint32_t be32(const uint8_t *p)
{
    return ((uint32_t)p[0] << 24) |
           ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8) |
           (uint32_t)p[3];
}

static int path_is(const char *s, const char *lit)
{
    return m1_strcmp(s, lit) == 0;
}

static int starts_with(const char *s, const char *prefix)
{
    size_t n = m1_strlen(prefix);
    return m1_strncmp(s, prefix, n) == 0;
}

static int has_substr(const char *hay, const char *needle)
{
    size_t nl = m1_strlen(needle);
    size_t hl = m1_strlen(hay);
    if (nl == 0 || hl < nl) return 0;
    for (size_t i = 0; i <= hl - nl; i++) {
        if (m1_strncmp(hay + i, needle, nl) == 0) return 1;
    }
    return 0;
}

static uint32_t read_cells(const uint8_t *p, uint32_t cells, uint64_t *out)
{
    if (cells == 1u) {
        *out = (uint64_t)be32(p);
        return 4u;
    }
    if (cells == 2u) {
        *out = (((uint64_t)be32(p)) << 32) | (uint64_t)be32(p + 4);
        return 8u;
    }
    *out = 0;
    return 0;
}

static void print_reg_list(m1_console_t *con,
                           const char *prefix,
                           const uint8_t *val,
                           uint32_t len,
                           uint32_t ac,
                           uint32_t sc)
{
    uint32_t entry_bytes = (ac + sc) * 4u;
    if (ac == 0 || ac > 2u || sc == 0 || sc > 2u || entry_bytes == 0) {
        m1_console_printf(con, "%s len=%u (ac=%u sc=%u)\n", prefix, len, ac, sc);
        return;
    }
    uint32_t count = len / entry_bytes;
    uint32_t shown = count > 6u ? 6u : count;
    for (uint32_t i = 0; i < shown; i++) {
        const uint8_t *e = val + i * entry_bytes;
        uint64_t addr = 0, sz = 0;
        read_cells(e, ac, &addr);
        read_cells(e + ac * 4u, sc, &sz);
        if ((addr >> 32) != 0 || (sz >> 32) != 0) {
            m1_console_printf(con, "%s[%u]=%08X%08X+%X%08X\n",
                              prefix, i,
                              (uint32_t)(addr >> 32), (uint32_t)addr,
                              (uint32_t)(sz >> 32), (uint32_t)sz);
        } else {
            m1_console_printf(con, "%s[%u]=%08X+%08X\n",
                              prefix, i, (uint32_t)addr, (uint32_t)sz);
        }
    }
    if (count > shown) {
        m1_console_printf(con, "%s (+%u more)\n", prefix, count - shown);
    }
}

int m1_fdt_dump(m1_console_t *con,
                const uint8_t *fdt_ptr,
                uint32_t phys_addr,
                uint32_t ram_base,
                uint32_t ram_end,
                uint32_t max_bytes,
                m1_fdt_summary_t *out_summary)
{
    m1_fdt_summary_t local;
    m1_memset(&local, 0, sizeof(local));

    if ((phys_addr & 3u) != 0u || !fdt_ptr || phys_addr < ram_base || phys_addr + 40u > ram_end || max_bytes < 40u) {
        m1_console_printf(con, "DTB :BAD ptr=%08X\n", phys_addr);
        if (out_summary) *out_summary = local;
        return -1;
    }

    uint32_t magic = be32(fdt_ptr + 0u);
    uint32_t totalsize = be32(fdt_ptr + 4u);
    uint32_t off_struct = be32(fdt_ptr + 8u);
    uint32_t off_strings = be32(fdt_ptr + 12u);
    uint32_t off_rsvmap = be32(fdt_ptr + 16u);
    uint32_t version = be32(fdt_ptr + 20u);
    uint32_t size_struct = be32(fdt_ptr + 36u);
    uint32_t size_strings = be32(fdt_ptr + 32u);

    local.magic = magic;
    local.totalsize = totalsize;

    if (magic != FDT_MAGIC || totalsize < 40u || totalsize > FDT_MAX_SIZE ||
        totalsize > max_bytes || phys_addr + totalsize > ram_end ||
        off_struct < 40u || off_struct >= totalsize || (off_struct & 3u) != 0u ||
        off_strings < 40u || off_strings >= totalsize ||
        off_rsvmap > totalsize) {
        m1_console_printf(con, "DTB :BAD mag=%08X sz=%08X\n", magic, totalsize);
        if (out_summary) *out_summary = local;
        return -1;
    }

    if (size_struct == 0 || off_struct + size_struct > totalsize) {
        size_struct = totalsize - off_struct;
    }
    if (size_strings == 0 || off_strings + size_strings > totalsize) {
        size_strings = totalsize - off_strings;
    }

    local.valid = 1;
    m1_console_printf(con, "DTB :OK v=%u sz=%u (0x%X)\n", version, totalsize, totalsize);

    /* Walk FDT /memreserve/ header table */
    uint32_t rpos = off_rsvmap;
    for (uint32_t ri = 0; ri < 8u && rpos + 16u <= off_struct && rpos + 16u <= totalsize; ri++, rpos += 16u) {
        uint64_t raddr = (((uint64_t)be32(fdt_ptr + rpos)) << 32) | be32(fdt_ptr + rpos + 4u);
        uint64_t rsz   = (((uint64_t)be32(fdt_ptr + rpos + 8u)) << 32) | be32(fdt_ptr + rpos + 12u);
        if (raddr == 0 && rsz == 0) break;
        m1_console_printf(con, "RSVMEM[%u]=%08X+%08X\n", ri, (uint32_t)raddr, (uint32_t)rsz);
    }

    uint32_t root_ac = 2u, root_sc = 1u;
    uint32_t node_ac[FDT_MAX_DEPTH];
    uint32_t node_sc[FDT_MAX_DEPTH];
    char node_names[FDT_MAX_DEPTH][40];
    for (uint32_t d = 0; d < FDT_MAX_DEPTH; d++) {
        node_ac[d] = 2u;
        node_sc[d] = 1u;
        node_names[d][0] = '\0';
    }

    int depth = -1;
    uint32_t pos = off_struct;
    uint32_t struct_end = off_struct + size_struct;
    uint32_t tokens = 0;

    while (pos + 4u <= struct_end && tokens++ < 200000u) {
        uint32_t tok = be32(fdt_ptr + pos);
        pos += 4u;

        if (tok == FDT_NOP) {
            continue;
        } else if (tok == FDT_END) {
            break;
        } else if (tok == FDT_BEGIN_NODE) {
            uint32_t nlen = 0;
            while (pos + nlen < struct_end && fdt_ptr[pos + nlen] != 0u && nlen < 256u) {
                nlen++;
            }
            if (pos + nlen >= struct_end) {
                m1_console_printf(con, "FDT: truncated node name\n");
                break;
            }
            depth++;
            if (depth < (int)FDT_MAX_DEPTH) {
                size_t copy = nlen < 39u ? nlen : 39u;
                for (size_t i = 0; i < copy; i++) {
                    node_names[depth][i] = (char)fdt_ptr[pos + i];
                }
                node_names[depth][copy] = '\0';
                node_ac[depth] = (depth == 0) ? root_ac : node_ac[depth - 1];
                node_sc[depth] = (depth == 0) ? root_sc : node_sc[depth - 1];
                if (depth == 1 && path_is(node_names[1], "chosen")) local.has_chosen = 1;
            }
            uint32_t adv = (nlen + 1u + 3u) & ~3u;
            if (pos + adv > struct_end) break;
            pos += adv;
        } else if (tok == FDT_END_NODE) {
            if (depth >= 0) depth--;
        } else if (tok == FDT_PROP) {
            if (pos + 8u > struct_end) break;
            uint32_t plen = be32(fdt_ptr + pos);
            uint32_t nameoff = be32(fdt_ptr + pos + 4u);
            pos += 8u;
            uint32_t adv = (plen + 3u) & ~3u;
            if (plen > FDT_MAX_SIZE || pos + adv > struct_end) {
                m1_console_printf(con, "FDT: truncated prop\n");
                break;
            }
            if (nameoff >= size_strings) {
                pos += adv;
                continue;
            }
            const char *pname = (const char *)(fdt_ptr + off_strings + nameoff);
            uint32_t max_pname = size_strings - nameoff;
            int nul_ok = 0;
            for (uint32_t i = 0; i < max_pname && i < 64u; i++) {
                if (pname[i] == '\0') { nul_ok = 1; break; }
            }
            if (!nul_ok) {
                pos += adv;
                continue;
            }

            const uint8_t *pval = fdt_ptr + pos;
            if (depth >= 0 && depth < (int)FDT_MAX_DEPTH) {
                if (path_is(pname, "#address-cells") && plen == 4u) {
                    uint32_t v = be32(pval);
                    node_ac[depth] = v;
                    if (depth == 0) root_ac = v;
                } else if (path_is(pname, "#size-cells") && plen == 4u) {
                    uint32_t v = be32(pval);
                    node_sc[depth] = v;
                    if (depth == 0) root_sc = v;
                } else if (depth == 1 && starts_with(node_names[1], "memory") && path_is(pname, "reg")) {
                    uint32_t entry_b = (root_ac + root_sc) * 4u;
                    if (entry_b > 0) local.memory_banks += plen / entry_b;
                    print_reg_list(con, "MEM ", pval, plen, root_ac, root_sc);
                } else if (depth == 2 && path_is(node_names[1], "reserved-memory") && path_is(pname, "reg")) {
                    local.reserved_nodes++;
                    m1_console_printf(con, "RESV %s\n", node_names[2]);
                    print_reg_list(con, " R  ", pval, plen, node_ac[1], node_sc[1]);
                } else if (depth == 1 && path_is(node_names[1], "chosen") && path_is(pname, "bootargs") && plen > 0u) {
                    local.has_bootargs = 1;
                    size_t cpy = plen < sizeof(local.bootargs) - 1u ? plen : sizeof(local.bootargs) - 1u;
                    for (size_t i = 0; i < cpy; i++) {
                        char ch = (char)pval[i];
                        local.bootargs[i] = ch ? ch : ' ';
                    }
                    local.bootargs[cpy] = '\0';
                    /* Trim trailing space/nul */
                    while (cpy > 0 && local.bootargs[cpy - 1] == ' ') local.bootargs[--cpy] = '\0';
                    m1_console_printf(con, "ARGS: %s\n", local.bootargs);
                } else if (depth == 1 &&
                           (has_substr(node_names[1], "decon") || has_substr(node_names[1], "fb") || path_is(pname, "bootloader_fb"))) {
                    if (path_is(pname, "reg") || path_is(pname, "bootloader_fb")) {
                        local.has_fb_node = 1;
                        m1_console_printf(con, "FB %s.%s len=%u\n", node_names[1], pname, plen);
                        if (path_is(pname, "bootloader_fb") && plen >= 20u) {
                            m1_console_printf(con, " BFB=%08X %ux%u\n",
                                              be32(pval), be32(pval + 12u), be32(pval + 16u));
                        } else if (path_is(pname, "reg")) {
                            print_reg_list(con, " FB ", pval, plen, root_ac, root_sc);
                        }
                    }
                }
            }
            pos += adv;
        } else {
            m1_console_printf(con, "FDT: bad tok %08X\n", tok);
            break;
        }
    }

    if (out_summary) *out_summary = local;
    return 0;
}

int m1_fdt_dump_m1b(m1_console_t *con,
                    const uint8_t *fdt_ptr,
                    uint32_t phys_addr,
                    uint32_t ram_base,
                    uint32_t ram_end,
                    uint32_t max_bytes)
{
    if ((phys_addr & 3u) != 0u || !fdt_ptr || phys_addr < ram_base || phys_addr + 40u > ram_end || max_bytes < 40u) {
        m1_console_printf(con, "DT1 :BAD ptr=%08X\n", phys_addr);
        return -1;
    }

    uint32_t magic = be32(fdt_ptr + 0u);
    uint32_t totalsize = be32(fdt_ptr + 4u);
    uint32_t off_struct = be32(fdt_ptr + 8u);
    uint32_t off_strings = be32(fdt_ptr + 12u);
    uint32_t size_struct = be32(fdt_ptr + 36u);
    uint32_t size_strings = be32(fdt_ptr + 32u);

    if (magic != FDT_MAGIC || totalsize < 40u || totalsize > FDT_MAX_SIZE ||
        totalsize > max_bytes || phys_addr + totalsize > ram_end ||
        off_struct < 40u || off_struct >= totalsize || (off_struct & 3u) != 0u ||
        off_strings < 40u || off_strings >= totalsize) {
        m1_console_printf(con, "DT1 :BAD hdr\n");
        return -1;
    }

    if (size_struct == 0u || off_struct + size_struct > totalsize) {
        size_struct = totalsize - off_struct;
    }
    if (size_strings == 0u || off_strings + size_strings > totalsize) {
        size_strings = totalsize - off_strings;
    }

    uint32_t root_ac = 2u, root_sc = 1u;
    uint32_t node_ac[FDT_MAX_DEPTH];
    uint32_t node_sc[FDT_MAX_DEPTH];
    char node_names[FDT_MAX_DEPTH][48];
    for (uint32_t d = 0; d < FDT_MAX_DEPTH; d++) {
        node_ac[d] = 2u;
        node_sc[d] = 1u;
        node_names[d][0] = '\0';
    }

    /* Pass 1: all reserved-memory child nodes (both reg and dynamic size/alignment) */
    uint32_t resv_cnt = 0u;
    uint32_t d1_cnt = 0u;
    int rm_active = 0;
    int rm_has_reg = 0, rm_has_sz = 0, rm_has_al = 0, rm_has_id = 0;
    uint64_t rm_sz = 0, rm_al = 0;
    uint32_t rm_id = 0;

    int depth = -1;
    uint32_t pos = off_struct;
    uint32_t struct_end = off_struct + size_struct;
    uint32_t tokens = 0;

    while (pos + 4u <= struct_end && tokens++ < 200000u) {
        uint32_t tok = be32(fdt_ptr + pos);
        pos += 4u;
        if (tok == FDT_NOP) continue;
        if (tok == FDT_END) break;
        if (tok == FDT_BEGIN_NODE) {
            uint32_t nlen = 0;
            while (pos + nlen < struct_end && fdt_ptr[pos + nlen] != 0u && nlen < 256u) nlen++;
            if (pos + nlen >= struct_end) break;
            depth++;
            if (depth < (int)FDT_MAX_DEPTH) {
                size_t copy = nlen < 47u ? nlen : 47u;
                for (size_t i = 0; i < copy; i++) node_names[depth][i] = (char)fdt_ptr[pos + i];
                node_names[depth][copy] = '\0';
                node_ac[depth] = (depth == 0) ? root_ac : node_ac[depth - 1];
                node_sc[depth] = (depth == 0) ? root_sc : node_sc[depth - 1];
                if (depth == 1) d1_cnt++;
                if (depth == 2 && path_is(node_names[1], "reserved-memory")) {
                    resv_cnt++;
                    rm_active = 1;
                    rm_has_reg = 0; rm_has_sz = 0; rm_has_al = 0; rm_has_id = 0;
                    rm_sz = 0; rm_al = 0; rm_id = 0;
                    m1_console_printf(con, "RESV[%u] %s\n", resv_cnt - 1u, node_names[2]);
                }
            }
            uint32_t adv = (nlen + 1u + 3u) & ~3u;
            if (pos + adv > struct_end) break;
            pos += adv;
        } else if (tok == FDT_END_NODE) {
            if (depth == 2 && rm_active) {
                if (!rm_has_reg) {
                    m1_console_printf(con, " R dyn sz=%X al=%X id=%u\n",
                                      (uint32_t)rm_sz, (uint32_t)rm_al, rm_id);
                }
                rm_active = 0;
            }
            if (depth >= 0) depth--;
        } else if (tok == FDT_PROP) {
            if (pos + 8u > struct_end) break;
            uint32_t plen = be32(fdt_ptr + pos);
            uint32_t nameoff = be32(fdt_ptr + pos + 4u);
            pos += 8u;
            uint32_t adv = (plen + 3u) & ~3u;
            if (plen > FDT_MAX_SIZE || pos + adv > struct_end) break;
            if (nameoff < size_strings && depth >= 0 && depth < (int)FDT_MAX_DEPTH) {
                const char *pname = (const char *)(fdt_ptr + off_strings + nameoff);
                uint32_t max_pname = size_strings - nameoff;
                int nul_ok = 0;
                for (uint32_t i = 0; i < max_pname && i < 64u; i++) {
                    if (pname[i] == '\0') { nul_ok = 1; break; }
                }
                if (nul_ok) {
                    const uint8_t *pval = fdt_ptr + pos;
                    if (path_is(pname, "#address-cells") && plen == 4u) {
                        uint32_t v = be32(pval);
                        node_ac[depth] = v;
                        if (depth == 0) root_ac = v;
                    } else if (path_is(pname, "#size-cells") && plen == 4u) {
                        uint32_t v = be32(pval);
                        node_sc[depth] = v;
                        if (depth == 0) root_sc = v;
                    } else if (depth == 2 && rm_active) {
                        if (path_is(pname, "reg")) {
                            rm_has_reg = 1;
                            print_reg_list(con, " R ", pval, plen, node_ac[1], node_sc[1]);
                        } else if (path_is(pname, "size") && (plen == 4u || plen == 8u)) {
                            read_cells(pval, plen / 4u, &rm_sz);
                            rm_has_sz = 1;
                        } else if (path_is(pname, "alignment") && (plen == 4u || plen == 8u)) {
                            read_cells(pval, plen / 4u, &rm_al);
                            rm_has_al = 1;
                        } else if (path_is(pname, "id") && plen == 4u) {
                            rm_id = be32(pval);
                            rm_has_id = 1;
                        }
                        (void)rm_has_sz; (void)rm_has_al; (void)rm_has_id;
                    }
                }
            }
            pos += adv;
        } else {
            break;
        }
    }
    if (resv_cnt == 0u) {
        m1_console_printf(con, "RESV: NONE\n");
    }

    /* Pass 2: compact list of every depth-1 DT node name (scale=1 if FB active so all 109 fit cleanly) */
    uint32_t prev_scale = con->scale;
    uint32_t prev_lh = con->line_h;
    m1_console_printf(con, "DT1(%u):\n", d1_cnt);
    if (con->fb_addr != 0u) {
        m1_console_set_scale(con, 1u, 10u);
    }

    depth = -1;
    pos = off_struct;
    tokens = 0u;
    int first = 1;
    while (pos + 4u <= struct_end && tokens++ < 200000u) {
        uint32_t tok = be32(fdt_ptr + pos);
        pos += 4u;
        if (tok == FDT_NOP) continue;
        if (tok == FDT_END) break;
        if (tok == FDT_BEGIN_NODE) {
            uint32_t nlen = 0;
            while (pos + nlen < struct_end && fdt_ptr[pos + nlen] != 0u && nlen < 256u) nlen++;
            if (pos + nlen >= struct_end) break;
            depth++;
            if (depth == 1) {
                char nbuf[48];
                size_t copy = nlen < 47u ? nlen : 47u;
                for (size_t i = 0; i < copy; i++) nbuf[i] = (char)fdt_ptr[pos + i];
                nbuf[copy] = '\0';
                m1_console_printf(con, "%s%s", first ? "" : ",", nbuf);
                first = 0;
            }
            uint32_t adv = (nlen + 1u + 3u) & ~3u;
            if (pos + adv > struct_end) break;
            pos += adv;
        } else if (tok == FDT_END_NODE) {
            if (depth >= 0) depth--;
        } else if (tok == FDT_PROP) {
            if (pos + 8u > struct_end) break;
            uint32_t plen = be32(fdt_ptr + pos);
            pos += 8u;
            uint32_t adv = (plen + 3u) & ~3u;
            if (plen > FDT_MAX_SIZE || pos + adv > struct_end) break;
            pos += adv;
        } else {
            break;
        }
    }
    m1_console_putc(con, '\n');
    if (con->fb_addr != 0u) {
        m1_console_set_scale(con, prev_scale, prev_lh);
    }
    return 0;
}
