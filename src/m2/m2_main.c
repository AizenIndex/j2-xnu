#include "../m1/m1_config.h"
#include "../m1/m1_console.h"
#include "../m1/m1_fdt.h"
#include "../m1/m1_fmt.h"
#include "../m1/m1_types.h"
#include "m2_apple_dt.h"
#include "m2_bootargs.h"
#include "m2_macho.h"
#ifdef M3A_USE_EXPECTED
#include "m3a_expected.h"
#endif

#ifndef M3A_JUMP
#define M3A_JUMP 0
#endif

/* M2 physical layout constants from RAM_MAP.md & M2_DESIGN.md */
#define XNU_VIRT_BASE       0x80000000u
#ifndef XNU_PHYS_BASE
#define XNU_PHYS_BASE       0x30000000u
#endif
#ifndef XNU_MEM_SIZE
#define XNU_MEM_SIZE        0x20000000u   /* [0x30000000, 0x50000000) = 512 MiB */
#endif
#define XNU_PHYS_LIMIT      (XNU_PHYS_BASE + XNU_MEM_SIZE)

#define SBOOT_HDR_ADDR      0x20007800u
#define SBOOT_RAMDISK_ADDR  0x22000000u
#define SBOOT_RAMDISK_MAX   0x01E00000u   /* 30 MiB S-Boot limit */

#define M2_DT_BUF_MAX       0x00010000u   /* 64 KiB cap for serialized Apple DT */
#define M2_BOOT_PAGES_BYTES (10u * 4096u) /* 10 XNU boot pages at topOfKernelData */

/* Camera-independent retention breadcrumbs in ess_setup tail (0x26E00000) */
#define BC_ADDR             0x26E00000u
#define BC_MAGIC            0x4A324243u   /* "J2BC" */
#define BC_OFF_MAGIC        0x00u
#define BC_OFF_STAGE        0x04u
#define BC_OFF_COUNT        0x08u
#define BC_OFF_WTCON        0x0Cu
#define BC_OFF_CANARY1      0x10u
#define BC_OFF_CANARY2      0x14u

#ifdef QEMU_FAST_PAUSE
#define M3B_PAUSE_ITERS     100000u
#else
#define M3B_PAUSE_ITERS     8000000u      /* ~3.18s at measured 0.398 us/iter */
#endif

extern void dcache_clean_range(uint32_t start, uint32_t end);
extern uint32_t m2_disable_mmu_and_caches(void);
extern void m2_jump_kernel(uint32_t boot_args_pa, uint32_t entry_pa);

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

static void uart2_putc(char c)
{
    for (uint32_t i = 0; i < UART_WAIT_MAX; i++) {
        if (UART2_UTRSTAT & UART_TX_EMPTY) break;
    }
    UART2_UTXH = (uint32_t)(uint8_t)c;
}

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

void m2_panic(const m1_panic_frame_t *f)
{
    m1_console_t con;
    m1_console_init(&con, FB_ADDR, FB_WIDTH, FB_HEIGHT, FB_STRIDE, uart2_putc, dcache_clean_range);
    m1_console_clear(&con, COL_PANIC_BG);
    m1_console_draw_test_pattern(&con);
    m1_console_set_colors(&con, COL_WHITE, COL_PANIC_BG);
    m1_console_printf(&con, "!!! M2 PANIC: %s !!!\n", exc_name(f->exc_type));
    m1_console_printf(&con, "LR=%08X SPSR=%08X\n", f->lr, f->spsr);
    m1_console_printf(&con, "DFSR=%08X DFAR=%08X\n", f->dfsr, f->dfar);
    m1_console_printf(&con, "IFSR=%08X IFAR=%08X\n", f->ifsr, f->ifar);
    m1_console_printf(&con, "SCTL=%08X SP_E=%08X\n", f->sctlr, f->sp_exc);
    m1_console_printf(&con, "R0=%08X R1=%08X\n", f->r[0], f->r[1]);
    m1_console_printf(&con, "R2=%08X R3=%08X\n", f->r[2], f->r[3]);
    m1_console_flush(&con);
}

static uint32_t read_le32_volatile(uint32_t addr)
{
    return *(volatile const uint32_t *)(uintptr_t)addr;
}

static int find_ramdisk_blob(uint32_t *out_addr, uint32_t *out_size)
{
    /* Verify "ANDROID!" magic at S-Boot staged boot_img_hdr (0x20007800) */
    uint32_t m0 = read_le32_volatile(SBOOT_HDR_ADDR + 0u);
    uint32_t m1 = read_le32_volatile(SBOOT_HDR_ADDR + 4u);
    if (m0 == 0x52444E41u && m1 == 0x2144494Fu) {
        uint32_t r_size = read_le32_volatile(SBOOT_HDR_ADDR + 16u);
        uint32_t r_addr = read_le32_volatile(SBOOT_HDR_ADDR + 20u);
        if (r_size > 28u && r_size <= SBOOT_RAMDISK_MAX &&
            r_addr >= DRAM_BASE && r_addr + r_size <= DRAM_END) {
            *out_addr = r_addr;
            *out_size = r_size;
            return 0;
        }
    }
    /* Fallback: scan Mach-O load commands at 0x22000000 for exact payload size */
    if (read_le32_volatile(SBOOT_RAMDISK_ADDR) == 0xFEEDFACEu) {
        uint32_t scanned = m2_macho_scan_size((const uint8_t *)(uintptr_t)SBOOT_RAMDISK_ADDR,
                                              SBOOT_RAMDISK_MAX);
        if (scanned > 28u && scanned <= SBOOT_RAMDISK_MAX) {
            *out_addr = SBOOT_RAMDISK_ADDR;
            *out_size = scanned;
            return 1;
        }
    }
    return -1;
}

#if M3A_JUMP
static uint32_t align_up(uint32_t val, uint32_t align)
{
    return (val + align - 1u) & ~(align - 1u);
}

static void copy_cstr(char *dst, const char *src, uint32_t cap)
{
    uint32_t i = 0;
    while (i + 1u < cap && src[i] != '\0') {
        dst[i] = src[i];
        i++;
    }
    dst[i] = '\0';
}
#endif

static void m3a_progress_cb(uint32_t seg_idx, const char *seg_name, const char *phase, void *ctx)
{
    m1_console_t *con = (m1_console_t *)ctx;
    m1_console_set_colors(con, COL_MUTED, COL_BG);
    m1_console_printf(con, "SEG %u %s %s...\n", seg_idx, phase, seg_name);
    m1_console_flush(con);
}

void m2_main(const m1_boot_info_t *info)
{
    m1_console_t con;
    m1_console_init(&con, FB_ADDR, FB_WIDTH, FB_HEIGHT, FB_STRIDE, uart2_putc, dcache_clean_range);

    m1_console_draw_test_pattern(&con);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 1u, COL_STAGE1, dcache_clean_range);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 2u, COL_STAGE2, dcache_clean_range);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 3u, COL_STAGE3, dcache_clean_range);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 4u, COL_STAGE4, dcache_clean_range);
    m1_console_clear(&con, COL_BG);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 5u, COL_STAGE5, dcache_clean_range);

    m1_console_set_colors(&con, COL_ACCENT, COL_BG);
    m1_console_printf(&con, "M3a LOADER W=%u H=%u S=%u\n", FB_WIDTH, FB_HEIGHT, FB_STRIDE);

    m1_console_set_colors(&con, COL_FG, COL_BG);
    m1_console_printf(&con, "PC=%08X R1=%X R2=%08X\n", info->load_base, info->r1, info->r2);
    m1_console_printf(&con, "SC=%08X->%08X VB=%08X\n",
                      info->orig_sctlr, info->now_sctlr, info->now_vbar);

#if M3A_JUMP
    /* Initialize / increment camera-independent breadcrumb record at 0x26E00000 */
    volatile uint32_t *bc = (volatile uint32_t *)(uintptr_t)BC_ADDR;
    uint32_t bc_count = 1u;
    if (bc[BC_OFF_MAGIC >> 2] == BC_MAGIC) {
        bc_count = bc[BC_OFF_COUNT >> 2] + 1u;
    } else {
        bc[BC_OFF_MAGIC >> 2] = BC_MAGIC;
    }
    bc[BC_OFF_COUNT >> 2] = bc_count;
    bc[BC_OFF_STAGE >> 2] = 1u;
    bc[BC_OFF_WTCON >> 2] = 0u;
    bc[BC_OFF_CANARY1 >> 2] = 0u;
    bc[BC_OFF_CANARY2 >> 2] = 0u;
#endif

    /* Locate Mach-O payload in S-Boot ramdisk slot */
    uint32_t rd_addr = 0u, rd_size = 0u;
    int rd_rc = find_ramdisk_blob(&rd_addr, &rd_size);
    const char *rd_path = (rd_rc == 0) ? "HDR" : ((rd_rc == 1) ? "MACHO" : "NONE");
    m1_console_printf(&con, "RD=%s %08X %u\n", rd_path, rd_addr, rd_size);
    if (rd_rc < 0) {
        m1_console_set_colors(&con, COL_WHITE, COL_PANIC_BG);
        m1_console_printf(&con, "ERR: NO RAMDISK MACHO!\n");
        m1_console_flush(&con);
        return;
    }
    m1_stage_marker(FB_ADDR, FB_STRIDE, 6u, COL_STAGE6, dcache_clean_range);

    /* Parse & unpack Mach-O segments into [0x30000000, 0x50000000) */
    m2_macho_info_t minfo;
    int mrc = m2_macho_load_cb((const uint8_t *)(uintptr_t)rd_addr,
                               rd_size,
                               XNU_VIRT_BASE,
                               XNU_PHYS_BASE,
                               XNU_PHYS_LIMIT,
                               (uint8_t *)0,
                               &minfo,
                               m3a_progress_cb,
                               &con);
    m1_console_printf(&con, "MACHO rc=%d seg=%u\n", mrc, minfo.seg_count);
    if (mrc != 0) {
        m1_console_set_colors(&con, COL_WHITE, COL_PANIC_BG);
        m1_console_printf(&con, "ERR: MACHO LOAD FAIL (%d)\n", mrc);
        m1_console_flush(&con);
        return;
    }
    m1_console_printf(&con, "VA=%08X..%08X\n", minfo.min_va, minfo.max_va);
    m1_console_printf(&con, "ENT VA=%08X PA=%08X\n", minfo.entry_va, minfo.entry_pa);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 7u, COL_STAGE7, dcache_clean_range);
#if M3A_JUMP
    ((volatile uint32_t *)(uintptr_t)BC_ADDR)[BC_OFF_STAGE >> 2] = 2u;
#endif

    uint32_t match_cnt = 0u;
    uint32_t shown_segs = (minfo.seg_count < M2_MAX_SEGS) ? minfo.seg_count : M2_MAX_SEGS;
    int crc_ok = 1;
    for (uint32_t i = 0u; i < shown_segs; i++) {
        const m2_seg_info_t *s = &minfo.segs[i];
        const char *verdict = "INFO";
        uint32_t exp_crc = 0u;
        int has_exp = 0;
#ifdef M3A_USE_EXPECTED
        if (i < M3A_EXP_SEG_COUNT &&
            m1_strcmp(s->name, m3a_expected_segs[i].name) == 0 &&
            s->vmaddr == m3a_expected_segs[i].vmaddr &&
            s->filesize == m3a_expected_segs[i].filesize) {
            exp_crc = m3a_expected_segs[i].crc32;
            has_exp = 1;
            if (s->crc32 == exp_crc) {
                verdict = "MATCH";
                match_cnt++;
            } else {
                verdict = "BAD";
                crc_ok = 0;
            }
        } else {
            verdict = "BAD";
            crc_ok = 0;
        }
#endif
        m1_console_set_colors(&con, COL_FG, COL_BG);
        m1_console_printf(&con, "%s %08X->%08X\n", s->name, s->vmaddr, s->pa);
        m1_console_set_colors(&con, (has_exp && s->crc32 != exp_crc) ? COL_WARN : COL_OK, COL_BG);
        m1_console_printf(&con, " %X/%X %08X %s\n", s->filesize, s->vmsize, s->crc32, verdict);
        if (has_exp && s->crc32 != exp_crc) {
            m1_console_printf(&con, " EXP=%08X GOT=%08X\n", exp_crc, s->crc32);
        }
        m1_console_flush(&con);
    }
#ifdef M3A_USE_EXPECTED
    if (minfo.seg_count != M3A_EXP_SEG_COUNT || rd_size != M3A_EXP_FILE_SIZE) {
        crc_ok = 0;
    }
    m1_console_set_colors(&con, crc_ok ? COL_OK : COL_WHITE, crc_ok ? COL_BG : COL_PANIC_BG);
    m1_console_printf(&con, "CRC %u/%u %s\n", match_cnt, M3A_EXP_SEG_COUNT, crc_ok ? "PASS" : "FAIL");
#else
    (void)match_cnt;
    m1_console_set_colors(&con, COL_OK, COL_BG);
    m1_console_printf(&con, "CRC %u SEGS COMPUTED\n", shown_segs);
#endif
    if (!crc_ok) {
        m1_console_set_colors(&con, COL_WHITE, COL_PANIC_BG);
        m1_console_printf(&con, "M3a FAIL - HALTING\n");
        m1_console_flush(&con);
        return;
    }

#if !M3A_JUMP
    m1_stage_marker(FB_ADDR, FB_STRIDE, 8u, COL_STAGE8, dcache_clean_range);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 9u, COL_STAGE9, dcache_clean_range);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 10u, COL_STAGE10, dcache_clean_range);
    m1_console_set_colors(&con, COL_OK, COL_BG);
    m1_console_printf(&con, "M3a PASS - NOT JUMPING\n");
    m1_console_flush(&con);
    return;
#else

    /* Serialize Apple DeviceTree right after end_kern_pa */
    uint32_t dt_pa = minfo.end_kern_pa;
    uint32_t dt_len = m2_build_apple_dt((uint8_t *)(uintptr_t)dt_pa, M2_DT_BUF_MAX);
    if (dt_len == 0u || dt_pa + dt_len + 0x10000u > XNU_PHYS_LIMIT) {
        m1_console_set_colors(&con, COL_WHITE, COL_PANIC_BG);
        m1_console_printf(&con, "ERR: APPLE DT BUILD FAIL\n");
        m1_console_flush(&con);
        return;
    }
    uint32_t dt_va = dt_pa - XNU_PHYS_BASE + XNU_VIRT_BASE;
    m1_console_printf(&con, "DT PA=%08X VA=%08X LEN=%u\n", dt_pa, dt_va, dt_len);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 8u, COL_STAGE8, dcache_clean_range);

    /* Construct struct boot_args page-aligned after DT, followed by 16K-aligned topOfKernelData */
    uint32_t ba_pa = align_up(dt_pa + dt_len, 4096u);
    uint32_t top_pa = align_up(ba_pa + (uint32_t)sizeof(m2_boot_args_t), 16384u);
    if (top_pa + M2_BOOT_PAGES_BYTES > XNU_PHYS_LIMIT) {
        m1_console_set_colors(&con, COL_WHITE, COL_PANIC_BG);
        m1_console_printf(&con, "ERR: OUT OF KERN RAM\n");
        m1_console_flush(&con);
        return;
    }
    memset((void *)(uintptr_t)top_pa, 0, M2_BOOT_PAGES_BYTES);

    m2_boot_args_t *ba = (m2_boot_args_t *)(uintptr_t)ba_pa;
    memset(ba, 0, sizeof(*ba));
    ba->Revision = M2_BOOT_ARGS_REVISION2;
    ba->Version = M2_BOOT_ARGS_VERSION2;
    ba->virtBase = XNU_VIRT_BASE;
    ba->physBase = XNU_PHYS_BASE;
    ba->memSize = XNU_MEM_SIZE;
    ba->topOfKernelData = top_pa;
#ifdef M3B4_SPLIT_VIDEO
    ba->Video.v_baseAddr = FB_ADDR + 560u * FB_STRIDE; /* 0x57F2C500: rows 560..959 for XNU video_console */
    ba->Video.v_display = 1u;
    ba->Video.v_rowBytes = FB_STRIDE;
    ba->Video.v_width = FB_WIDTH;
    ba->Video.v_height = 400u;
    ba->Video.v_depth = 32u;
#else
    ba->Video.v_baseAddr = FB_ADDR;
    ba->Video.v_display = 1u;
    ba->Video.v_rowBytes = FB_STRIDE;
    ba->Video.v_width = FB_WIDTH;
    ba->Video.v_height = FB_HEIGHT;
    ba->Video.v_depth = 32u;
#endif
    ba->machineType = info->r1;
    ba->deviceTreeP = dt_va;  /* VIRTUAL address for PE_init_platform -> DTInit */
    ba->deviceTreeLength = dt_len;
#ifdef M3B_SERIAL_ZERO
    copy_cstr(ba->CommandLine, "debug=0x14e serial=0 -v rd=md0", M2_BOOT_LINE_LENGTH);
#else
    copy_cstr(ba->CommandLine, "debug=0x14e serial=3 -v rd=md0", M2_BOOT_LINE_LENGTH);
#endif
    ba->bootFlags = 0u;
    ba->memSizeActual = XNU_MEM_SIZE;

    m1_console_printf(&con, "BA=%08X TOP=%08X\n", ba_pa, top_pa);
    m1_stage_marker(FB_ADDR, FB_STRIDE, 9u, COL_STAGE9, dcache_clean_range);
    bc[BC_OFF_STAGE >> 2] = 3u;

    /* Exynos 3475 Watchdog (wdt@101C0000): read safely, only write if ENABLE (bit 5) is set */
    volatile uint32_t *wdt_con    = (volatile uint32_t *)0x101C0000u;
    volatile uint32_t *wdt_dat    = (volatile uint32_t *)0x101C0004u;
    volatile uint32_t *wdt_cnt    = (volatile uint32_t *)0x101C0008u;
    volatile uint32_t *wdt_clrint = (volatile uint32_t *)0x101C000Cu;
    uint32_t wtcon = *wdt_con;
    uint32_t wtdat = *wdt_dat;
    uint32_t wtcnt = *wdt_cnt;
    bc[BC_OFF_WTCON >> 2] = wtcon;
    int wdt_was_on = (wtcon & (1u << 5)) != 0u;
    uint32_t wtcon_after = wtcon;
    if (wdt_was_on) {
        *wdt_con = wtcon & ~((1u << 5) | (1u << 2) | 1u);
        *wdt_clrint = 1u;
        wtcon_after = *wdt_con;
    }
    uint32_t wtcnt_a = *wdt_cnt;
    for (volatile uint32_t wg = 0u; wg < 50000u; wg++) {
        __asm__ volatile("nop");
    }
    uint32_t wtcnt_b = *wdt_cnt;
    (void)wtcnt;
    uint32_t id_pfr1 = 0u, id_isar0 = 0u;
    __asm__ volatile("mrc p15, 0, %0, c0, c1, 1" : "=r"(id_pfr1));
    __asm__ volatile("mrc p15, 0, %0, c0, c2, 0" : "=r"(id_isar0));
    uint32_t cntfrq = 0u;
    uint64_t cntpct_a = 0u, cntpct_b = 0u;
    __asm__ volatile("mrc p15, 0, %0, c14, c0, 0" : "=r"(cntfrq));
    __asm__ volatile("mrrc p15, 0, %Q0, %R0, c14" : "=r"(cntpct_a));
    for (volatile uint32_t tg = 0u; tg < 50000u; tg++) {
        __asm__ volatile("nop");
    }
    __asm__ volatile("mrrc p15, 0, %Q0, %R0, c14" : "=r"(cntpct_b));
    bc[BC_OFF_STAGE >> 2] = 4u;

    /* Clear top area (y=0..763) to pure black and keep 8-line bottom status block (y=764..959) visible */
    volatile uint32_t *fb32 = (volatile uint32_t *)(uintptr_t)FB_ADDR;
    uint32_t top_px = FB_WIDTH * 764u;
    uint32_t bot_px = FB_WIDTH * FB_HEIGHT;
    for (uint32_t px = 0u; px < top_px; px++) {
        fb32[px] = 0xFF000000u;
    }
    for (uint32_t px = top_px; px < bot_px; px++) {
        fb32[px] = 0xFF101820u;
    }

    con.origin_y = 8u;
    con.cur_col = 0u;
    con.cur_y = 8u;
    con.bg = 0xFF000000u;
    con.fg = COL_WHITE;
    m1_console_puts(&con, "JUMP\n");

    con.origin_y = 770u;
    con.cur_col = 0u;
    con.cur_y = 770u;
    con.bg = 0xFF101820u;
    con.fg = COL_ACCENT;
    m1_console_printf(&con, "M3b JUMP -> PA=%08X\n", minfo.entry_pa);
    con.fg = COL_FG;
    m1_console_printf(&con, "BCNT=%u STG=%u WDT=%08X\n", bc_count, 4u, wtcon);
    m1_console_printf(&con, "DAT=%04X CNT=%04X->%04X\n", wtdat & 0xFFFFu, wtcnt_a & 0xFFFFu, wtcnt_b & 0xFFFFu);
    if (wdt_was_on) {
        con.fg = COL_WARN;
        m1_console_printf(&con, "WDT DISABLED->%08X\n", wtcon_after);
    } else {
        con.fg = COL_OK;
        m1_console_printf(&con, "WDT ALREADY OFF (NO WRITE)\n");
    }
    con.fg = COL_FG;
    m1_console_printf(&con, "PFR1=%08X ISAR0=%08X\n", id_pfr1, id_isar0);
    m1_console_printf(&con, "FQ=%X T=%08X->%08X\n", cntfrq, (uint32_t)cntpct_a, (uint32_t)cntpct_b);
    con.fg = COL_MUTED;
    m1_console_printf(&con, "PAUSE ~3s BEFORE JUMP...\n");
    dcache_clean_range(FB_ADDR, FB_ADDR + FB_SIZE);

    /* Calibrated conservative ~3s spin loop so status block is readable before jump */
    for (volatile uint32_t spin = 0u; spin < M3B_PAUSE_ITERS; spin++) {
        __asm__ volatile("nop");
    }

    con.fg = COL_WHITE;
    m1_console_printf(&con, "JUMPING NOW\n");
    dcache_clean_range(FB_ADDR, FB_ADDR + FB_SIZE);

    bc[BC_OFF_STAGE >> 2] = 5u;

    /* Clean+invalidate caches (clearing SCTLR.C first), disable MMU/caches, jump to kernel */
    uint32_t off_sctlr = m2_disable_mmu_and_caches();
    (void)off_sctlr;

    m2_jump_kernel(ba_pa, minfo.entry_pa);
#endif
}
