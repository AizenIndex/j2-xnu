#include "m2_apple_dt.h"

typedef struct {
    uint8_t *buf;
    uint32_t cap;
    uint32_t pos;
    int      err;
} dt_w_t;

static void w_u32(dt_w_t *w, uint32_t v)
{
    if (w->err || w->pos + 4u > w->cap) {
        w->err = 1;
        return;
    }
    w->buf[w->pos + 0u] = (uint8_t)(v & 0xFFu);
    w->buf[w->pos + 1u] = (uint8_t)((v >> 8) & 0xFFu);
    w->buf[w->pos + 2u] = (uint8_t)((v >> 16) & 0xFFu);
    w->buf[w->pos + 3u] = (uint8_t)((v >> 24) & 0xFFu);
    w->pos += 4u;
}

static void w_prop(dt_w_t *w, const char *name, const void *val, uint32_t len)
{
    uint32_t padded = (len + 3u) & ~3u;
    if (w->err || w->pos + 36u + padded > w->cap) {
        w->err = 1;
        return;
    }
    for (uint32_t i = 0; i < 32u; i++) {
        w->buf[w->pos + i] = 0u;
    }
    for (uint32_t i = 0; i < 31u && name[i] != '\0'; i++) {
        w->buf[w->pos + i] = (uint8_t)name[i];
    }
    w->pos += 32u;
    w_u32(w, len);

    const uint8_t *src = (const uint8_t *)val;
    for (uint32_t i = 0; i < len; i++) {
        w->buf[w->pos + i] = src[i];
    }
    for (uint32_t i = len; i < padded; i++) {
        w->buf[w->pos + i] = 0u;
    }
    w->pos += padded;
}

static uint32_t cstr_len1(const char *s)
{
    uint32_t n = 0;
    while (s[n] != '\0') n++;
    return n + 1u;
}

static void w_prop_str(dt_w_t *w, const char *name, const char *val)
{
    w_prop(w, name, val, cstr_len1(val));
}

static void w_prop_u32(dt_w_t *w, const char *name, uint32_t v)
{
    uint8_t le[4];
    le[0] = (uint8_t)(v & 0xFFu);
    le[1] = (uint8_t)((v >> 8) & 0xFFu);
    le[2] = (uint8_t)((v >> 16) & 0xFFu);
    le[3] = (uint8_t)((v >> 24) & 0xFFu);
    w_prop(w, name, le, 4u);
}

static void w_prop_u32_arr(dt_w_t *w, const char *name, const uint32_t *vals, uint32_t count)
{
    uint32_t len = count * 4u;
    if (w->err || w->pos + 36u + len > w->cap) {
        w->err = 1;
        return;
    }
    for (uint32_t i = 0; i < 32u; i++) {
        w->buf[w->pos + i] = 0u;
    }
    for (uint32_t i = 0; i < 31u && name[i] != '\0'; i++) {
        w->buf[w->pos + i] = (uint8_t)name[i];
    }
    w->pos += 32u;
    w_u32(w, len);
    for (uint32_t i = 0; i < count; i++) {
        w_u32(w, vals[i]);
    }
}

static void w_node(dt_w_t *w, uint32_t nprops, uint32_t nchildren)
{
    w_u32(w, nprops);
    w_u32(w, nchildren);
}

uint32_t m2_build_apple_dt(uint8_t *buf, uint32_t buf_cap)
{
    if (!buf || buf_cap < 128u) return 0u;
    dt_w_t w = { buf, buf_cap, 0u, 0 };

    /* Root "/" */
    static const char compat[] = "N41AP\0iPhone5,1\0ARM,Exynos3475";
    w_node(&w, 4u, 4u);
    w_prop_str(&w, "name", "device-tree");
    w_prop_str(&w, "model", "iPhone5,1");
    w_prop_str(&w, "target-type", "N41AP");
    w_prop(&w, "compatible", compat, (uint32_t)sizeof(compat));

    /* Child 1: "/chosen" (with "/chosen/memory-map") */
    /* TEST-ONLY: fixed non-secret 64-byte seed for early XNU bring-up (never use in production) */
    static const uint8_t test_random_seed[64] = {
        0x54,0x45,0x53,0x54,0x5F,0x4F,0x4E,0x4C,0x59,0x5F,0x53,0x45,0x45,0x44,0x5F,0x30,
        0x31,0x32,0x33,0x34,0x35,0x36,0x37,0x38,0x39,0x41,0x42,0x43,0x44,0x45,0x46,0x30,
        0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1A,0x1B,0x1C,0x1D,0x1E,0x1F,
        0x20,0x21,0x22,0x23,0x24,0x25,0x26,0x27,0x28,0x29,0x2A,0x2B,0x2C,0x2D,0x2E,0x2F
    };
    w_node(&w, 4u, 1u);
    w_prop_str(&w, "name", "chosen");
    w_prop_u32(&w, "debug-enabled", 1u);
    w_prop_str(&w, "firmware-version", "S-Boot_J200G");
    w_prop(&w, "random-seed", test_random_seed, 64u);

    w_node(&w, 1u, 0u);
    w_prop_str(&w, "name", "memory-map");

    /* Child 2: "/cpus" -> "/cpus/cpu0" */
    w_node(&w, 1u, 1u);
    w_prop_str(&w, "name", "cpus");

    w_node(&w, 10u, 0u);
    w_prop_str(&w, "name", "cpu0");
    w_prop_str(&w, "state", "running");
    w_prop_u32(&w, "cpu-id", 0u);
    w_prop_u32(&w, "reg", 0u);
    w_prop_u32(&w, "timebase-frequency", 24000000u);
    w_prop_u32(&w, "clock-frequency", 1300000000u);
    w_prop_u32(&w, "bus-frequency", 100000000u);
    w_prop_u32(&w, "memory-frequency", 400000000u);
    w_prop_u32(&w, "peripheral-frequency", 100000000u);
    w_prop_u32(&w, "fixed-frequency", 24000000u);

    /* Child 3: "/defaults" (required by osfmk/arm/pmap.c:2723 assert) */
    w_node(&w, 2u, 0u);
    w_prop_str(&w, "name", "defaults");
    w_prop_str(&w, "platform-name", "Exynos3475");

    /* Child 4: "/arm-io" -> aic, timer, uart2 */
    static const uint32_t armio_ranges[3] = { 0x00000000u, 0x10000000u, 0x10000000u };
    w_node(&w, 4u, 3u);
    w_prop_str(&w, "name", "arm-io");
    w_prop_str(&w, "device_type", "exynos3475-io");
    w_prop_u32_arr(&w, "ranges", armio_ranges, 3u);
    w_prop_u32(&w, "chip-revision", 0u);

    /* /arm-io/aic (Exynos 3475 GICv2 at 0x10C01000/0x10C02000) */
    static const uint32_t aic_reg[4] = { 0x00C01000u, 0x1000u, 0x00C02000u, 0x1000u };
    w_node(&w, 3u, 0u);
    w_prop_str(&w, "name", "aic");
    w_prop_str(&w, "interrupt-controller", "master");
    w_prop_u32_arr(&w, "reg", aic_reg, 4u);

    /* /arm-io/timer (Exynos 3475 MCT at 0x100B0000) */
    static const uint32_t mct_reg[2] = { 0x000B0000u, 0x800u };
    w_node(&w, 4u, 0u);
    w_prop_str(&w, "name", "timer");
    w_prop_str(&w, "device_type", "timer");
    w_prop_u32_arr(&w, "reg", mct_reg, 2u);
    w_prop_u32(&w, "clock-frequency", 26000000u);

    /* /arm-io/uart2 (Exynos 3475 UART2 at 0x13820000) */
    static const uint32_t uart_reg[2] = { 0x03820000u, 0x100u };
    w_node(&w, 4u, 0u);
    w_prop_str(&w, "name", "uart2");
    w_prop_str(&w, "compatible", "uart-1,samsung");
    w_prop(&w, "boot-console", "", 0u);
    w_prop_u32_arr(&w, "reg", uart_reg, 2u);

    return w.err ? 0u : w.pos;
}
