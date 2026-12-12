#ifndef M1_CONSOLE_H
#define M1_CONSOLE_H

#include <stddef.h>
#include <stdint.h>

typedef void (*m1_serial_putc_fn)(char c);
typedef void (*m1_cache_clean_fn)(uint32_t start, uint32_t end);

typedef struct {
    uint32_t fb_addr;
    uint32_t width;
    uint32_t height;
    uint32_t stride;
    uint32_t origin_x;
    uint32_t origin_y;
    uint32_t cols;
    uint32_t rows;
    uint32_t cur_col;
    uint32_t cur_y;
    uint32_t fg;
    uint32_t bg;
    uint32_t scale;
    uint32_t line_h;
    m1_serial_putc_fn serial_putc;
    m1_cache_clean_fn cache_clean;
} m1_console_t;

void m1_console_init(m1_console_t *con,
                     uint32_t fb_addr,
                     uint32_t width,
                     uint32_t height,
                     uint32_t stride,
                     m1_serial_putc_fn serial_putc,
                     m1_cache_clean_fn cache_clean);

void m1_console_clear(m1_console_t *con, uint32_t bg_color);
void m1_console_draw_test_pattern(m1_console_t *con);
void m1_stage_marker(uint32_t fb_addr, uint32_t stride, uint32_t stage_1_to_10, uint32_t color, m1_cache_clean_fn clean_fn);
void m1_console_set_colors(m1_console_t *con, uint32_t fg, uint32_t bg);
void m1_console_set_scale(m1_console_t *con, uint32_t scale, uint32_t line_h);
void m1_console_putc(m1_console_t *con, char c);
void m1_console_puts(m1_console_t *con, const char *s);
void m1_console_printf(m1_console_t *con, const char *fmt, ...);
void m1_console_flush(m1_console_t *con);

#endif /* M1_CONSOLE_H */
