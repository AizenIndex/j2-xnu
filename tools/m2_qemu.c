#include "m1_config.h"
#include "m1_console.h"
#include "m1_fmt.h"
#include "m1_types.h"
#include "m2_apple_dt.h"
#include "m2_bootargs.h"
#include "m2_macho.h"

#define PL011_DR (*(volatile uint32_t *)0x09000000u)
#define PL011_FR (*(volatile uint32_t *)0x09000018u)

extern const uint8_t stub_macho_blob[];
extern const uint8_t stub_macho_blob_end[];
extern uint32_t m2_disable_mmu_and_caches(void);
extern void dcache_clean_range(uint32_t start, uint32_t end);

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

void m2_main(const void *p) { (void)p; }
void m2_panic(const void *f) { (void)f; }

static void pl011_putc(char c)
{
    while (PL011_FR & (1u << 5)) {}
    PL011_DR = (uint32_t)(uint8_t)c;
}

static void pl011_puts(const char *s)
{
    while (*s) {
        if (*s == '\n') pl011_putc('\r');
        pl011_putc(*s++);
    }
}

static void qemu_exit(uint32_t code)
{
    register uint32_t r0 __asm__("r0") = 0x18u;
    register uint32_t r1 __asm__("r1") = (code == 0u) ? 0x20026u : 0x20023u;
    __asm__ volatile("svc #0x123456" : "+r"(r0) : "r"(r1) : "memory");
    for (;;) {}
}

void qemu_m2_main(void)
{
    uint32_t fake_fb = 0x42005000u;
    m1_console_t con;
    m1_console_init(&con, fake_fb, FB_WIDTH, FB_HEIGHT, FB_STRIDE, pl011_putc, dcache_clean_range);

    /* Ensure WB scratch line in 0x43000000 gets dirtied so DCCISW clean+invalidate is exercised */
    volatile uint32_t *wb_scratch = (volatile uint32_t *)0x43001000u;
    *wb_scratch = 0xCAFEBABEu;

    uint32_t blob_sz = (uint32_t)(stub_macho_blob_end - stub_macho_blob);
    uint32_t phys_base = 0x44000000u;
    uint32_t phys_limit = 0x48000000u;
    uint32_t virt_base = 0x80000000u;

    m2_macho_info_t minfo;
    int rc = m2_macho_load(stub_macho_blob, blob_sz, virt_base, phys_base, phys_limit, (uint8_t *)0, &minfo);
    if (rc != 0) {
        pl011_puts("MACHO LOAD ERR\n");
        qemu_exit(1u);
    }

    uint32_t dt_pa = minfo.end_kern_pa;
    uint32_t dt_len = m2_build_apple_dt((uint8_t *)(uintptr_t)dt_pa, 0x10000u);
    if (dt_len == 0u) {
        pl011_puts("APPLE DT ERR\n");
        qemu_exit(1u);
    }

    uint32_t ba_pa = (dt_pa + dt_len + 4095u) & ~4095u;
    uint32_t top_pa = (ba_pa + (uint32_t)sizeof(m2_boot_args_t) + 16383u) & ~16383u;
    memset((void *)(uintptr_t)top_pa, 0, 10u * 4096u);

    m2_boot_args_t *ba = (m2_boot_args_t *)(uintptr_t)ba_pa;
    memset(ba, 0, sizeof(*ba));
    ba->Revision = M2_BOOT_ARGS_REVISION2;
    ba->Version = M2_BOOT_ARGS_VERSION2;
    ba->virtBase = virt_base;
    ba->physBase = phys_base;
    ba->memSize = phys_limit - phys_base;
    ba->topOfKernelData = top_pa;
    ba->Video.v_baseAddr = fake_fb;
    ba->Video.v_display = 1u;
    ba->Video.v_rowBytes = FB_STRIDE;
    ba->Video.v_width = FB_WIDTH;
    ba->Video.v_height = FB_HEIGHT;
    ba->Video.v_depth = 32u;
    ba->machineType = 0x1F45u;
    ba->deviceTreeP = dt_pa - phys_base + virt_base;
    ba->deviceTreeLength = dt_len;
    const char *cmd = "debug=0x14e serial=3 -v rd=md0";
    for (uint32_t i = 0; i < 64u; i++) {
        ba->CommandLine[i] = cmd[i];
        if (!cmd[i]) break;
    }
    ba->bootFlags = 1u; /* skip Exynos UART2 MMIO in QEMU */
    ba->memSizeActual = ba->memSize;

    m1_console_printf(&con, "QEMU_PRE_HANDOFF entry=%08X ba=%08X dt=%08X\n",
                      minfo.entry_pa, ba_pa, dt_pa);
    m1_console_flush(&con);

    uint32_t off_sctlr = m2_disable_mmu_and_caches();
    /* Call loaded armv7 Mach-O stub directly with MMU OFF, C=0, I=0 */
    typedef void (*stub_fn_t)(uint32_t ba_pa, uint32_t magic);
    stub_fn_t fn = (stub_fn_t)(uintptr_t)minfo.entry_pa;
    fn(ba_pa, 0x51454D55u);

    /* Verify stub drew Stage 10 marker, non-background text in line 0, and WB write flushed */
    volatile const uint32_t *fb_px = (volatile const uint32_t *)(uintptr_t)fake_fb;
    uint32_t m10 = fb_px[6u * (FB_STRIDE / 4u) + (6u + 9u * 20u + 4u)];
    int text_pixels = 0;
    for (uint32_t y = 26u; y < 44u; y++) {
        for (uint32_t x = 8u; x < 300u; x++) {
            if (fb_px[y * (FB_STRIDE / 4u) + x] == COL_OK) text_pixels++;
        }
    }
    int wb_ok = (*wb_scratch == 0xCAFEBABEu);
    int sctlr_ok = ((off_sctlr & ((1u << 0) | (1u << 2) | (1u << 12))) == 0u);

    m1_console_t post_con;
    m1_console_init(&post_con, fake_fb, FB_WIDTH, FB_HEIGHT, FB_STRIDE, pl011_putc, 0);
    m1_console_printf(&post_con, "QEMU_M2_CHECK off=%08X sctlr_ok=%d m10=%d text_px=%d wb=%d\n",
                      off_sctlr, sctlr_ok, (m10 == COL_STAGE10), text_pixels, wb_ok);

    if (!sctlr_ok || m10 != COL_STAGE10 || text_pixels < 50 || !wb_ok) {
        qemu_exit(1u);
    }
    pl011_puts("QEMU_M2_STUB_ALL_OK\n");
    qemu_exit(0u);
}
