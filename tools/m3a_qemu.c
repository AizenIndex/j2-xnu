#include "m1_config.h"
#include "m1_console.h"
#include "m1_fmt.h"
#include "m1_types.h"
#include "m2_macho.h"
#include "m3a_expected.h"

#define PL011_DR (*(volatile uint32_t *)0x09000000u)
#define PL011_FR (*(volatile uint32_t *)0x09000018u)

extern const uint8_t xnu_macho_blob[];
extern const uint8_t xnu_macho_blob_end[];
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

    uint32_t scanned = m2_macho_scan_size(xnu_macho_blob, 0x01E00000u);
    uint32_t actual_sz = (uint32_t)(xnu_macho_blob_end - xnu_macho_blob);
    m1_console_printf(&con, "RD=MACHO_SCAN sz=%u actual=%u\n", scanned, actual_sz);
    if (scanned != actual_sz || scanned != M3A_EXP_FILE_SIZE) {
        m1_console_printf(&con, "FAIL: scan_size mismatch\n");
        qemu_exit(1u);
    }

    uint32_t phys_base = 0x44000000u;
    uint32_t phys_limit = 0x48000000u;
    uint32_t virt_base = 0x80000000u;
    m2_macho_info_t minfo;
    int rc = m2_macho_load(xnu_macho_blob, scanned, virt_base, phys_base, phys_limit, (uint8_t *)0, &minfo);
    m1_console_printf(&con, "MACHO rc=%d seg=%u ENT VA=%08X PA=%08X\n",
                      rc, minfo.seg_count, minfo.entry_va, minfo.entry_pa);
    if (rc != 0 || minfo.seg_count != M3A_EXP_SEG_COUNT || minfo.entry_va != M3A_EXP_ENTRY_VA) {
        m1_console_printf(&con, "FAIL: macho_load\n");
        qemu_exit(1u);
    }

    int all_ok = 1;
    for (uint32_t i = 0u; i < minfo.seg_count; i++) {
        const m2_seg_info_t *s = &minfo.segs[i];
        const m3a_exp_seg_t *e = &m3a_expected_segs[i];
        int match = (m1_strcmp(s->name, e->name) == 0 &&
                     s->vmaddr == e->vmaddr &&
                     s->filesize == e->filesize &&
                     s->crc32 == e->crc32);
        if (!match) all_ok = 0;
        m1_console_printf(&con, "SEG[%u] %s VA=%08X PA=%08X f=%X m=%X RAM_CRC=%08X EXP=%08X %s\n",
                          i, s->name, s->vmaddr, s->pa, s->filesize, s->vmsize, s->crc32, e->crc32,
                          match ? "MATCH" : "MISMATCH");
    }

    if (!all_ok) {
        m1_console_printf(&con, "M3a FAIL\n");
        qemu_exit(1u);
    }
    m1_console_printf(&con, "M3a PASS - NOT JUMPING\n");
    qemu_exit(0u);
}
