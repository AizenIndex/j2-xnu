#ifndef M1_CONFIG_H
#define M1_CONFIG_H

#include <stdint.h>

/* Display geometry verified on SM-J200G S-Boot DECON scanout */
#define FB_ADDR         0x57e05000u
#define FB_WIDTH        540u
#define FB_HEIGHT       960u
#define FB_BPP          4u
#define FB_STRIDE       (FB_WIDTH * FB_BPP)  /* Single constant: 2160 bytes */
#define FB_SIZE         (FB_HEIGHT * FB_STRIDE)

/* Physical DRAM bounds on SM-J200G (Exynos 3475) */
#define DRAM_BASE       0x20000000u
#define DRAM_END        0x5F500000u

/* Key MMIO addresses to inspect in TTBR0 walk */
#define ADDR_PAYLOAD    0x20008000u
#define ADDR_FB         0x57e05000u
#define ADDR_UART2      0x13820000u
#define ADDR_GICD       0x10C01000u
#define ADDR_MCT        0x100B0000u

/* Exynos 3475 UART2 registers */
#define UART2_BASE      0x13820000u
#define UART2_UTRSTAT   (*(volatile uint32_t *)(UART2_BASE + 0x10u))
#define UART2_UTXH      (*(volatile uint32_t *)(UART2_BASE + 0x20u))
#define UART_TX_EMPTY   (1u << 2)
#define UART_WAIT_MAX   100000u

/* BGRA_8888 / BGRX_8888 little-endian word: memory bytes [B, G, R, A] */
#define BGRA(r, g, b) \
    ((0xFFu << 24) | (((uint32_t)(r) & 0xFFu) << 16) | (((uint32_t)(g) & 0xFFu) << 8) | ((uint32_t)(b) & 0xFFu))

#define COL_BG          BGRA(0x0A, 0x0E, 0x14)
#define COL_FG          BGRA(0xF0, 0xF4, 0xF8)
#define COL_MUTED       BGRA(0x90, 0xA4, 0xAE)
#define COL_ACCENT      BGRA(0x00, 0xE5, 0xFF)
#define COL_OK          BGRA(0x4C, 0xAF, 0x50)
#define COL_WARN        BGRA(0xFF, 0xC1, 0x07)
#define COL_PANIC_BG    BGRA(0x7A, 0x08, 0x08)
#define COL_WHITE       BGRA(0xFF, 0xFF, 0xFF)
#define COL_GRID        BGRA(0x28, 0x38, 0x48)

/* 9 distinct Stage Marker colors (16x16 squares at y=4..19, top-left) */
#define COL_STAGE1      BGRA(0xFF, 0xFF, 0xFF)  /* 1: Entry + GOT check OK (White) */
#define COL_STAGE2      BGRA(0xFF, 0xFF, 0x00)  /* 2: VBAR vectors live (Yellow) */
#define COL_STAGE3      BGRA(0xFF, 0x80, 0x00)  /* 3: SCTLR.A cleared (Orange) */
#define COL_STAGE4      BGRA(0x00, 0xFF, 0xFF)  /* 4: FB test pattern drawn (Cyan) */
#define COL_STAGE5      BGRA(0x00, 0xFF, 0x00)  /* 5: Console up (Green) */
#define COL_STAGE6      BGRA(0x33, 0x99, 0xFF)  /* 6: CP15 dump done (Blue) */
#define COL_STAGE7      BGRA(0xFF, 0x00, 0xFF)  /* 7: Page-table walk done (Magenta) */
#define COL_STAGE8      BGRA(0x00, 0xFF, 0xB0)  /* 8: FDT parsed (Teal) */
#define COL_STAGE9      BGRA(0xA0, 0xFF, 0x20)  /* 9: M1 DONE (Lime) */
#define COL_STAGE10     BGRA(0xFF, 0x20, 0x70)  /* 10: M1b MMU OFF OK (Ruby-Pink) */
#define COL_FAIL_RED    BGRA(0xFF, 0x00, 0x00)  /* GOT check failure band */

#endif /* M1_CONFIG_H */
