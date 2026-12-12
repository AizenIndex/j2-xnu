#include "m1_config.h"
#include "m1_console.h"
#include "m1_fdt.h"
#include "m1_mmu.h"
#include "m1_types.h"

#define PL011_DR (*(volatile uint32_t *)0x09000000u)
#define PL011_FR (*(volatile uint32_t *)0x09000018u)

/* Fake framebuffer in WT mapped region 0x42000000..0x421FA400 */
#define QEMU_FB_ADDR 0x42000000u
/* Write-Back cached test buffer at 0x43000000 */
#define QEMU_WB_BUF  ((volatile uint32_t *)0x43000000u)

extern void dcache_clean_range(uint32_t start, uint32_t end);
extern uint32_t m1b_disable_mmu_and_caches(void);
extern const uint8_t j2_dtb_blob[];
extern const uint8_t j2_dtb_blob_end[];

/* Satisfy m1_start.S / compiler libc references cleanly */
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
void m1_panic(const m1_panic_frame_t *f) { (void)f; }
void m1_main(const m1_boot_info_t *info) { (void)info; }

static void qemu_putc(char c)
{
    while (PL011_FR & (1u << 5)) {}
    PL011_DR = (uint32_t)(uint8_t)c;
}

static void qemu_exit(uint32_t ok)
{
    register uint32_t r0 __asm__("r0") = 0x18u;
    register uint32_t r1 __asm__("r1") = ok ? 0x20026u : 0x20024u;
    __asm__ volatile("svc #0x123456" : "+r"(r0) : "r"(r1) : "memory");
}

static int qemu_phys_read32(uint32_t pa, uint32_t *out, void *ctx)
{
    (void)ctx;
    if ((pa & 3u) != 0u) return -1;
    if (pa < 0x40000000u || pa >= 0x48000000u) return -2;
    *out = *(volatile const uint32_t *)(uintptr_t)pa;
    return 0;
}

void qemu_m1b_main(void)
{
    uint32_t sctlr_on, ttbr0, ttbcr;
    __asm__ volatile("mrc p15,0,%0,c1,c0,0" : "=r"(sctlr_on));
    __asm__ volatile("mrc p15,0,%0,c2,c0,0" : "=r"(ttbr0));
    __asm__ volatile("mrc p15,0,%0,c2,c0,2" : "=r"(ttbcr));

    /* Clear SCTLR.A like m1_start.S */
    __asm__ volatile("bic %0,%0,#2; mcr p15,0,%0,c1,c0,0; dsb sy; isb" : "+r"(sctlr_on));

    /* Dirty some WB cache lines in 0x43000000 to verify DCCISW flushes them before MMU off! */
    QEMU_WB_BUF[0] = 0xCAFEBABEu;
    QEMU_WB_BUF[16] = 0x12345678u;

    m1_console_t con;
    m1_console_init(&con, QEMU_FB_ADDR, FB_WIDTH, FB_HEIGHT, FB_STRIDE, qemu_putc, dcache_clean_range);
    m1_console_draw_test_pattern(&con);
    m1_console_clear(&con, COL_BG);
    for (uint32_t s = 1u; s <= 9u; s++) {
        m1_stage_marker(QEMU_FB_ADDR, FB_STRIDE, s, COL_STAGE9, dcache_clean_range);
    }

    m1_console_printf(&con, "QEMU_MMU_ON SCTLR=%08X T0=%08X\n", sctlr_on, ttbr0);
    m1_mmu_dump_full_map(&con, ttbr0, ttbcr, qemu_phys_read32, 0);

    uint32_t dt_sz = (uint32_t)(j2_dtb_blob_end - j2_dtb_blob);
    m1_fdt_dump_m1b(&con, j2_dtb_blob, (uint32_t)(uintptr_t)j2_dtb_blob,
                    0x40000000u, 0x48000000u, dt_sz);

    m1_console_printf(&con, "MMU OFF: flushing...\n");
    m1_console_flush(&con);

    uint32_t sctlr_off = m1b_disable_mmu_and_caches();
    con.cache_clean = 0;
    m1_stage_marker(QEMU_FB_ADDR, FB_STRIDE, 10u, COL_STAGE10, 0);
    m1_console_printf(&con, "MMU OFF OK SCTLR=%08X\n M=%u C=%u I=%u Z=%u\n",
                      sctlr_off,
                      (sctlr_off >> 0) & 1u, (sctlr_off >> 2) & 1u,
                      (sctlr_off >> 12) & 1u, (sctlr_off >> 11) & 1u);

    volatile uint32_t *fb = (volatile uint32_t *)(uintptr_t)QEMU_FB_ADDR;
    int m10_ok = (fb[4u * FB_WIDTH + (6u + 9u * 20u)] == COL_STAGE10);
    int wb_ok = (QEMU_WB_BUF[0] == 0xCAFEBABEu && QEMU_WB_BUF[16] == 0x12345678u);
    int off_ok = ((sctlr_off & ((1u << 0) | (1u << 2) | (1u << 11) | (1u << 12))) == 0u);
    m1_console_printf(&con, "CHECKS: M10=%d WB=%d OFF=%d\n", m10_ok, wb_ok, off_ok);

    qemu_exit(m10_ok && wb_ok && off_ok);
}
