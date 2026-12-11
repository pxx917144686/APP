#ifndef ChOmaBridge_h
#define ChOmaBridge_h

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    choma_ok = 0,
    choma_error_open = 1,
    choma_error_format = 2,
    choma_error_no_signature = 3,
    choma_error_write = 4,
    choma_error_no_space = 5,
    choma_error_memory = 6,
    choma_error_argument = 7,
    choma_error_not_found = 8
} choma_status;

typedef struct {
    uint32_t cpuType;
    uint32_t cpuSubType;
    uint32_t fileType;
    uint32_t commandCount;
    uint32_t platform;
    uint32_t minOS;
    uint32_t sdk;
    uint32_t signatureOffset;
    uint32_t signatureSize;
    bool encrypted;
    bool signedBinary;
    bool buildVersion;
} choma_slice_info;

typedef struct {
    uint8_t cdhash[20];
    uint8_t hashType;
    uint32_t flags;
    bool present;
    bool hasEntitlements;
    bool hasDEREntitlements;
    bool hasCMS;
    char identifier[256];
    char teamID[64];
} choma_signature_info;

const char *choma_last_error(void);

int choma_inspect(const char *path, choma_slice_info *outSlices, uint32_t capacity, uint32_t *outCount);

int choma_signature(const char *path, int32_t sliceIndex, choma_signature_info *out);

int choma_dylib_list(const char *path, char **outString);

int choma_strip_signature(const char *path, int32_t sliceIndex, bool *outChanged);

int choma_inject_dylib(const char *path, int32_t sliceIndex, const char *dylibPath, bool weak, bool *outChanged);

int choma_remove_dylib(const char *path, int32_t sliceIndex, const char *dylibPath, bool *outChanged);

int choma_set_platform(const char *path, int32_t sliceIndex, uint32_t platform, const char *minOS, const char *sdk);

int choma_trust_cache_build(const uint8_t *cdhashes, uint32_t count, uint32_t version, uint8_t **outBytes, uint32_t *outSize);

int choma_trust_cache_write(const uint8_t *cdhashes, uint32_t count, uint32_t version, const char *outPath);

void choma_free_bytes(void *ptr);

#ifdef __cplusplus
}
#endif

#endif
