#include "../../m1/m1_config.h"
#include "../../m1/m1_console.h"
#include "../../m1/m1_fmt.h"
#include "../m2_bootargs.h"

typedef struct {
    uint32_t ba_pa;
    uint32_t entry_pc;
    uint32_t entry_sp;
    uint32_t entry_cpsr;
    uint32_t entry_sctlr;
} stub_entry_t;

/* Volatile accessors prevent clang from coalescing fields into ldrd (unsafe when MMU=0 / SO) */
static inline uint32_t vrd32(const volatile uint32_t *p)
{
    return *p;
}

static inline uint16_t vrd16(const volatile uint16_t *p)
{
    return *p;
}

static void uart2_putc(char c)
{
    for (uint32_t i = 0; i < UART_WAIT_MAX; i++) {
        if (UART2_UTRSTAT & UART_TX_EMPTY) break;
    }
    UART2_UTXH = (uint32_t)(uint8_t)c;
}

static void uart2_puts(const char *s)
{
    while (*s) {
        if (*s == '\n') uart2_putc('\r');
        uart2_putc(*s++);
    }
}

void m2_stub_main(const stub_entry_t *st)
{
    uint32_t ba_pa       = vrd32(&st->ba_pa);
    uint32_t entry_pc    = vrd32(&st->entry_pc);
    uint32_t entry_cpsr  = vrd32(&st->entry_cpsr);
    uint32_t entry_sctlr = vrd32(&st->entry_sctlr);

    const m2_boot_args_t *ba = (const m2_boot_args_t *)(uintptr_t)ba_pa;
    uint32_t fb_val = ba ? vrd32(&ba->Video.v_baseAddr) : 0u;
    uint32_t w_val  = ba ? vrd32(&ba->Video.v_width)    : 0u;
    uint32_t h_val  = ba ? vrd32(&ba->Video.v_height)   : 0u;
    uint32_t rb_val = ba ? vrd32(&ba->Video.v_rowBytes) : 0u;

    uint32_t fb = fb_val ? fb_val : FB_ADDR;
    uint32_t w  = w_val  ? w_val  : FB_WIDTH;
    uint32_t h  = h_val  ? h_val  : FB_HEIGHT;
    uint32_t rb = rb_val ? rb_val : FB_STRIDE;

    uint32_t bflags = ba ? vrd32(&ba->bootFlags) : 0u;

    m1_console_t con;
    m1_console_init(&con, fb, w, h, rb, (m1_serial_putc_fn)0, (m1_cache_clean_fn)0);
    m1_console_clear(&con, COL_BG);
    m1_console_draw_test_pattern(&con);
    m1_stage_marker(fb, rb, 10u, COL_STAGE10, (m1_cache_clean_fn)0);

    m1_console_set_colors(&con, COL_OK, COL_BG);
    m1_console_printf(&con, "=== M2 REACHED KERNEL ===\n");
    if ((bflags & 1u) == 0u) {
        uart2_puts("\r\n=== M2 REACHED KERNEL ===\r\n");
    }

    m1_console_set_colors(&con, COL_ACCENT, COL_BG);
    m1_console_printf(&con, "PC=%08X SCTLR=%08X\n", entry_pc, entry_sctlr);
    m1_console_printf(&con, " M=%u C=%u I=%u Z=%u CPSR=%08X\n",
                      (entry_sctlr >> 0) & 1u,
                      (entry_sctlr >> 2) & 1u,
                      (entry_sctlr >> 12) & 1u,
                      (entry_sctlr >> 11) & 1u,
                      entry_cpsr);

    uint32_t rev    = vrd16(&ba->Revision);
    uint32_t ver    = vrd16(&ba->Version);
    uint32_t vbase  = vrd32(&ba->virtBase);
    uint32_t pbase  = vrd32(&ba->physBase);
    uint32_t msz    = vrd32(&ba->memSize);
    uint32_t mact   = vrd32(&ba->memSizeActual);
    uint32_t topk   = vrd32(&ba->topOfKernelData);
    uint32_t mtype  = vrd32(&ba->machineType);
    uint32_t dt_va  = vrd32(&ba->deviceTreeP);
    uint32_t dt_len = vrd32(&ba->deviceTreeLength);
    uint32_t disp   = vrd32(&ba->Video.v_display);
    uint32_t depth  = vrd32(&ba->Video.v_depth);

    m1_console_set_colors(&con, COL_FG, COL_BG);
    m1_console_printf(&con, "R0=%08X REV=%u VER=%u\n", ba_pa, rev, ver);
    m1_console_printf(&con, "virtBase=%08X physBase=%08X\n", vbase, pbase);
    m1_console_printf(&con, "memSize =%08X Actual=%08X\n", msz, mact);
    m1_console_printf(&con, "topKern =%08X mach=%08X\n", topk, mtype);

    uint32_t dt_pa = dt_va - vbase + pbase;
    uint32_t root_props = vrd32((const volatile uint32_t *)(uintptr_t)dt_pa);
    uint32_t root_kids  = vrd32((const volatile uint32_t *)(uintptr_t)(dt_pa + 4u));
    m1_console_printf(&con, "dtP(VA) =%08X dtLen=%u\n", dt_va, dt_len);
    m1_console_printf(&con, "dtP(PA) =%08X root=%u/%u\n", dt_pa, root_props, root_kids);
    m1_console_printf(&con, "FB base=%08X disp=%u\n", fb_val, disp);
    m1_console_printf(&con, "FB %ux%u rb=%u bpp=%u\n", w_val, h_val, rb_val, depth);
    m1_console_printf(&con, "CMD: %s\n", ba->CommandLine);
    m1_console_printf(&con, "FLAGS=%08X KERNEL OK\n", bflags);
    if ((bflags & 1u) == 0u) {
        uart2_puts("M2 STUB DONE\r\n");
    }
}
