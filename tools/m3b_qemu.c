#include "m1_config.h"
#include "m1_console.h"
#include "m1_fmt.h"
#include "m1_types.h"
#include "m2_apple_dt.h"
#include "m2_bootargs.h"
#include "m2_macho.h"

#define PL011_DR (*(volatile uint32_t *)0x09000000u)
#define PL011_FR (*(volatile uint32_t *)0x09000018u)

extern const uint8_t xnu_macho_blob[];
extern const uint8_t xnu_macho_blob_end[];
extern uint32_t m2_disable_mmu_and_caches(void);
extern void m2_jump_kernel(uint32_t boot_args_pa, uint32_t entry_pa);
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

static void qemu_exit(uint32_t code)
{
    register uint32_t r0 __asm__("r0") = 0x18u;
    register uint32_t r1 __asm__("r1") = (code == 0u) ? 0x20026u : 0x20023u;
    __asm__ volatile("svc #0x123456" : "+r"(r0) : "r"(r1) : "memory");
    for (;;) {}
}

void qemu_m3a_main(void)
{
    uint32_t fake_fb = 0x42005000u;
    m1_console_t con;
    m1_console_init(&con, fake_fb, FB_WIDTH, FB_HEIGHT, FB_STRIDE, pl011_putc, dcache_clean_range);

    uint32_t blob_sz = (uint32_t)(xnu_macho_blob_end - xnu_macho_blob);
    uint32_t phys_base = 0x44000000u;
    uint32_t phys_limit = 0x4C000000u; /* 128 MiB */
    uint32_t virt_base = 0x80000000u;

    m2_macho_info_t minfo;
    int rc = m2_macho_load(xnu_macho_blob, blob_sz, virt_base, phys_base, phys_limit, (uint8_t *)0, &minfo);
    if (rc != 0) {
        m1_console_printf(&con, "MACHO LOAD ERR %d\n", rc);
        qemu_exit(1u);
    }

    uint32_t dt_pa = minfo.end_kern_pa;
    uint32_t dt_len = m2_build_apple_dt((uint8_t *)(uintptr_t)dt_pa, 0x10000u);
    if (dt_len == 0u) {
        m1_console_printf(&con, "DT ERR\n");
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
    for (uint32_t i = 0; cmd[i]; i++) ba->CommandLine[i] = cmd[i];
    ba->bootFlags = 0u;
    ba->memSizeActual = phys_limit - phys_base;

    m1_console_printf(&con, "M3B_QEMU JUMPING: ba=%08X entry_pa=%08X entry_va=%08X top=%08X\n",
                      ba_pa, minfo.entry_pa, minfo.entry_va, top_pa);
    m2_disable_mmu_and_caches();
    m2_jump_kernel(ba_pa, minfo.entry_pa);
}
