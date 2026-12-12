#ifndef M2_APPLE_DT_H
#define M2_APPLE_DT_H

#include <stdint.h>

/*
 * Serialize minimal Apple DeviceTree into `buf[0..buf_cap)`.
 * Matches xnu-4570.71.2/pexpert/pexpert/device_tree.h (DeviceTreeNode + DeviceTreeNodeProperty).
 * Returns written byte size (> 0) on success, or 0 on overflow/error.
 */
uint32_t m2_build_apple_dt(uint8_t *buf, uint32_t buf_cap);

#endif /* M2_APPLE_DT_H */
