#ifndef M3A_EXPECTED_H
#define M3A_EXPECTED_H

#include <stdint.h>

#define M3A_EXP_FILE_SIZE 8717512u
#define M3A_EXP_ENTRY_VA  0x8018E0B4u
#define M3A_EXP_SEG_COUNT 5u

typedef struct {
    char     name[16];
    uint32_t vmaddr;
    uint32_t vmsize;
    uint32_t filesize;
    uint32_t crc32;
} m3a_exp_seg_t;

static const m3a_exp_seg_t m3a_expected_segs[M3A_EXP_SEG_COUNT] = {
    { "__TEXT", 0x80001000u, 0x006EB000u, 0x006EB000u, 0x25FA3EA6u },
    { "__DATA", 0x806EC000u, 0x000A3000u, 0x0004D000u, 0xE703AAFDu },
    { "__KLD", 0x8078F000u, 0x00003000u, 0x00003000u, 0xFA0A9C46u },
    { "__LAST", 0x80792000u, 0x00001000u, 0x00001000u, 0x0B8CED35u },
    { "__LINKEDIT", 0x80793000u, 0x001134C8u, 0x001134C8u, 0x58E1867Au },
};

#endif /* M3A_EXPECTED_H */
