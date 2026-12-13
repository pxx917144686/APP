#ifndef FPBridge_h
#define FPBridge_h

#include <stdint.h>
#include <stdbool.h>

#include "fpcore.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*fp_progress_cb)(void *ctx, const char *relativePath, int status, int64_t size);

typedef void (*fp_line_cb)(void *ctx, const char *line);

typedef bool (*fp_cancel_cb)(void *ctx);

int fp_zip_unpack(const char *ipaPath, const char *destDir, char *err, int errlen);

int fp_zip_pack(const char *srcDir, const char *outPath, char *err, int errlen);

int fp_deflate_fd(const char *srcPath, int outFd, int level,
                  uint32_t *crcOut, uint64_t *usizeOut, uint64_t *csizeOut,
                  char *err, int errlen);

int fp_crc32_file(const char *path, uint32_t *crcOut, uint64_t *sizeOut);

typedef struct fp_zipwriter fp_zipwriter;

fp_zipwriter *fp_zipwriter_open(const char *path);

int fp_zipwriter_add_raw(fp_zipwriter *writer, const char *name, int method,
                         uint32_t crc, uint64_t uncompressedSize,
                         int srcFd, uint64_t srcOffset, uint64_t compressedSize,
                         uint32_t mode, int64_t mtime);

int fp_zipwriter_add_file(fp_zipwriter *writer, const char *name, const char *srcPath,
                          uint32_t mode, int64_t mtime, int level);

int fp_zipwriter_add_data(fp_zipwriter *writer, const char *name, const void *bytes, int length,
                          uint32_t mode, int64_t mtime);

int fp_zipwriter_add_dir(fp_zipwriter *writer, const char *name, uint32_t mode, int64_t mtime);

int fp_zipwriter_close(fp_zipwriter *writer, char *err, int errlen);

void fp_zipwriter_abort(fp_zipwriter *writer);

int fp_count_targets(const char *appDir, int64_t *bytes);

int fp_exec_memory_available(void);

int fp_decrypt_tree(const char *appDir,
                    fp_progress_cb cb,
                    fp_line_cb line,
                    fp_cancel_cb shouldCancel,
                    void *ctx,
                    int *failed,
                    int *skipped,
                    char *err,
                    int errlen);

int fp_probe_one(const char *path);

#ifdef __cplusplus
}
#endif

#endif
