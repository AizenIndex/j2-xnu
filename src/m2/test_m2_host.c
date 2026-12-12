#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <pexpert/device_tree.h>

#include "m2_apple_dt.h"
#include "m2_bootargs.h"
#include "m2_macho.h"

static void dump_dt_recursive(DTEntry node, int depth, int *node_count, int *prop_count)
{
    OpaqueDTPropertyIterator piter;
    char *pname = NULL;
    assert(DTInitPropertyIterator(node, &piter) == kSuccess);
    while (DTIterateProperties(&piter, &pname) == kSuccess) {
        void *val = NULL;
        unsigned int sz = 0;
        assert(DTGetProperty(node, pname, &val, &sz) == kSuccess);
        (*prop_count)++;
    }
    (*node_count)++;

    OpaqueDTEntryIterator eiter;
    DTEntry child = NULL;
    assert(DTInitEntryIterator(node, &eiter) == kSuccess);
    while (DTIterateEntries(&eiter, &child) == kSuccess) {
        dump_dt_recursive(child, depth + 1, node_count, prop_count);
    }
}

static void test_apple_dt(void)
{
    uint8_t dt_buf[8192];
    memset(dt_buf, 0xA5, sizeof(dt_buf));
    uint32_t dt_len = m2_build_apple_dt(dt_buf, sizeof(dt_buf));
    assert(dt_len > 64u && dt_len < sizeof(dt_buf));
    assert((dt_len & 3u) == 0u);

    DTInit(dt_buf);

    DTEntry root = NULL, dt_entry = NULL, chosen = NULL, cpus = NULL, cpu = NULL;
    DTEntry defaults = NULL, armio = NULL, aic = NULL, timer = NULL, uart2 = NULL;
    void *val = NULL;
    unsigned int sz = 0;

    assert(DTLookupEntry(NULL, "/", &root) == kSuccess);
    assert(DTFindEntry("name", "device-tree", &dt_entry) == kSuccess);
    assert(DTGetProperty(dt_entry, "model", &val, &sz) == kSuccess && strcmp((const char *)val, "iPhone5,1") == 0);
    assert(DTGetProperty(dt_entry, "target-type", &val, &sz) == kSuccess && strcmp((const char *)val, "N41AP") == 0);

    assert(DTLookupEntry(NULL, "/chosen", &chosen) == kSuccess);
    assert(DTGetProperty(chosen, "debug-enabled", &val, &sz) == kSuccess && sz == 4u && *(const uint32_t *)val == 1u);
    DTEntry mmap = NULL;
    assert(DTLookupEntry(NULL, "/chosen/memory-map", &mmap) == kSuccess);

    assert(DTLookupEntry(NULL, "/cpus", &cpus) == kSuccess);
    OpaqueDTEntryIterator citer;
    assert(DTInitEntryIterator(cpus, &citer) == kSuccess);
    assert(DTIterateEntries(&citer, &cpu) == kSuccess);
    assert(DTGetProperty(cpu, "state", &val, &sz) == kSuccess && strcmp((const char *)val, "running") == 0);
    assert(DTGetProperty(cpu, "timebase-frequency", &val, &sz) == kSuccess && *(const uint32_t *)val == 24000000u);
    assert(DTGetProperty(cpu, "clock-frequency", &val, &sz) == kSuccess && *(const uint32_t *)val == 1300000000u);
    assert(DTIterateEntries(&citer, &cpu) == kIterationDone);

    assert(DTLookupEntry(NULL, "/defaults", &defaults) == kSuccess);

    assert(DTFindEntry("name", "arm-io", &armio) == kSuccess);
    assert(DTGetProperty(armio, "ranges", &val, &sz) == kSuccess && sz == 12u);
    assert(((const uint32_t *)val)[1] == 0x10000000u);
    assert(DTLookupEntry(NULL, "/arm-io/aic", &aic) == kSuccess);
    assert(DTGetProperty(aic, "interrupt-controller", &val, &sz) == kSuccess && strcmp((const char *)val, "master") == 0);
    assert(DTLookupEntry(NULL, "/arm-io/timer", &timer) == kSuccess);
    assert(DTGetProperty(timer, "device_type", &val, &sz) == kSuccess && strcmp((const char *)val, "timer") == 0);
    assert(DTLookupEntry(NULL, "/arm-io/uart2", &uart2) == kSuccess);
    assert(DTGetProperty(uart2, "boot-console", &val, &sz) == kSuccess);

    int nodes = 0, props = 0;
    dump_dt_recursive(root, 0, &nodes, &props);
    assert(nodes == 10);
    printf("APPLE_DT_TEST_OK len=%u nodes=%d props=%d\n", dt_len, nodes, props);
}

static void test_macho_stub(const char *stub_path)
{
    FILE *fp = fopen(stub_path, "rb");
    assert(fp != NULL);
    assert(fseek(fp, 0, SEEK_END) == 0);
    long fsz = ftell(fp);
    assert(fsz > 28 && fsz < 30 * 1024 * 1024);
    rewind(fp);
    uint8_t *blob = (uint8_t *)malloc((size_t)fsz);
    assert(blob != NULL);
    assert(fread(blob, 1, (size_t)fsz, fp) == (size_t)fsz);
    fclose(fp);

    assert(m2_macho_scan_size(blob, 0x01E00000u) == (uint32_t)fsz);

    /* Allocate mock RAM representing [0x30000000, ...) */
    uint32_t ram_sz = (fsz > 512 * 1024) ? (16u * 1024u * 1024u) : (1u * 1024u * 1024u);
    uint8_t *ram = (uint8_t *)malloc(ram_sz);
    assert(ram != NULL);
    memset(ram, 0xCC, ram_sz);

    m2_macho_info_t info;
    int rc = m2_macho_load(blob, (uint32_t)fsz, 0x80000000u, 0x30000000u, 0x50000000u, ram, &info);
    assert(rc == 0);
    assert(info.min_va == 0x80001000u);
    assert(info.entry_va >= 0x80001000u);
    assert(info.entry_pa == 0x30000000u + (info.entry_va - 0x80000000u));
    assert(info.end_kern_pa > 0x30001000u && (info.end_kern_pa & 4095u) == 0u);
    /* Verify low page [0x30000000, 0x30001000) was zeroed */
    for (uint32_t i = 0; i < 4096u; i++) {
        assert(ram[i] == 0u);
    }
    /* Verify Mach-O magic is copied at __TEXT base (0x30001000 => offset 0x1000) */
    uint32_t hdr_magic = (uint32_t)ram[0x1000] | ((uint32_t)ram[0x1001] << 8) |
                         ((uint32_t)ram[0x1002] << 16) | ((uint32_t)ram[0x1003] << 24);
    assert(hdr_magic == 0xFEEDFACEu);
    /* Verify __DATA __bss (at 0x30003000 => offset 0x3000..0x4FFF) was zeroed for m2-stub */
    if (fsz < 512 * 1024) {
        for (uint32_t i = 0x3000u; i < 0x5000u; i++) {
            assert(ram[i] == 0u);
        }
    }

    /* Negative tests: corrupt magic & tight phys_limit */
    blob[0] ^= 0xFFu;
    assert(m2_macho_load(blob, (uint32_t)fsz, 0x80000000u, 0x30000000u, 0x50000000u, ram, &info) < 0);
    blob[0] ^= 0xFFu;
    assert(m2_macho_load(blob, (uint32_t)fsz, 0x80000000u, 0x30000000u, 0x30002000u, ram, &info) < 0);

    free(ram);
    free(blob);
    printf("MACHO_HOST_TEST_OK entry_va=%08X entry_pa=%08X end_pa=%08X seg=%u\n",
           info.entry_va, info.entry_pa, info.end_kern_pa, info.seg_count);
}

int main(int argc, char **argv)
{
    assert(sizeof(m2_boot_args_t) == 320u);
    test_apple_dt();
    if (argc > 1) {
        test_macho_stub(argv[1]);
    }
    printf("ALL M2 HOST TESTS PASSED\n");
    return 0;
}
