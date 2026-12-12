/*
 * Milestone 0: Bare-metal framebuffer + UART2 sanity check for SM-J200G
 * Strictly position-independent: zero .rodata pointers, zero global state,
 * zero GOT relocations needed.
 */
#include <stdint.h>

#define FB_ADDR       0x57e05000u
#define FB_WIDTH      540u
#define FB_HEIGHT     960u
#define FB_STRIDE     2176u
#define FB_SIZE       (FB_HEIGHT * FB_STRIDE)

#define UART2_BASE    0x13820000u
#define UART2_UTRSTAT (*(volatile uint32_t *)(UART2_BASE + 0x10u))
#define UART2_UTXH    (*(volatile uint32_t *)(UART2_BASE + 0x20u))
#define UART_TX_EMPTY (1u << 2)
#define UART_WAIT_MAX 100000u

/* Little-endian 32-bit words producing explicit memory byte sequences:
 *   TOP_COLOR   : [FF, 00, 00, FF] -> 0xFF0000FF
 *   MID_COLOR   : [00, FF, 00, FF] -> 0xFF00FF00
 *   BOT_COLOR   : [00, 00, FF, FF] -> 0xFFFF0000
 *   WHITE_COLOR : [FF, FF, FF, FF] -> 0xFFFFFFFF
 *   BLACK_COLOR : [00, 00, 00, 00] -> 0x00000000
 */
#define TOP_COLOR     0xFF0000FFu
#define MID_COLOR     0xFF00FF00u
#define BOT_COLOR     0xFFFF0000u
#define WHITE_COLOR   0xFFFFFFFFu
#define BLACK_COLOR   0x00000000u

typedef struct {
    uint32_t pc;
    uint32_t sp;
    uint32_t r0;
    uint32_t r1;
    uint32_t r2;
    uint32_t cpsr;
    uint32_t sctlr;
    uint32_t midr;
    uint32_t mpidr;
    uint32_t pad;
} boot_info_t;

extern void dcache_clean_range(uint32_t start, uint32_t end);

/* Minimal 8x8 bitmap glyph lookup (compiled with -fno-jump-tables) */
static uint64_t get_glyph(char ch)
{
    if (ch == '0') return 0x3C666E7666663C00ULL;
    if (ch == '1') return 0x1838181818187E00ULL;
    if (ch == '2') return 0x3C66061C30607E00ULL;
    if (ch == '3') return 0x3C66061C06663C00ULL;
    if (ch == '4') return 0x0C1C3C6C7E0C0C00ULL;
    if (ch == '5') return 0x7E607C0606663C00ULL;
    if (ch == '6') return 0x3C607C6666663C00ULL;
    if (ch == '7') return 0x7E060C1830303000ULL;
    if (ch == '8') return 0x3C66663C66663C00ULL;
    if (ch == '9') return 0x3C66663E060C3800ULL;
    if (ch == 'A') return 0x183C667E66666600ULL;
    if (ch == 'B') return 0x7C66667C66667C00ULL;
    if (ch == 'C') return 0x3C66606060663C00ULL;
    if (ch == 'D') return 0x786C6666666C7800ULL;
    if (ch == 'E') return 0x7E60607860607E00ULL;
    if (ch == 'F') return 0x7E60607860606000ULL;
    if (ch == 'I') return 0x3C18181818183C00ULL;
    if (ch == 'K') return 0x666C7870786C6600ULL;
    if (ch == 'L') return 0x6060606060607E00ULL;
    if (ch == 'M') return 0x63777F6B63636300ULL;
    if (ch == 'O') return 0x3C66666666663C00ULL;
    if (ch == 'P') return 0x7C66667C60606000ULL;
    if (ch == 'R') return 0x7C66667C786C6600ULL;
    if (ch == 'S') return 0x3C66603C06663C00ULL;
    if (ch == 'T') return 0x7E18181818181800ULL;
    if (ch == 'X') return 0x66663C183C666600ULL;
    if (ch == 'x') return 0x0000663C183C6600ULL;
    if (ch == ':') return 0x0018180018180000ULL;
    if (ch == '=') return 0x00007E007E000000ULL;
    if (ch == '[') return 0x3C30303030303C00ULL;
    if (ch == ']') return 0x3C0C0C0C0C0C3C00ULL;
    return 0x0000000000000000ULL;
}

static void fill_rect(uint32_t x0, uint32_t y0, uint32_t w, uint32_t h, uint32_t color)
{
    for (uint32_t y = y0; y < y0 + h; y++) {
        volatile uint32_t *row = (volatile uint32_t *)(FB_ADDR + y * FB_STRIDE);
        for (uint32_t x = x0; x < x0 + w; x++) {
            row[x] = color;
        }
    }
}

static void draw_char_4x(uint32_t px, uint32_t py, char ch, uint32_t fg, uint32_t bg)
{
    uint64_t glyph = get_glyph(ch);
    for (uint32_t r = 0; r < 8; r++) {
        uint8_t bits = (uint8_t)((glyph >> ((7u - r) * 8u)) & 0xFFu);
        for (uint32_t c = 0; c < 8; c++) {
            uint32_t col = (bits & (0x80u >> c)) ? fg : bg;
            fill_rect(px + c * 4u, py + r * 4u, 4u, 4u, col);
        }
    }
}

static void draw_text_4x(uint32_t px, uint32_t py, const char *s)
{
    while (*s) {
        draw_char_4x(px, py, *s, WHITE_COLOR, BLACK_COLOR);
        px += 32u;
        s++;
    }
}

static void draw_hex_row(uint32_t x, uint32_t y, char c0, char c1, char c2, char c3, uint32_t val)
{
    char buf[16];
    buf[0] = c0;
    buf[1] = c1;
    buf[2] = c2;
    buf[3] = c3;
    buf[4] = '=';
    buf[5] = '0';
    buf[6] = 'x';
    for (int i = 0; i < 8; i++) {
        uint32_t nib = (val >> ((7 - i) * 4)) & 0xFu;
        buf[7 + i] = (char)(nib < 10u ? ('0' + nib) : ('A' + nib - 10u));
    }
    buf[15] = '\0';
    draw_text_4x(x, y, buf);
}

static void uart2_putc_bounded(char c)
{
    for (uint32_t i = 0; i < UART_WAIT_MAX; i++) {
        if (UART2_UTRSTAT & UART_TX_EMPTY) {
            break;
        }
    }
    UART2_UTXH = (uint32_t)(uint8_t)c;
}

void hello_main(const boot_info_t *info)
{
    /* 1. DRAW FIRST: Three large color bands (top, middle, bottom) + 4px white border */
    fill_rect(0u, 0u,   FB_WIDTH, 320u, TOP_COLOR);
    fill_rect(0u, 320u, FB_WIDTH, 320u, MID_COLOR);
    fill_rect(0u, 640u, FB_WIDTH, 320u, BOT_COLOR);

    /* 4-pixel white border on all 4 edges to verify width=540, height=960, stride=2176 */
    fill_rect(0u, 0u, FB_WIDTH, 4u, WHITE_COLOR);
    fill_rect(0u, FB_HEIGHT - 4u, FB_WIDTH, 4u, WHITE_COLOR);
    fill_rect(0u, 0u, 4u, FB_HEIGHT, WHITE_COLOR);
    fill_rect(FB_WIDTH - 4u, 0u, 4u, FB_HEIGHT, WHITE_COLOR);

    /* Dark backdrop box for 11 lines of 4x (32x32) text */
    fill_rect(12u, 224u, 516u, 468u, BLACK_COLOR);

    /* Safely inspect [R2] only if aligned and inside physical RAM 0x20000000..0x5F500000 */
    uint32_t r2_word = 0u;
    uint32_t dtb_ok = 0u;
    if ((info->r2 & 3u) == 0u && info->r2 >= 0x20000000u && info->r2 < 0x5F500000u) {
        r2_word = *(volatile uint32_t *)info->r2;
        if (r2_word == 0xEDFE0DD0u) {
            dtb_ok = 1u;
        }
    }

    uint32_t y = 240u;
    const uint32_t step_y = 40u;
    const uint32_t x = 30u;

    draw_hex_row(x, y, 'P','C',' ',' ', info->pc);    y += step_y;
    draw_hex_row(x, y, 'S','P',' ',' ', info->sp);    y += step_y;
    draw_hex_row(x, y, 'R','0',' ',' ', info->r0);    y += step_y;
    draw_hex_row(x, y, 'R','1',' ',' ', info->r1);    y += step_y;
    draw_hex_row(x, y, 'R','2',' ',' ', info->r2);    y += step_y;
    draw_hex_row(x, y, 'C','P','S','R', info->cpsr);  y += step_y;
    draw_hex_row(x, y, 'S','C','T','L', info->sctlr); y += step_y;
    draw_hex_row(x, y, 'M','I','D','R', info->midr);  y += step_y;
    draw_hex_row(x, y, 'M','P','I','D', info->mpidr); y += step_y;
    draw_hex_row(x, y, '[','R','2',']', r2_word);     y += step_y;

    char dtb_msg[9];
    dtb_msg[0] = 'D'; dtb_msg[1] = 'T'; dtb_msg[2] = 'B'; dtb_msg[3] = ' ';
    dtb_msg[4] = ':';
    if (dtb_ok) {
        dtb_msg[5] = 'O'; dtb_msg[6] = 'K'; dtb_msg[7] = '\0';
    } else {
        dtb_msg[5] = 'B'; dtb_msg[6] = 'A'; dtb_msg[7] = 'D'; dtb_msg[8] = '\0';
    }
    draw_text_4x(x, y, dtb_msg);

    /* Clean framebuffer range to PoC if D-cache (SCTLR.C = bit 2) is enabled */
    if (info->sctlr & (1u << 2)) {
        dcache_clean_range(FB_ADDR, FB_ADDR + FB_SIZE);
    }

    /* 2. UART SECOND: "HELLO J2\r\n" with bounded wait */
    uart2_putc_bounded('H');
    uart2_putc_bounded('E');
    uart2_putc_bounded('L');
    uart2_putc_bounded('L');
    uart2_putc_bounded('O');
    uart2_putc_bounded(' ');
    uart2_putc_bounded('J');
    uart2_putc_bounded('2');
    uart2_putc_bounded('\r');
    uart2_putc_bounded('\n');
}
