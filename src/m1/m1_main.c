#include "m1_config.h"
#include "m1_console.h"
#include "m1_fdt.h"
#include "m1_fmt.h"
#include "m1_mmu.h"
#include "m1_types.h"

#ifndef FAULT_TEST
#define FAULT_TEST 0
#endif

#ifndef M1B_ENABLE
#define M1B_ENABLE 0
#endif

void *memcpy(void *dst, const void *src, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    const uint8_t *s = (const uint8_t *)src;
    for (size_t i = 0; i < n; i++) d[i] = s[i];
    return dst;
}

void *memset(void *dst, int c, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    for (size_t i = 0; i < n; i++) d[i] = (uint8_t)c;
    return dst;
}

extern void dcache_clean_range(uint32_t start, uint32_t end);
extern void m1_trigger_undef(void);
extern uint32_t m1b_disable_mmu_and_caches(void);

static void uart2_putc(char c)
{
    for (uint32_t i = 0; i < UART_WAIT_MAX; i++) {
        if (UART2_UTRSTAT & UART_TX_EMPTY) {
            break;
        }
    }
    UART2_UTXH = (uint32_t)(uint8_t)c;
}

static int phone_phys_read32(uint32_t phys_addr, uint32_t *out_val, void *ctx)
{
    (void)ctx;
    if ((phys_addr & 3u) != 0u) return -1;
    if (phys_addr < DRAM_BASE || phys_addr > (DRAM_END - 4u)) return -2;
    *out_val = *(volatile const uint32_t *)(uintptr_t)phys_addr;
    return 0;
}

/* CP15 reads (invoked ONLY AFTER VBAR vector table + panic handler are live!) */
static inline uint32_t rd_midr(void)       { uint32_t v; __asm__ volatile("mrc p15,0,%0,c0,c0,0":"=r"(v)); return v; }
static inline uint32_t rd_mpidr(void)      { uint32_t v; __asm__ volatile("mrc p15,0,%0,c0,c0,5":"=r"(v)); return v; }
static inline uint32_t rd_ttbr0(void)      { uint32_t v; __asm__ volatile("mrc p15,0,%0,c2,c0,0":"=r"(v)); return v; }
static inline uint32_t rd_ttbcr(void)      { uint32_t v; __asm__ volatile("mrc p15,0,%0,c2,c0,2":"=r"(v)); return v; }
static inline uint32_t rd_dacr(void)       { uint32_t v; __asm__ volatile("mrc p15,0,%0,c3,c0,0":"=r"(v)); return v; }
static inline uint32_t rd_contextidr(void) { uint32_t v; __asm__ volatile("mrc p15,0,%0,c13,c0,1":"=r"(v)); return v; }
/* Potentially trapped/banked under TrustZone or NSACR: */
static inline uint32_t rd_ttbr1(void)      { uint32_t v; __asm__ volatile("mrc p15,0,%0,c2,c0,1":"=r"(v)); return v; }
static inline uint32_t rd_cpacr(void)      { uint32_t v; __asm__ volatile("mrc p15,0,%0,c1,c0,2":"=r"(v)); return v; }
static inline uint32_t rd_actlr(void)      { uint32_t v; __asm__ volatile("mrc p15,0,%0,c1,c0,1":"=r"(v)); return v; }

static const char *exc_name(uint32_t t)
{
    switch (t) {
    case 0: return "RESET";
    case 1: return "UNDEFINED INSN";
    case 2: return "SVC CALL";
    case 3: return "PREFETCH ABORT";
    case 4: return "DATA ABORT";
    case 5: return "RESERVED EXC";
    case 6: return "IRQ";
    case 7: return "FIQ";
    default: return "UNKNOWN";
    }
}

void m1_panic(const m1_panic_frame_t *f)
{
    m1_console_t con;
    m1_console_init(&con, FB_ADDR, FB_WIDTH, FB_HEIGHT, FB_STRIDE, uart2_putc, dcache_clean_range);
    m1_console_clear(&con, COL_PANIC_BG);
    m1_console_draw_test_pattern(&con);
    m1_console_set_colors(&con, COL_WHITE, COL_PANIC_BG);

    m1_console_printf(&con, "!!! M1 PANIC: %s !!!\n", exc_name(f->exc_type));
    m1_console_printf(&con, "LR=%08X SPSR=%08X\n", f->lr, f->spsr);
    m1_console_printf(&con, "DFSR=%08X DFAR=%08X\n", f->dfsr, f->dfar);
    m1_console_printf(&con, "IFSR=%08X IFAR=%08X\n", f->ifsr, f->ifar);
    m1_console_printf(&con, "SCTL=%08X SP_E=%08X\n", f->sctlr, f->sp_exc);
    m1_console_printf(&con, "R0=%08X R1=%08X\n", f->r[0], f->r[1]);
    m1_console_printf(&con, "R2=%08X R3=%08X\n", f->r[2], f->r[3]);
    m1_console_printf(&con, "R4=%08X R5=%08X\n", f->r[4], f->r[5]);
    m1_console_printf(&con, "R6=%08X R7=%08X\n", f->r[6], f->r[7]);
    m1_console_printf(&con, "R8=%08X R9=%08X\n", f->r[8], f->r[9]);
    m1_console_printf(&con, "RA=%08X RB=%08X\n", f->r[10], f->r[11]);
    m1_console_printf(&con, "RC=%08X\n", f->r[12]);
    m1_console_flush(&con);
}

void m1_main(const m1_boot_info_t *info)
{
    m1_console_t con;
    m1_console_init(&con, FB_ADDR, FB_WIDTH, FB_HEIGHT, FB_STRIDE, uart2_putc, dcache_clean_range);

    /* Stage 4: Draw straightness test pattern (preserves top 22px marker strip) */
    m1_console_draw_test_pattern(&con);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 4u, COL_STAGE4, dcache_clean_range);

    /* Stage 5: Console clear & initialization */
    m1_console_clear(&con, COL_BG);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 5u, COL_STAGE5, dcache_clean_range);

    m1_console_set_colors(&con, COL_ACCENT, COL_BG);
    m1_console_printf(&con, "M1 CONSOLE W=%u H=%u S=%u\n", FB_WIDTH, FB_HEIGHT, FB_STRIDE);

    m1_console_set_colors(&con, COL_FG, COL_BG);
    m1_console_printf(&con, "PC=%08X SP=%08X\n", info->load_base, info->sp);
    m1_console_printf(&con, "NOW_SP=%08X PAN_SP=%08X\n", info->stack_top, info->panic_top);
    m1_console_printf(&con, "GOT0=%08X SZ=%X (%s)\n",
                      info->got0, info->img_size,
                      m1_got_entry_valid(info->got0, info->load_base, info->img_size) ? "OK" : "BAD");
    m1_console_printf(&con, "R0=%08X R1=%08X\n", info->r0, info->r1);
    m1_console_printf(&con, "R2=%08X CPSR=%08X\n", info->r2, info->orig_cpsr);

    uint32_t osct = info->orig_sctlr;
    m1_console_printf(&con, "SCTLR %08X->%08X\n", osct, info->now_sctlr);
    m1_console_printf(&con, " M=%u A=%u C=%u Z=%u I=%u V=%u\n",
                      (osct >> 0) & 1u, (osct >> 1) & 1u, (osct >> 2) & 1u,
                      (osct >> 11) & 1u, (osct >> 12) & 1u, (osct >> 13) & 1u);
    m1_console_printf(&con, "VBAR %08X->%08X\n", info->orig_vbar, info->now_vbar);
    m1_console_flush(&con);

    /* Stage 6: CP15 register dump (now safe behind live VBAR panic handler) */
    uint32_t midr = rd_midr();
    uint32_t mpidr = rd_mpidr();
    uint32_t ttbr0 = rd_ttbr0();
    uint32_t ttbcr = rd_ttbcr();
    uint32_t dacr = rd_dacr();
    uint32_t ctxidr = rd_contextidr();
    uint32_t ttbr1 = rd_ttbr1();
    uint32_t cpacr = rd_cpacr();
    uint32_t actlr = rd_actlr();

    m1_console_printf(&con, "MIDR=%08X MPID=%08X\n", midr, mpidr);
    m1_console_printf(&con, "T0=%08X T1=%08X\n", ttbr0, ttbr1);
    m1_console_printf(&con, "TTBCR=%08X DACR=%08X\n", ttbcr, dacr);
    m1_console_printf(&con, "CTXI=%08X CPAC=%08X\n", ctxidr, cpacr);
    m1_console_printf(&con, "ACTL=%08X\n", actlr);
    m1_console_flush(&con);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 6u, COL_STAGE6, dcache_clean_range);

    /* Stage 7: Read-only TTBR0/TTBR1 page-table walk */
    m1_console_set_colors(&con, COL_WARN, COL_BG);
    m1_mmu_dump_regions(&con, info->now_sctlr, ttbr0, ttbr1, ttbcr, phone_phys_read32, (void *)0);
    m1_console_flush(&con);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 7u, COL_STAGE7, dcache_clean_range);

    /* Stage 8: Defensive FDT parser */
    m1_console_set_colors(&con, COL_OK, COL_BG);
    uint32_t fdt_max = (info->r2 >= DRAM_BASE && info->r2 < DRAM_END) ? (DRAM_END - info->r2) : 0u;
    m1_fdt_dump(&con, (const uint8_t *)(uintptr_t)info->r2, info->r2, DRAM_BASE, DRAM_END, fdt_max, (void *)0);
    m1_console_flush(&con);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 8u, COL_STAGE8, dcache_clean_range);

    /* Stage 9: M1 complete */
    m1_console_set_colors(&con, COL_ACCENT, COL_BG);
    m1_console_printf(&con, "M1 DONE FAULT_TEST=%u\n", (uint32_t)FAULT_TEST);
    m1_console_flush(&con);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 9u, COL_STAGE9, dcache_clean_range);

#if M1B_ENABLE
    /* M1b (i): Full TTBR0 run-length map */
    m1_console_set_colors(&con, COL_WARN, COL_BG);
    m1_mmu_dump_full_map(&con, ttbr0, ttbcr, phone_phys_read32, (void *)0);
    m1_console_flush(&con);

    /* M1b (ii): Every /reserved-memory child + every depth-1 DT node name */
    m1_console_set_colors(&con, COL_OK, COL_BG);
    m1_fdt_dump_m1b(&con, (const uint8_t *)(uintptr_t)info->r2, info->r2, DRAM_BASE, DRAM_END, fdt_max);

    /* Flush everything on screen before attempting MMU-OFF */
    m1_console_set_colors(&con, COL_ACCENT, COL_BG);
    m1_console_printf(&con, "MMU OFF: flushing...\n");
    m1_console_flush(&con);

    /* M1b (iii): Disable MMU + D/I caches + branch predictor from identity-mapped code */
    {
        uint32_t off_sctlr = m1b_disable_mmu_and_caches();
        con.cache_clean = (m1_cache_clean_fn)0;
        m1_stage_marker(FB_ADDR, FB_STRIDE, 10u, COL_STAGE10, (m1_cache_clean_fn)0);
        m1_console_set_colors(&con, COL_ACCENT, COL_BG);
        m1_console_printf(&con, "MMU OFF OK SCTLR=%08X\n", off_sctlr);
        m1_console_printf(&con, " M=%u C=%u I=%u Z=%u\n",
                          (off_sctlr >> 0) & 1u, (off_sctlr >> 2) & 1u,
                          (off_sctlr >> 12) & 1u, (off_sctlr >> 11) & 1u);
    }
#endif

#if FAULT_TEST == 1
    m1_trigger_undef();
#elif FAULT_TEST == 2
    {
        volatile uint32_t x = *(volatile const uint32_t *)0xF0000000u;
        (void)x;
    }
#elif FAULT_TEST == 3
    {
        void (*bad_fn)(void) = (void (*)(void))0xF0000000u;
        bad_fn();
    }
#endif
}
