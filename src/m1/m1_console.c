#include "m1_console.h"
#include "m1_config.h"
#include "m1_fmt.h"

/* Compact 8x8 ASCII bitmap font (MSB = leftmost pixel, row 0 = top) */
static uint64_t glyph_8x8(char ch)
{
    switch ((unsigned char)ch) {
    case ' ': return 0x0000000000000000ULL;
    case '!': return 0x1818181818001800ULL;
    case '"': return 0x6666240000000000ULL;
    case '#': return 0x6C6CFE6CFE6C6C00ULL;
    case '$': return 0x183E603C067C1800ULL;
    case '%': return 0x0066AC1830660000ULL;
    case '&': return 0x386C3876DC6C7600ULL;
    case '\'': return 0x1818300000000000ULL;
    case '(': return 0x0C18303030180C00ULL;
    case ')': return 0x30180C0C0C183000ULL;
    case '*': return 0x00663CFF3C660000ULL;
    case '+': return 0x0018187E18180000ULL;
    case ',': return 0x0000000000181830ULL;
    case '-': return 0x0000007E00000000ULL;
    case '.': return 0x0000000000181800ULL;
    case '/': return 0x060C183060C08000ULL;
    case '0': return 0x3C666E7666663C00ULL;
    case '1': return 0x1838181818187E00ULL;
    case '2': return 0x3C66061C30607E00ULL;
    case '3': return 0x3C66061C06663C00ULL;
    case '4': return 0x0C1C3C6C7E0C0C00ULL;
    case '5': return 0x7E607C0606663C00ULL;
    case '6': return 0x3C607C6666663C00ULL;
    case '7': return 0x7E060C1830303000ULL;
    case '8': return 0x3C66663C66663C00ULL;
    case '9': return 0x3C66663E060C3800ULL;
    case ':': return 0x0018180018180000ULL;
    case ';': return 0x0018180018183000ULL;
    case '<': return 0x0C18306030180C00ULL;
    case '=': return 0x00007E007E000000ULL;
    case '>': return 0x30180C060C183000ULL;
    case '?': return 0x3C66061C18001800ULL;
    case '@': return 0x3C666E6E60623C00ULL;
    case 'A': return 0x183C667E66666600ULL;
    case 'B': return 0x7C66667C66667C00ULL;
    case 'C': return 0x3C66606060663C00ULL;
    case 'D': return 0x786C6666666C7800ULL;
    case 'E': return 0x7E60607860607E00ULL;
    case 'F': return 0x7E60607860606000ULL;
    case 'G': return 0x3C66606E66663E00ULL;
    case 'H': return 0x6666667E66666600ULL;
    case 'I': return 0x3C18181818183C00ULL;
    case 'J': return 0x1E0C0C0C6C6C3800ULL;
    case 'K': return 0x666C7870786C6600ULL;
    case 'L': return 0x6060606060607E00ULL;
    case 'M': return 0x63777F6B63636300ULL;
    case 'N': return 0x66767E7E6E666600ULL;
    case 'O': return 0x3C66666666663C00ULL;
    case 'P': return 0x7C66667C60606000ULL;
    case 'Q': return 0x3C6666666A6C3600ULL;
    case 'R': return 0x7C66667C786C6600ULL;
    case 'S': return 0x3C66603C06663C00ULL;
    case 'T': return 0x7E18181818181800ULL;
    case 'U': return 0x6666666666663C00ULL;
    case 'V': return 0x66666666663C1800ULL;
    case 'W': return 0x6363636B7F776300ULL;
    case 'X': return 0x66663C183C666600ULL;
    case 'Y': return 0x6666663C18181800ULL;
    case 'Z': return 0x7E060C1830607E00ULL;
    case '[': return 0x3C30303030303C00ULL;
    case '\\': return 0xC06030180C060200ULL;
    case ']': return 0x3C0C0C0C0C0C3C00ULL;
    case '^': return 0x183C660000000000ULL;
    case '_': return 0x000000000000FE00ULL;
    case '`': return 0x30180C0000000000ULL;
    case 'a': return 0x00003C063E663E00ULL;
    case 'b': return 0x60607C6666667C00ULL;
    case 'c': return 0x00003C6060603C00ULL;
    case 'd': return 0x06063E6666663E00ULL;
    case 'e': return 0x00003C667E603C00ULL;
    case 'f': return 0x1C307C3030303000ULL;
    case 'g': return 0x00003E66663E063CULL;
    case 'h': return 0x60607C6666666600ULL;
    case 'i': return 0x1800381818183C00ULL;
    case 'j': return 0x0C001C0C0C0C6C38ULL;
    case 'k': return 0x6060666C786C6600ULL;
    case 'l': return 0x3818181818183C00ULL;
    case 'm': return 0x0000667F7F6B6300ULL;
    case 'n': return 0x00007C6666666600ULL;
    case 'o': return 0x00003C6666663C00ULL;
    case 'p': return 0x00007C66667C6060ULL;
    case 'q': return 0x00003E66663E0606ULL;
    case 'r': return 0x00007C6660606000ULL;
    case 's': return 0x00003E603C067C00ULL;
    case 't': return 0x30307C3030301C00ULL;
    case 'u': return 0x0000666666663E00ULL;
    case 'v': return 0x00006666663C1800ULL;
    case 'w': return 0x0000636B7F3E3600ULL;
    case 'x': return 0x0000663C183C6600ULL;
    case 'y': return 0x00006666663E063CULL;
    case 'z': return 0x00007E0C18307E00ULL;
    case '{': return 0x0E18187018180E00ULL;
    case '|': return 0x1818181818181800ULL;
    case '}': return 0x7018180E18187000ULL;
    case '~': return 0x76DC000000000000ULL;
    default: return 0x7E42424242427E00ULL;
    }
}

static inline volatile uint32_t *fb_row_ptr(const m1_console_t *con, uint32_t y)
{
    return (volatile uint32_t *)(uintptr_t)(con->fb_addr + y * con->stride);
}

static void fill_rect(const m1_console_t *con, uint32_t x0, uint32_t y0, uint32_t w, uint32_t h, uint32_t color)
{
    if (!con->fb_addr) return;
    uint32_t x1 = (x0 + w <= con->width) ? (x0 + w) : con->width;
    uint32_t y1 = (y0 + h <= con->height) ? (y0 + h) : con->height;
    for (uint32_t y = y0; y < y1; y++) {
        volatile uint32_t *row = fb_row_ptr(con, y);
        for (uint32_t x = x0; x < x1; x++) {
            row[x] = color;
        }
    }
}

static void draw_glyph(const m1_console_t *con, uint32_t px, uint32_t py, char ch, uint32_t fg, uint32_t bg)
{
    if (!con->fb_addr) return;
    uint64_t g = glyph_8x8(ch);
    uint32_t s = con->scale;
    for (uint32_t r = 0; r < 8u; r++) {
        uint8_t bits = (uint8_t)((g >> ((7u - r) * 8u)) & 0xFFu);
        for (uint32_t c = 0; c < 8u; c++) {
            uint32_t col = (bits & (0x80u >> c)) ? fg : bg;
            if (!bits && col == COL_BG) {
                /* Preserve background or grid cleanly only when non-black; overwrite char cell cleanly */
            }
            fill_rect(con, px + c * s, py + r * s, s, s, col);
        }
    }
}

void m1_console_init(m1_console_t *con,
                     uint32_t fb_addr,
                     uint32_t width,
                     uint32_t height,
                     uint32_t stride,
                     m1_serial_putc_fn serial_putc,
                     m1_cache_clean_fn cache_clean)
{
    con->fb_addr = fb_addr;
    con->width = width;
    con->height = height;
    con->stride = stride;
    con->scale = 2u;
    con->line_h = 18u;
    con->origin_x = 8u;
    con->origin_y = 26u;
    con->cols = (width > 24u) ? ((width - 24u) / (8u * con->scale)) : 1u;
    con->rows = (height > 32u) ? ((height - 32u) / con->line_h) : 1u;
    con->cur_col = 0u;
    con->cur_y = con->origin_y;
    con->fg = COL_FG;
    con->bg = COL_BG;
    con->serial_putc = serial_putc;
    con->cache_clean = cache_clean;
}

void m1_console_clear(m1_console_t *con, uint32_t bg_color)
{
    con->bg = bg_color;
    /* Clear body below the top 24-pixel Stage Marker bar so markers 1..4 stay intact */
    if (con->height > 26u && con->width > 16u) {
        fill_rect(con, 4u, 24u, con->width - 16u, con->height - 26u, bg_color);
    } else {
        fill_rect(con, 0u, 0u, con->width, con->height, bg_color);
    }
    con->cur_col = 0u;
    con->cur_y = con->origin_y;
}

void m1_console_draw_test_pattern(m1_console_t *con)
{
    if (!con->fb_addr) return;
    /* Wipe stale splash below top marker bar (markers live in x=6..190, y=4..19) */
    if (con->width > 192u) {
        fill_rect(con, 192u, 2u, con->width - 194u, 20u, COL_BG);
    }
    if (con->height > 24u) {
        fill_rect(con, 2u, 22u, con->width - 4u, con->height - 24u, COL_BG);
    }
    /* Subtle orthogonal grid (every 64 px) so any skew/stride error is obvious */
    for (uint32_t gx = 64u; gx + 12u < con->width; gx += 64u) {
        fill_rect(con, gx, 24u, 1u, con->height - 26u, COL_GRID);
    }
    for (uint32_t gy = 64u; gy + 2u < con->height; gy += 64u) {
        fill_rect(con, 2u, gy, con->width - 14u, 1u, COL_GRID);
    }
    /* 2px crisp white outer border proving width=540, height=960, stride=2160 */
    fill_rect(con, 0u, 0u, con->width, 2u, COL_WHITE);
    fill_rect(con, 0u, con->height - 2u, con->width, 2u, COL_WHITE);
    fill_rect(con, 0u, 0u, 2u, con->height, COL_WHITE);
    fill_rect(con, con->width - 2u, 0u, 2u, con->height, COL_WHITE);
    /* Right-edge 3px vertical cyan stripe + 32px white ruler ticks */
    if (con->width > 12u) {
        fill_rect(con, con->width - 10u, 2u, 3u, con->height - 4u, COL_ACCENT);
        for (uint32_t ry = 32u; ry + 2u < con->height; ry += 32u) {
            fill_rect(con, con->width - 7u, ry, 5u, 2u, COL_WHITE);
        }
    }
    if (con->cache_clean) {
        con->cache_clean(con->fb_addr, con->fb_addr + con->height * con->stride);
    }
}

void m1_stage_marker(uint32_t fb_addr, uint32_t stride, uint32_t stage_1_to_10, uint32_t color, m1_cache_clean_fn clean_fn)
{
    if (!fb_addr || stage_1_to_10 < 1u || stage_1_to_10 > 10u) return;
    uint32_t x0 = 6u + (stage_1_to_10 - 1u) * 20u;
    uint32_t y0 = 4u;
    for (uint32_t y = y0; y < y0 + 16u; y++) {
        volatile uint32_t *row = (volatile uint32_t *)(uintptr_t)(fb_addr + y * stride);
        for (uint32_t x = x0; x < x0 + 16u; x++) {
            row[x] = color;
        }
    }
    if (clean_fn) {
        clean_fn(fb_addr + y0 * stride, fb_addr + (y0 + 16u) * stride);
    }
}

void m1_console_set_colors(m1_console_t *con, uint32_t fg, uint32_t bg)
{
    con->fg = fg;
    con->bg = bg;
}

void m1_console_set_scale(m1_console_t *con, uint32_t scale, uint32_t line_h)
{
    if (scale == 0u) scale = 1u;
    if (line_h < 8u * scale) line_h = 8u * scale;
    con->scale = scale;
    con->line_h = line_h;
    con->cols = (con->width > 24u) ? ((con->width - 24u) / (8u * con->scale)) : 1u;
    con->rows = (con->height > 32u) ? ((con->height - 32u) / con->line_h) : 1u;
    if (con->cur_col >= con->cols) con->cur_col = 0u;
}

static void scroll_up_px(m1_console_t *con, uint32_t step)
{
    uint32_t max_y = (con->height > 4u) ? (con->height - 4u) : con->height;
    if (!con->fb_addr || max_y <= con->origin_y + step) {
        con->cur_y = con->origin_y;
        return;
    }
    uint32_t text_w = (con->width > 24u) ? (con->width - 24u) : 8u;

    for (uint32_t y = con->origin_y; y + step < max_y; y++) {
        volatile uint32_t *dst = fb_row_ptr(con, y);
        volatile uint32_t *src = fb_row_ptr(con, y + step);
        for (uint32_t x = con->origin_x; x < con->origin_x + text_w; x++) {
            dst[x] = src[x];
        }
    }
    fill_rect(con, con->origin_x, max_y - step, text_w, step, con->bg);
    if (con->cur_y >= con->origin_y + step) {
        con->cur_y -= step;
    } else {
        con->cur_y = con->origin_y;
    }
}

static void newline(m1_console_t *con)
{
    uint32_t max_y = (con->height > 4u) ? (con->height - 4u) : con->height;
    con->cur_col = 0u;
    con->cur_y += con->line_h;
    while (con->cur_y + con->line_h > max_y) {
        scroll_up_px(con, con->line_h);
    }
}

void m1_console_putc(m1_console_t *con, char c)
{
    if (con->serial_putc) {
        if (c == '\n') con->serial_putc('\r');
        con->serial_putc(c);
    }
    if (c == '\r') {
        con->cur_col = 0u;
        return;
    }
    if (c == '\n') {
        newline(con);
        return;
    }
    if (con->cur_col >= con->cols) {
        newline(con);
    }
    uint32_t px = con->origin_x + con->cur_col * 8u * con->scale;
    uint32_t py = con->cur_y;
    draw_glyph(con, px, py, c, con->fg, con->bg);
    con->cur_col++;
}

void m1_console_puts(m1_console_t *con, const char *s)
{
    if (!s) return;
    while (*s) {
        m1_console_putc(con, *s++);
    }
}

void m1_console_printf(m1_console_t *con, const char *fmt, ...)
{
    char buf[384];
    va_list ap;
    va_start(ap, fmt);
    m1_vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    m1_console_puts(con, buf);
}

void m1_console_flush(m1_console_t *con)
{
    if (con->cache_clean && con->fb_addr) {
        con->cache_clean(con->fb_addr, con->fb_addr + con->height * con->stride);
    }
}
