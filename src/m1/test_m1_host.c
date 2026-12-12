#include "m1_config.h"
#include "m1_console.h"
#include "m1_fdt.h"
#include "m1_fmt.h"
#include "m1_mmu.h"
#include "m1_types.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

static char serial_log[4096];
static size_t serial_pos = 0;

static void test_putc(char c)
{
    if (serial_pos + 1 < sizeof(serial_log)) {
        serial_log[serial_pos++] = c;
        serial_log[serial_pos] = '\0';
    }
}

/* Build a minimal synthetic big-endian FDT for unit testing */
typedef struct {
    uint8_t buf[2048];
    uint32_t s_off;
    uint32_t str_off;
    uint8_t strtab[512];
} fdt_builder_t;

static void put_be32(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)(v >> 24);
    p[1] = (uint8_t)(v >> 16);
    p[2] = (uint8_t)(v >> 8);
    p[3] = (uint8_t)v;
}

static uint32_t add_str(fdt_builder_t *b, const char *s)
{
    uint32_t off = b->str_off;
    size_t n = strlen(s) + 1;
    memcpy(b->strtab + off, s, n);
    b->str_off += (uint32_t)n;
    return off;
}

static void emit_u32(fdt_builder_t *b, uint32_t v)
{
    put_be32(b->buf + b->s_off, v);
    b->s_off += 4;
}

static void emit_begin_node(fdt_builder_t *b, const char *name)
{
    emit_u32(b, 1u);
    size_t n = strlen(name) + 1;
    memcpy(b->buf + b->s_off, name, n);
    uint32_t adv = (uint32_t)((n + 3u) & ~3u);
    b->s_off += adv;
}

static void emit_prop(fdt_builder_t *b, const char *name, const void *val, uint32_t len)
{
    emit_u32(b, 3u);
    emit_u32(b, len);
    emit_u32(b, add_str(b, name));
    memcpy(b->buf + b->s_off, val, len);
    uint32_t adv = (len + 3u) & ~3u;
    b->s_off += adv;
}

static uint32_t build_sample_fdt(fdt_builder_t *b)
{
    memset(b, 0, sizeof(*b));
    b->s_off = 40 + 16; /* header + empty memreserve */
    emit_begin_node(b, "");
    uint8_t c1[4]; put_be32(c1, 1);
    emit_prop(b, "#address-cells", c1, 4);
    emit_prop(b, "#size-cells", c1, 4);

    emit_begin_node(b, "memory");
    uint8_t mem[8]; put_be32(mem, 0x20000000u); put_be32(mem + 4, 0x3F500000u);
    emit_prop(b, "reg", mem, 8);
    emit_u32(b, 2u); /* END_NODE */

    emit_begin_node(b, "reserved-memory");
    emit_prop(b, "#address-cells", c1, 4);
    emit_prop(b, "#size-cells", c1, 4);
    emit_begin_node(b, "decon_fb@57e05000");
    uint8_t rfb[8]; put_be32(rfb, 0x57e05000u); put_be32(rfb + 4, 0x001FC000u);
    emit_prop(b, "reg", rfb, 8);
    emit_u32(b, 2u);
    emit_begin_node(b, "mfc_nfw");
    emit_prop(b, "compatible", "exynos5433-ion,mfc_nfw", 23u);
    uint8_t sz1m[4]; put_be32(sz1m, 0x00100000u);
    emit_prop(b, "size", sz1m, 4);
    emit_prop(b, "alignment", sz1m, 4);
    uint8_t id12[4]; put_be32(id12, 12u);
    emit_prop(b, "id", id12, 4);
    emit_u32(b, 2u);
    emit_u32(b, 2u);

    emit_begin_node(b, "chosen");
    const char *args = "console=ttySAC2 s3cfb.bootloaderfb=0x57e05000";
    emit_prop(b, "bootargs", args, (uint32_t)strlen(args) + 1);
    emit_u32(b, 2u);

    emit_u32(b, 2u); /* root end */
    emit_u32(b, 9u); /* FDT_END */

    uint32_t off_strings = b->s_off;
    memcpy(b->buf + off_strings, b->strtab, b->str_off);
    uint32_t totalsize = off_strings + b->str_off;

    put_be32(b->buf + 0, 0xD00DFEEDu);
    put_be32(b->buf + 4, totalsize);
    put_be32(b->buf + 8, 56u);
    put_be32(b->buf + 12, off_strings);
    put_be32(b->buf + 16, 40u);
    put_be32(b->buf + 20, 17u);
    put_be32(b->buf + 24, 16u);
    put_be32(b->buf + 28, 0u);
    put_be32(b->buf + 32, b->str_off);
    put_be32(b->buf + 36, off_strings - 56u);
    return totalsize;
}

typedef struct {
    uint32_t l1[4096];
    uint32_t base_pa;
} synth_pt_t;

static int synth_reader(uint32_t pa, uint32_t *out, void *ctx)
{
    synth_pt_t *pt = (synth_pt_t *)ctx;
    if ((pa & 3u) || pa < pt->base_pa || pa >= pt->base_pa + sizeof(pt->l1)) return -1;
    *out = pt->l1[(pa - pt->base_pa) / 4u];
    return 0;
}

int main(void)
{
    /* 1. Format tests */
    char buf[64];
    m1_snprintf(buf, sizeof(buf), "%08X %d %u %s", 0x20008000u, -42, 2160u, "OK");
    assert(strcmp(buf, "20008000 -42 2160 OK") == 0);
    m1_snprintf(buf, 6, "123456789");
    assert(strcmp(buf, "12345") == 0);

    /* 2. Console headless test (no FB, captures serial) */
    m1_console_t con;
    m1_console_init(&con, 0u, 540u, 960u, 2160u, test_putc, NULL);

    /* 3. Valid + defensive FDT tests */
    static fdt_builder_t fb;
    uint32_t sz = build_sample_fdt(&fb);
    m1_fdt_summary_t sum;
    assert(m1_fdt_dump(&con, fb.buf, 0x21F00000u, 0x20000000u, 0x5F500000u, sz, &sum) == 0);
    assert(sum.valid == 1);
    assert(sum.memory_banks == 1);
    assert(sum.reserved_nodes == 1);
    assert(sum.has_chosen == 1 && sum.has_bootargs == 1);
    assert(strstr(sum.bootargs, "bootloaderfb=0x57e05000") != NULL);

    /* Unaligned & out-of-range & corrupt FDT must safely return -1 without crash */
    assert(m1_fdt_dump(&con, fb.buf, 0x21F00001u, 0x20000000u, 0x5F500000u, sz, &sum) == -1);
    assert(m1_fdt_dump(&con, fb.buf, 0x10000000u, 0x20000000u, 0x5F500000u, sz, &sum) == -1);

    /* M1b FDT dump: both reg and dynamic (mfc_nfw) children + depth-1 node names */
    serial_pos = 0;
    assert(m1_fdt_dump_m1b(&con, fb.buf, 0x21F00000u, 0x20000000u, 0x5F500000u, sz) == 0);
    assert(strstr(serial_log, "RESV[0] decon_fb@57e05000") != NULL);
    assert(strstr(serial_log, "RESV[1] mfc_nfw") != NULL);
    assert(strstr(serial_log, "R dyn sz=100000 al=100000 id=12") != NULL);
    assert(strstr(serial_log, "DT1(3):") != NULL);
    assert(strstr(serial_log, "memory,reserved-memory,chosen") != NULL);

    fb.buf[0] = 0x00;
    assert(m1_fdt_dump(&con, fb.buf, 0x21F00000u, 0x20000000u, 0x5F500000u, sz, &sum) == -1);

    /* 4. MMU L1 decoder tests */
    static synth_pt_t pt;
    memset(&pt, 0, sizeof(pt));
    pt.base_pa = 0x21000000u;
    pt.l1[0x200] = 0x20000000u | (1u << 12) | (1u << 3) | (1u << 2) | 2u; /* ID, TEX=1, C=1, B=1 */
    pt.l1[0x57E] = 0x57E00000u | (1u << 3) | 2u;                          /* ID, C=1, B=0 */
    pt.l1[0x138] = 0x13800000u | (1u << 4) | 2u;                          /* ID, C=0, B=0, XN=1 */
    pt.l1[0x10C] = 0x21100400u | 1u;                                      /* L2 table */
    pt.l1[0x100] = 0u;                                                    /* Fault */

    m1_mmu_probe_t mp;
    assert(m1_mmu_probe_va(0x20008000u, pt.base_pa, 0u, 0u, synth_reader, &pt, &mp) == 0);
    assert(mp.is_section && mp.is_identity && mp.cacheable && mp.bufferable && mp.tex == 1);
    assert(m1_mmu_probe_va(0x13820000u, pt.base_pa, 0u, 0u, synth_reader, &pt, &mp) == 0);
    assert(mp.is_section && mp.is_identity && !mp.cacheable && !mp.bufferable && mp.xn);
    assert(m1_mmu_probe_va(0x10C01000u, pt.base_pa, 0u, 0u, synth_reader, &pt, &mp) == 0);
    assert(mp.is_table && mp.pa_base == 0x21100400u);
    assert(m1_mmu_probe_va(0x100B0000u, pt.base_pa, 0u, 0u, synth_reader, &pt, &mp) == 0);
    assert(!mp.is_section && !mp.is_table);

    serial_pos = 0;
    m1_mmu_dump_regions(&con, 0x00C5187Fu, pt.base_pa, 0u, 0u, synth_reader, &pt);
    assert(strstr(serial_log, "20008000: ID->200 T1C1B1X0") != NULL);
    assert(strstr(serial_log, "10C01000: TBL 21100400") != NULL);
    assert(strstr(serial_log, "100B0000: FLT") != NULL);

    /* M1b full TTBR0 run-length map test */
    pt.l1[0x201] = 0x20100000u | (1u << 12) | (1u << 3) | (1u << 2) | 2u; /* contiguous ID with 0x200 */
    pt.l1[0x202] = 0x20200000u | (1u << 12) | (1u << 3) | (1u << 2) | 2u;
    pt.l1[0x300] = 0x40000000u | (3u << 10) | 2u; /* non-identity MP>400 */
    pt.l1[0x301] = 0x40100000u | (3u << 10) | 2u;
    serial_pos = 0;
    m1_mmu_dump_full_map(&con, pt.base_pa, 0u, synth_reader, &pt);
    assert(strstr(serial_log, "200-202 ID T1C1B1X0") != NULL);
    assert(strstr(serial_log, "300-301 MP>400 T0C0B0X0") != NULL);
    assert(strstr(serial_log, "57E-57E ID T0C1B0X0") != NULL);
    assert(strstr(serial_log, "FFF FLT") != NULL);

    /* 5. GOT self-check helper tests */
    assert(m1_got_entry_valid(0x20008280u, 0x20008000u, 0x9000u) == 1);
    assert(m1_got_entry_valid(0x20008000u, 0x20008000u, 0x9000u) == 1);
    assert(m1_got_entry_valid(0x00000280u, 0x20008000u, 0x9000u) == 0);
    assert(m1_got_entry_valid(0x20011000u, 0x20008000u, 0x9000u) == 0);

    printf("ALL M1 HOST UNIT TESTS PASSED\n");
    return 0;
}
