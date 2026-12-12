#include "m1_config.h"
#include "m1_console.h"
#include "m1_fdt.h"
#include "m1_mmu.h"
#include "m1_types.h"

/* QEMU virt PL011 UART0 at 0x09000000 */
#define PL011_DR (*(volatile uint32_t *)0x09000000u)
#define PL011_FR (*(volatile uint32_t *)0x09000018u)

static uint32_t fake_fb[540u * 960u];

static void qemu_putc(char c)
{
    while (PL011_FR & (1u << 5)) {}
    PL011_DR = (uint32_t)(uint8_t)c;
}

static void qemu_poweroff(void)
{
    /* QEMU virt PSCI SYSTEM_OFF via HVC/SMC? Or Angel semihosting SYS_EXIT! */
    __asm__ volatile("mov r0, #0x18; ldr r1, =0x20026; svc #0x123456" ::: "r0", "r1");
}

void qemu_panic(const m1_panic_frame_t *f)
{
    m1_console_t con;
    m1_console_init(&con, (uint32_t)(uintptr_t)fake_fb, 540u, 960u, 2160u, qemu_putc, 0);
    m1_console_printf(&con, "QEMU_PANIC EXC=%u LR=%08X DFSR=%08X DFAR=%08X\n",
                      f->exc_type, f->lr, f->dfsr, f->dfar);
    m1_console_printf(&con, "QEMU_PANIC R0=%08X R1=%08X R2=%08X\n", f->r[0], f->r[1], f->r[2]);
    /* Stop QEMU cleanly via semihosting */
    qemu_poweroff();
}

void qemu_main(void)
{
    m1_console_t con;
    uint32_t fb = (uint32_t)(uintptr_t)fake_fb;
    m1_console_init(&con, fb, 540u, 960u, 2160u, qemu_putc, 0);

    /* Stage Markers 1..3 + GOT self-check simulation */
    int got_ok = m1_got_entry_valid(0x20008280u, 0x20008000u, 0x9000u) &&
                 !m1_got_entry_valid(0x00000280u, 0x20008000u, 0x9000u) &&
                 !m1_got_entry_valid(0x20012000u, 0x20008000u, 0x9000u);
    m1_stage_marker(fb, 2160u, 1u, COL_STAGE1, 0);
    m1_stage_marker(fb, 2160u, 2u, COL_STAGE2, 0);
    m1_stage_marker(fb, 2160u, 3u, COL_STAGE3, 0);

    /* Stage 4: test pattern */
    m1_console_draw_test_pattern(&con);
    m1_stage_marker(fb, 2160u, 4u, COL_STAGE4, 0);

    /* Stage 5: console clear preserves stage markers 1..4 */
    m1_console_clear(&con, COL_BG);
    m1_stage_marker(fb, 2160u, 5u, COL_STAGE5, 0);

    m1_console_printf(&con, "QEMU_M1 CONSOLE OK STRIDE=%u GOT_CHK=%d\n", con.stride, got_ok);
    /* Exercise scrolling past 51 rows cleanly */
    for (int i = 0; i < 60; i++) {
        m1_console_printf(&con, "SCROLL_LINE %02d\n", i);
    }
    m1_stage_marker(fb, 2160u, 9u, COL_STAGE9, 0);
    /* Verify border, cyan stripe, AND stage markers 1, 5, 9 stayed intact after scrolling */
    uint32_t m1_ok = (fake_fb[4u * 540u + 6u] == COL_STAGE1 &&
                      fake_fb[4u * 540u + 86u] == COL_STAGE5 &&
                      fake_fb[4u * 540u + 166u] == COL_STAGE9);
    uint32_t border_ok = (fake_fb[0] == COL_WHITE && fake_fb[539] == COL_WHITE &&
                          fake_fb[10u * 540u + 530u] == COL_ACCENT && m1_ok && got_ok) ? 1u : 0u;
    m1_console_printf(&con, "QEMU_BORDER_AND_MARKERS_OK=%u\n", border_ok);

    /* Deliberately trigger UNDEF to prove VBAR panic vector fires in Cortex-A7 QEMU */
    __asm__ volatile(".word 0xe7f000f0");
}
