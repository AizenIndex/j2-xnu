#include "m1_mmu.h"
#include "m1_config.h"

int m1_mmu_probe_va(uint32_t va,
                    uint32_t ttbr0,
                    uint32_t ttbr1,
                    uint32_t ttbcr,
                    m1_phys_read32_fn reader,
                    void *ctx,
                    m1_mmu_probe_t *out)
{
    m1_mmu_probe_t res = {0};
    res.va = va;

    if (ttbcr & 0x80000000u) {
        res.is_lpae = 1;
        if (out) *out = res;
        return -1;
    }

    uint32_t n = ttbcr & 7u;
    int use_ttbr1 = 0;
    if (n != 0u) {
        uint32_t top = va >> (32u - n);
        if (top != 0u) use_ttbr1 = 1;
    }

    uint32_t ttbr = use_ttbr1 ? ttbr1 : ttbr0;
    uint32_t mask = use_ttbr1 ? 0xFFFFC000u : (~((1u << (14u - n)) - 1u));
    uint32_t l1_base = ttbr & mask;
    uint32_t l1_index = va >> 20;
    uint32_t desc_addr = l1_base + (l1_index * 4u);

    uint32_t desc = 0;
    if (!reader || reader(desc_addr, &desc, ctx) != 0) {
        if (out) *out = res;
        return -2;
    }

    res.valid = 1;
    res.l1_desc = desc;
    uint32_t type = desc & 3u;
    if (type == 2u) {
        res.is_section = 1;
        res.pa_base = desc & 0xFFF00000u;
        res.is_identity = (res.pa_base == (va & 0xFFF00000u));
        res.bufferable = (desc >> 2) & 1u;
        res.cacheable  = (desc >> 3) & 1u;
        res.xn         = (desc >> 4) & 1u;
        res.tex        = (desc >> 12) & 7u;
    } else if (type == 1u) {
        res.is_table = 1;
        res.pa_base = desc & 0xFFFFFC00u;
    }
    if (out) *out = res;
    return 0;
}

void m1_mmu_dump_regions(m1_console_t *con,
                         uint32_t sctlr,
                         uint32_t ttbr0,
                         uint32_t ttbr1,
                         uint32_t ttbcr,
                         m1_phys_read32_fn reader,
                         void *ctx)
{
    static const uint32_t addrs[5] = {
        ADDR_PAYLOAD,
        ADDR_FB,
        ADDR_UART2,
        ADDR_GICD,
        ADDR_MCT
    };

    m1_console_printf(con, "MMU M=%u N=%u T0=%08X\n",
                      sctlr & 1u, ttbcr & 7u, ttbr0 & 0xFFFFC000u);

    for (unsigned i = 0; i < 5u; i++) {
        m1_mmu_probe_t p;
        int rc = m1_mmu_probe_va(addrs[i], ttbr0, ttbr1, ttbcr, reader, ctx, &p);
        if (rc == -1) {
            m1_console_printf(con, " %08X: LPAE\n", addrs[i]);
            continue;
        }
        if (rc == -2 || !p.valid) {
            m1_console_printf(con, " %08X: UNREADABLE\n", addrs[i]);
            continue;
        }
        uint32_t type = p.l1_desc & 3u;
        if (type == 0u) {
            m1_console_printf(con, " %08X: FLT (%08X)\n", addrs[i], p.l1_desc);
        } else if (type == 1u) {
            m1_console_printf(con, " %08X: TBL %08X\n", addrs[i], p.pa_base);
        } else if (type == 2u) {
            m1_console_printf(con, " %08X: %s->%03X T%uC%uB%uX%u\n",
                              addrs[i],
                              p.is_identity ? "ID" : "NE",
                              p.pa_base >> 20,
                              p.tex, p.cacheable, p.bufferable, p.xn);
        } else {
            m1_console_printf(con, " %08X: RESV (%08X)\n", addrs[i], p.l1_desc);
        }
    }
}

typedef struct {
    uint32_t start_idx;
    uint32_t end_idx;
    uint32_t kind;      /* 0=FLT, 1=TBL, 2=SEC, 3=SSEC, 4=RESV, 5=UNREAD */
    uint32_t pa_delta;  /* for kind==2: pa_base - va */
    uint32_t pa_start;  /* first pa_base */
    uint32_t tex;
    uint32_t c;
    uint32_t b;
    uint32_t xn;
    uint32_t s;
    uint32_t ap;
    uint32_t dom;
    int valid;
} l1_run_t;

static l1_run_t decode_l1_entry(uint32_t idx, uint32_t desc, int read_ok)
{
    l1_run_t r;
    r.start_idx = idx;
    r.end_idx = idx;
    r.pa_delta = 0u;
    r.pa_start = 0u;
    r.tex = 0u;
    r.c = 0u;
    r.b = 0u;
    r.xn = 0u;
    r.s = 0u;
    r.ap = 0u;
    r.dom = 0u;
    r.valid = 1;

    if (!read_ok) {
        r.kind = 5u;
        return r;
    }

    uint32_t type = desc & 3u;
    uint32_t va = idx << 20;
    if (type == 0u) {
        r.kind = 0u;
    } else if (type == 1u) {
        r.kind = 1u;
        r.pa_start = desc & 0xFFFFFC00u;
        r.pa_delta = r.pa_start - (idx * 0x400u);
        r.dom = (desc >> 5) & 0xFu;
    } else if (type == 2u) {
        uint32_t is_super = (desc >> 18) & 1u;
        r.kind = is_super ? 3u : 2u;
        r.pa_start = is_super ? (desc & 0xFF000000u) : (desc & 0xFFF00000u);
        r.pa_delta = r.pa_start - va;
        r.b = (desc >> 2) & 1u;
        r.c = (desc >> 3) & 1u;
        r.xn = (desc >> 4) & 1u;
        r.dom = is_super ? 0u : ((desc >> 5) & 0xFu);
        r.ap = ((desc >> 10) & 3u) | (((desc >> 15) & 1u) << 2);
        r.tex = (desc >> 12) & 7u;
        r.s = (desc >> 16) & 1u;
    } else {
        r.kind = 4u;
        r.pa_start = desc;
    }
    return r;
}

static int runs_mergeable(const l1_run_t *cur, const l1_run_t *nxt)
{
    if (!cur->valid || cur->kind != nxt->kind) return 0;
    if (cur->kind == 0u || cur->kind == 5u) return 1;
    if (cur->kind == 1u) {
        return cur->dom == nxt->dom && cur->pa_delta == nxt->pa_delta;
    }
    if (cur->kind == 2u || cur->kind == 3u) {
        return cur->pa_delta == nxt->pa_delta &&
               cur->tex == nxt->tex && cur->c == nxt->c && cur->b == nxt->b &&
               cur->xn == nxt->xn && cur->s == nxt->s &&
               cur->ap == nxt->ap && cur->dom == nxt->dom;
    }
    return 0;
}

static void print_run(m1_console_t *con, const l1_run_t *r)
{
    if (!r->valid) return;
    if (r->kind == 0u) {
        m1_console_printf(con, "%03X-%03X FLT\n", r->start_idx, r->end_idx);
    } else if (r->kind == 5u) {
        m1_console_printf(con, "%03X-%03X UNREAD\n", r->start_idx, r->end_idx);
    } else if (r->kind == 1u) {
        m1_console_printf(con, "%03X-%03X TBL %08X D%X\n",
                          r->start_idx, r->end_idx, r->pa_start, r->dom);
    } else if (r->kind == 2u || r->kind == 3u) {
        const char *tag = (r->kind == 3u) ? "SS" : ((r->pa_delta == 0u) ? "ID" : "MP");
        if (r->pa_delta == 0u && r->kind == 2u) {
            m1_console_printf(con, "%03X-%03X %s T%uC%uB%uX%u A%uS%uD%X\n",
                              r->start_idx, r->end_idx, tag,
                              r->tex, r->c, r->b, r->xn, r->ap, r->s, r->dom);
        } else {
            m1_console_printf(con, "%03X-%03X %s>%03X T%uC%uB%uX%u A%uD%X\n",
                              r->start_idx, r->end_idx, tag, r->pa_start >> 20,
                              r->tex, r->c, r->b, r->xn, r->ap, r->dom);
        }
    } else {
        m1_console_printf(con, "%03X-%03X RSV %08X\n", r->start_idx, r->end_idx, r->pa_start);
    }
}

void m1_mmu_dump_full_map(m1_console_t *con,
                          uint32_t ttbr0,
                          uint32_t ttbcr,
                          m1_phys_read32_fn reader,
                          void *ctx)
{
    if (ttbcr & 0x80000000u) {
        m1_console_printf(con, "TTBR0 MAP: LPAE\n");
        return;
    }
    uint32_t n = ttbcr & 7u;
    uint32_t entries = 4096u >> n;
    uint32_t mask = ~((1u << (14u - n)) - 1u);
    uint32_t l1_base = ttbr0 & mask;

    m1_console_printf(con, "TTBR0 MAP N=%u BASE=%08X\n", n, l1_base);

    l1_run_t cur;
    cur.valid = 0;

    for (uint32_t idx = 0; idx < entries; idx++) {
        uint32_t desc = 0u;
        int ok = (reader && reader(l1_base + idx * 4u, &desc, ctx) == 0);
        l1_run_t nxt = decode_l1_entry(idx, desc, ok);
        if (runs_mergeable(&cur, &nxt)) {
            cur.end_idx = idx;
        } else {
            print_run(con, &cur);
            cur = nxt;
        }
    }
    print_run(con, &cur);
}
