#ifndef SHIM_KERN_KALLOC_H
#define SHIM_KERN_KALLOC_H
#include <stdlib.h>
#define kalloc(sz) malloc(sz)
#define kfree(p, sz) free(p)
#endif
