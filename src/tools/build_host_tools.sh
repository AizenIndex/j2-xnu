#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

TOOLS="$HOME/j2-xnu-tools"
HOSTINC="$TOOLS/hostinc"
SRC_MIG="$HOME/j2-xnu-src/bootstrap_cmds/migcom.tproj"
XNU="$REPO_ROOT/src/xnu-4570.71.2"
SETUP_OUT="$TOOLS/setup_bin"

mkdir -p "$TOOLS/bin" "$HOSTINC/mach-o" "$HOSTINC/mach/machine" "$HOSTINC/machine" "$HOSTINC/libkern" "$HOSTINC/sys" "$HOSTINC/uuid" "$SETUP_OUT"

cat > "$HOSTINC/hostcompat.h" << 'EOF'
#ifndef _HOSTCOMPAT_H_
#define _HOSTCOMPAT_H_
#define _GNU_SOURCE
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>

#ifndef O_SYMLINK
#define O_SYMLINK 0
#endif
static inline void *setmode(const char *p) {
    unsigned int *m = (unsigned int *)malloc(sizeof(unsigned int));
    if (m) *m = (unsigned int)strtoul(p, NULL, 8);
    return (void *)m;
}
static inline unsigned int getmode(const void *bbox, unsigned int omode) {
    (void)omode;
    return bbox ? *(const unsigned int *)bbox : 0644;
}

#ifndef __dead2
#define __dead2 __attribute__((__noreturn__))
#endif
#ifndef __printflike
#define __printflike(a,b) __attribute__((__format__(printf, a, b)))
#endif
#ifndef __unused
#define __unused __attribute__((__unused__))
#endif
#ifndef __private_extern__
#define __private_extern__ __attribute__((visibility("hidden")))
#endif
#ifndef O_EXLOCK
#define O_EXLOCK 0
#endif
#ifndef __kpi_deprecated
#define __kpi_deprecated(x)
#endif
#ifndef MAXPATHLEN
#define MAXPATHLEN 4096
#endif

static inline size_t host_strlcpy(char *dst, const char *src, size_t dsize) {
    size_t slen = strlen(src);
    if (dsize > 0) {
        size_t n = slen < dsize - 1 ? slen : dsize - 1;
        memcpy(dst, src, n);
        dst[n] = '\0';
    }
    return slen;
}
static inline size_t host_strlcat(char *dst, const char *src, size_t dsize) {
    size_t dlen = strnlen(dst, dsize);
    if (dlen == dsize) return dsize + strlen(src);
    return dlen + host_strlcpy(dst + dlen, src, dsize - dlen);
}
#define strlcpy host_strlcpy
#define strlcat host_strlcat
static inline const char *getprogname(void) { return "tool"; }
#endif
EOF

# Symlink/copy EXTERNAL_HEADERS mach-o and OSTypes for host SETUP tools
rm -rf "$HOSTINC/libkern/libkern" "$HOSTINC/architecture/architecture"
mkdir -p "$HOSTINC/architecture" "$HOSTINC/libkern"
cp -rf "$XNU/EXTERNAL_HEADERS/mach-o/"*.h "$HOSTINC/mach-o/" 2>/dev/null || true
cp -rf "$XNU/EXTERNAL_HEADERS/architecture/." "$HOSTINC/architecture/" 2>/dev/null || true
cp -rf "$XNU/EXTERNAL_HEADERS/libkern/." "$HOSTINC/libkern/" 2>/dev/null || true

# Check if mach/boolean.h or mach/mig_errors.h needed for migcom
cat > "$HOSTINC/mach/boolean.h" << 'EOF'
#ifndef _HOST_MACH_BOOLEAN_H
#define _HOST_MACH_BOOLEAN_H
typedef int boolean_t;
#ifndef TRUE
#define TRUE 1
#define FALSE 0
#endif
#endif
EOF

cat > "$HOSTINC/mach/std_types.h" << 'EOF'
#ifndef _HOST_MACH_STD_TYPES_H
#define _HOST_MACH_STD_TYPES_H
#include <mach/boolean.h>
#include <mach/kern_return.h>
#include <mach/message.h>
#endif
EOF

cat > "$HOSTINC/mach/message.h" << 'EOF'
#ifndef _HOST_MACH_MESSAGE_H
#define _HOST_MACH_MESSAGE_H
#include <stdint.h>
typedef uint32_t natural_t;
typedef uint32_t mach_msg_type_number_t;
typedef uint32_t mach_msg_bits_t;
typedef uint32_t mach_msg_size_t;
typedef int32_t  mach_msg_id_t;
typedef uint32_t mach_port_t;
typedef uint32_t mach_msg_type_name_t;
typedef uint32_t mach_msg_descriptor_type_t;
typedef uint32_t mach_msg_copy_options_t;
typedef struct {
    mach_msg_bits_t msgh_bits;
    mach_msg_size_t msgh_size;
    mach_port_t     msgh_remote_port;
    mach_port_t     msgh_local_port;
    mach_port_t     msgh_voucher_port;
    mach_msg_id_t   msgh_id;
} mach_msg_header_t;
typedef struct {
    mach_msg_size_t msgh_descriptor_count;
} mach_msg_body_t;
#define MACH_MSG_TYPE_PORT_NAME         15
#define MACH_MSG_TYPE_MOVE_RECEIVE      16
#define MACH_MSG_TYPE_MOVE_SEND         17
#define MACH_MSG_TYPE_MOVE_SEND_ONCE    18
#define MACH_MSG_TYPE_COPY_SEND         19
#define MACH_MSG_TYPE_MAKE_SEND         20
#define MACH_MSG_TYPE_MAKE_SEND_ONCE    21
#define MACH_MSG_TYPE_COPY_RECEIVE      22
#define MACH_MSG_TYPE_DISPOSE_RECEIVE   24
#define MACH_MSG_TYPE_DISPOSE_SEND      25
#define MACH_MSG_TYPE_DISPOSE_SEND_ONCE 26
#define MACH_MSG_TYPE_PORT_RECEIVE      MACH_MSG_TYPE_MOVE_RECEIVE
#define MACH_MSG_TYPE_PORT_SEND         MACH_MSG_TYPE_MOVE_SEND
#define MACH_MSG_TYPE_PORT_SEND_ONCE    MACH_MSG_TYPE_MOVE_SEND_ONCE
#define MACH_MSG_TYPE_POLYMORPHIC       ((mach_msg_type_name_t) -1)
#define MACH_MSG_TYPE_PORT_ANY(x) ((x) >= 16 && (x) <= 21)
#define MACH_MSG_PORT_DESCRIPTOR        0
#define MACH_MSG_OOL_DESCRIPTOR         1
#define MACH_MSG_OOL_PORTS_DESCRIPTOR   2
#define MACH_MSG_OOL_VOLATILE_DESCRIPTOR 3
#define MACH_MSG_GUARDED_PORT_DESCRIPTOR 4
#endif
EOF

cat > "$HOSTINC/mach/kern_return.h" << 'EOF'
#ifndef _HOST_MACH_KERN_RETURN_H
#define _HOST_MACH_KERN_RETURN_H
typedef int kern_return_t;
#define KERN_SUCCESS 0
#endif
EOF

cat > "$HOSTINC/mach/mig_errors.h" << 'EOF'
#ifndef _HOST_MACH_MIG_ERRORS_H
#define _HOST_MACH_MIG_ERRORS_H
#include <mach/kern_return.h>
#define MIG_TYPE_ERROR -300
#define MIG_REPLY_MISMATCH -301
#define MIG_REMOTE_ERROR -302
#define MIG_BAD_ID -303
#define MIG_BAD_ARGUMENTS -304
#define MIG_NO_REPLY -305
#define MIG_EXCEPTION -306
#define MIG_ARRAY_TOO_LARGE -307
#endif
EOF

cat > "$HOSTINC/mach/ndr.h" << 'EOF'
#ifndef _HOST_MACH_NDR_H
#define _HOST_MACH_NDR_H
typedef struct {
    unsigned char mig_vers;
    unsigned char if_vers;
    unsigned char reserved1;
    unsigned char mig_encoding;
    unsigned char int_rep;
    unsigned char char_rep;
    unsigned char float_rep;
    unsigned char reserved2;
} NDR_record_t;
#endif
EOF

cat > "$HOSTINC/libc.h" << 'EOF'
#ifndef _HOST_LIBC_H
#define _HOST_LIBC_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
#endif
EOF

cat > "$HOSTINC/copyfile.h" << 'EOF'
#ifndef _HOST_COPYFILE_H
#define _HOST_COPYFILE_H
#include <unistd.h>
typedef void *copyfile_state_t;
#define COPYFILE_DATA (1 << 3)
#define COPYFILE_ALL  0x0F
static inline int fcopyfile(int from, int to, copyfile_state_t s, uint32_t flags) {
    (void)s; (void)flags;
    char buf[8192];
    ssize_t n;
    while ((n = read(from, buf, sizeof(buf))) > 0) {
        ssize_t off = 0;
        while (off < n) {
            ssize_t w = write(to, buf + off, (size_t)(n - off));
            if (w <= 0) return -1;
            off += w;
        }
    }
    return (n < 0) ? -1 : 0;
}
#endif
EOF

cat > "$HOSTINC/mach/mach_init.h" << 'EOF'
#ifndef _HOST_MACH_INIT_H
#define _HOST_MACH_INIT_H
#include <stdint.h>
#include <stddef.h>
#include <mach/boolean.h>
typedef uintptr_t vm_offset_t;
typedef size_t vm_size_t;
typedef uintptr_t vm_address_t;
#define mach_vm_round_page(x) (((uint64_t)(x) + 4095ULL) & ~4095ULL)
#endif
EOF

cat > "$HOSTINC/mach/machine.h" << 'EOF'
#ifndef _HOST_MACH_MACHINE_H
#define _HOST_MACH_MACHINE_H
#include <stdint.h>
typedef int32_t cpu_type_t;
typedef int32_t cpu_subtype_t;
#define CPU_ARCH_ABI64          0x01000000
#define CPU_TYPE_X86            7
#define CPU_TYPE_X86_64         (CPU_TYPE_X86 | CPU_ARCH_ABI64)
#define CPU_TYPE_ARM            12
#define CPU_TYPE_ARM64          (CPU_TYPE_ARM | CPU_ARCH_ABI64)
#define CPU_SUBTYPE_X86_64_ALL  3
#define CPU_SUBTYPE_ARM_ALL     0
#define CPU_SUBTYPE_ARM_V7      9
#define CPU_SUBTYPE_ARM_V7S     11
#define CPU_SUBTYPE_ARM_V7K     12
#define CPU_SUBTYPE_ARM64_ALL   0
#endif
EOF

cat > "$HOSTINC/mach/vm_prot.h" << 'EOF'
#ifndef _HOST_MACH_VM_PROT_H
#define _HOST_MACH_VM_PROT_H
typedef int vm_prot_t;
#define VM_PROT_NONE    0x00
#define VM_PROT_READ    0x01
#define VM_PROT_WRITE   0x02
#define VM_PROT_EXECUTE 0x04
#define VM_PROT_DEFAULT (VM_PROT_READ|VM_PROT_WRITE)
#define VM_PROT_ALL     (VM_PROT_READ|VM_PROT_WRITE|VM_PROT_EXECUTE)
#endif
EOF

cat > "$HOSTINC/mach/machine/thread_status.h" << 'EOF'
#ifndef _HOST_MACH_MACHINE_THREAD_STATUS_H
#define _HOST_MACH_MACHINE_THREAD_STATUS_H
#endif
EOF

cat > "$HOSTINC/libkern/OSByteOrder.h" << 'EOF'
#ifndef _HOST_LIBKERN_OSBYTEORDER_H
#define _HOST_LIBKERN_OSBYTEORDER_H
#include <stdint.h>
#define OSSwapInt16(x) __builtin_bswap16((uint16_t)(x))
#define OSSwapInt32(x) __builtin_bswap32((uint32_t)(x))
#define OSSwapInt64(x) __builtin_bswap64((uint64_t)(x))
#define OSSwapHostToBigInt16(x)    OSSwapInt16(x)
#define OSSwapHostToBigInt32(x)    OSSwapInt32(x)
#define OSSwapHostToBigInt64(x)    OSSwapInt64(x)
#define OSSwapBigToHostInt16(x)    OSSwapInt16(x)
#define OSSwapBigToHostInt32(x)    OSSwapInt32(x)
#define OSSwapBigToHostInt64(x)    OSSwapInt64(x)
#define OSSwapHostToLittleInt16(x) ((uint16_t)(x))
#define OSSwapHostToLittleInt32(x) ((uint32_t)(x))
#define OSSwapHostToLittleInt64(x) ((uint64_t)(x))
#define OSSwapLittleToHostInt16(x) ((uint16_t)(x))
#define OSSwapLittleToHostInt32(x) ((uint32_t)(x))
#define OSSwapLittleToHostInt64(x) ((uint64_t)(x))
#endif
EOF

cat > "$HOSTINC/uuid/uuid.h" << 'EOF'
#ifndef _HOST_UUID_H
#define _HOST_UUID_H
typedef unsigned char uuid_t[16];
static inline int uuid_parse(const char *in, uuid_t uu) { (void)in; (void)uu; return -1; }
static inline void uuid_unparse(const uuid_t uu, char *out) { (void)uu; out[0] = '\0'; }
static inline void uuid_generate(uuid_t out) { (void)out; }
#endif
EOF

cat > "$HOSTINC/mach-o/swap.h" << 'EOF'
#ifndef _HOST_MACHO_SWAP_H
#define _HOST_MACHO_SWAP_H
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach-o/fat.h>
static inline void swap_mach_header(struct mach_header *mh, int t) { (void)mh; (void)t; }
static inline void swap_mach_header_64(struct mach_header_64 *mh, int t) { (void)mh; (void)t; }
static inline void swap_load_command(struct load_command *lc, int t) { (void)lc; (void)t; }
static inline void swap_segment_command(struct segment_command *sg, int t) { (void)sg; (void)t; }
static inline void swap_segment_command_64(struct segment_command_64 *sg, int t) { (void)sg; (void)t; }
static inline void swap_section(struct section *s, uint32_t n, int t) { (void)s; (void)n; (void)t; }
static inline void swap_section_64(struct section_64 *s, uint32_t n, int t) { (void)s; (void)n; (void)t; }
static inline void swap_symtab_command(struct symtab_command *st, int t) { (void)st; (void)t; }
static inline void swap_nlist(struct nlist *nl, uint32_t n, int t) { (void)nl; (void)n; (void)t; }
static inline void swap_nlist_64(struct nlist_64 *nl, uint32_t n, int t) { (void)nl; (void)n; (void)t; }
static inline void swap_fat_header(struct fat_header *fh, int t) { (void)fh; (void)t; }
static inline void swap_fat_arch(struct fat_arch *fa, uint32_t n, int t) { (void)fa; (void)n; (void)t; }
static inline void swap_uuid_command(struct uuid_command *uc, int t) { (void)uc; (void)t; }
#endif
EOF

cat > "$HOSTINC/mach-o/arch.h" << 'EOF'
#ifndef _HOST_MACHO_ARCH_H
#define _HOST_MACHO_ARCH_H
#include <mach/machine.h>
#include <architecture/byte_order.h>
typedef struct { const char *name; cpu_type_t cputype; cpu_subtype_t cpusubtype; enum NXByteOrder byteorder; const char *description; } NXArchInfo;
static inline const NXArchInfo *NXGetArchInfoFromName(const char *name) {
    static const NXArchInfo armv7  = { "armv7",  CPU_TYPE_ARM,    CPU_SUBTYPE_ARM_V7,    NX_LittleEndian, "arm v7" };
    static const NXArchInfo armv7s = { "armv7s", CPU_TYPE_ARM,    CPU_SUBTYPE_ARM_V7S,   NX_LittleEndian, "arm v7s" };
    static const NXArchInfo armv7k = { "armv7k", CPU_TYPE_ARM,    CPU_SUBTYPE_ARM_V7K,   NX_LittleEndian, "arm v7k" };
    static const NXArchInfo x64    = { "x86_64", CPU_TYPE_X86_64, CPU_SUBTYPE_X86_64_ALL, NX_LittleEndian, "x86_64" };
    if (name && strcmp(name, "x86_64") == 0) return &x64;
    if (name && strcmp(name, "armv7s") == 0) return &armv7s;
    if (name && strcmp(name, "armv7k") == 0) return &armv7k;
    return &armv7;
}
static inline const NXArchInfo *NXGetArchInfoFromCpuType(cpu_type_t cputype, cpu_subtype_t cpusubtype) {
    (void)cpusubtype;
    if (cputype == CPU_TYPE_X86_64) return NXGetArchInfoFromName("x86_64");
    if (cpusubtype == CPU_SUBTYPE_ARM_V7S) return NXGetArchInfoFromName("armv7s");
    if (cpusubtype == CPU_SUBTYPE_ARM_V7K) return NXGetArchInfoFromName("armv7k");
    return NXGetArchInfoFromName("armv7");
}
static inline const NXArchInfo *NXGetLocalArchInfo(void) {
    return NXGetArchInfoFromName("x86_64");
}
#endif
EOF

cat > "$HOSTINC/sys/cdefs.h" << 'EOF'
#include_next <sys/cdefs.h>
#ifndef __dead2
#define __dead2 __attribute__((__noreturn__))
#endif
#ifndef __pure2
#define __pure2 __attribute__((__const__))
#endif
#ifndef __printflike
#define __printflike(a,b) __attribute__((__format__(printf, a, b)))
#endif
EOF

echo "=== 1. BUILD migcom & mig ==="
MIG_BLD="/tmp/mig_bld"
rm -rf "$MIG_BLD" && mkdir -p "$MIG_BLD"
cp "$SRC_MIG"/* "$MIG_BLD"/
cd "$MIG_BLD"
bison -d --defines=y.tab.h -o parser.c parser.y
flex -o lexxer.c lexxer.l
clang -O2 -w -include "$HOSTINC/hostcompat.h" -I"$MIG_BLD" -I"$HOSTINC" \
  -D__MigKernelSpecificCode=1 -DMIG_VERSION='"migcom"' \
  error.c global.c header.c lexxer.c mig.c parser.c \
  routine.c server.c statement.c string.c type.c user.c utils.c \
  -o "$TOOLS/bin/migcom"
cp mig.sh "$TOOLS/bin/mig"
chmod +x "$TOOLS/bin/mig"
echo "Built migcom + mig cleanly!"

echo "=== 2. BUILD SETUP HOST TOOLS ==="
cd "$XNU/SETUP/config"
CFG_BLD="/tmp/cfg_bld"
rm -rf "$CFG_BLD" && mkdir -p "$CFG_BLD"
cp * "$CFG_BLD"/
cd "$CFG_BLD"
bison -d -o parser.c parser.y
flex -o lexer.c lexer.l
clang -O2 -w -include "$HOSTINC/hostcompat.h" -I"$CFG_BLD" -I"$HOSTINC" \
  externs.c lexer.c main.c mkheaders.c mkioconf.c mkmakefile.c openp.c parser.c searchp.c \
  -o "$SETUP_OUT/config"

for t in decomment installfile replacecontents setsegname kextsymboltool; do
  echo "Building SETUP/$t..."
  EXTRA_LIBS=""
  if [ "$t" = "kextsymboltool" ]; then EXTRA_LIBS="-lstdc++"; fi
  clang -O2 -w -include "$HOSTINC/hostcompat.h" -include "$HOSTINC/mach/mach_init.h" -I"$HOSTINC" -I"$XNU/EXTERNAL_HEADERS" \
    "$XNU/SETUP/$t/$t.c" $EXTRA_LIBS -o "$SETUP_OUT/$t"
done
ls -la "$TOOLS/bin/mig"* "$SETUP_OUT"
