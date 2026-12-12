#ifndef SHIM_KERN_DEBUG_H
#define SHIM_KERN_DEBUG_H
#include <stdio.h>
#include <stdlib.h>
#define panic(fmt, ...) do { fprintf(stderr, fmt, ##__VA_ARGS__); abort(); } while (0)
#endif
