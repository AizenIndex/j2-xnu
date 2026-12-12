#ifndef M2_BOOTARGS_H
#define M2_BOOTARGS_H

#include <stdint.h>

#define M2_BOOT_LINE_LENGTH         256u
#define M2_BOOT_ARGS_REVISION2      2u
#define M2_BOOT_ARGS_VERSION2       2u

/* Matches xnu-4570.71.2/pexpert/pexpert/arm/boot.h (32-bit ARM ILP32 layout = 320 bytes) */
typedef struct {
    uint32_t v_baseAddr;
    uint32_t v_display;
    uint32_t v_rowBytes;
    uint32_t v_width;
    uint32_t v_height;
    uint32_t v_depth;
} m2_boot_video_t;

typedef struct {
    uint16_t      Revision;
    uint16_t      Version;
    uint32_t      virtBase;
    uint32_t      physBase;
    uint32_t      memSize;
    uint32_t      topOfKernelData;
    m2_boot_video_t Video;
    uint32_t      machineType;
    uint32_t      deviceTreeP;       /* VIRTUAL address: dt_pa - physBase + virtBase */
    uint32_t      deviceTreeLength;
    char          CommandLine[M2_BOOT_LINE_LENGTH];
    uint32_t      bootFlags;
    uint32_t      memSizeActual;
} m2_boot_args_t;

_Static_assert(sizeof(m2_boot_args_t) == 320u, "m2_boot_args_t must match XNU 32-bit boot_args (320 bytes)");

#endif /* M2_BOOTARGS_H */
