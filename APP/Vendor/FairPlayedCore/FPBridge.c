#include "FPBridge.h"

#include <sys/mman.h>
#include <errno.h>
#include "fpcore.h"
#include "zipio.h"
#include "zip.h"
#include <time.h>

#include <errno.h>
#include <fts.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdlib.h>
#include <zlib.h>

#define FP_DEFLATE_CHUNK (256 * 1024)

int fp_deflate_fd(const char *srcPath, int outFd, int level,
                  uint32_t *crcOut, uint64_t *usizeOut, uint64_t *csizeOut,
                  char *err, int errlen) {
    if (!srcPath || outFd < 0) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing argument");
        return -1;
    }
    int ifd = open(srcPath, O_RDONLY);
    if (ifd < 0) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "open %s: %s", srcPath, strerror(errno));
        return -1;
    }
    uint8_t *in = malloc(FP_DEFLATE_CHUNK);
    uint8_t *out = malloc(FP_DEFLATE_CHUNK);
    if (!in || !out) {
        free(in); free(out); close(ifd);
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "out of memory");
        return -1;
    }

    z_stream zs; memset(&zs, 0, sizeof zs);
    if (deflateInit2(&zs, level, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        free(in); free(out); close(ifd);
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "deflateInit2 failed");
        return -1;
    }

    uLong checksum = crc32(0, Z_NULL, 0);
    uint64_t usize = 0, csize = 0;
    ssize_t r; int flush = Z_NO_FLUSH; int rc = 0;

    do {
        r = read(ifd, in, FP_DEFLATE_CHUNK);
        if (r < 0) { rc = -1; break; }
        if (r > 0) {
            checksum = crc32(checksum, in, (uInt)r);
            usize += (uint64_t)r;
        }
        zs.next_in = in;
        zs.avail_in = (uInt)r;
        flush = (r == 0) ? Z_FINISH : Z_NO_FLUSH;
        do {
            zs.next_out = out;
            zs.avail_out = FP_DEFLATE_CHUNK;
            if (deflate(&zs, flush) == Z_STREAM_ERROR) { rc = -1; break; }
            size_t produced = FP_DEFLATE_CHUNK - zs.avail_out;
            if (produced > 0) {
                size_t written = 0;
                while (written < produced) {
                    ssize_t w = write(outFd, out + written, produced - written);
                    if (w <= 0) { rc = -1; break; }
                    written += (size_t)w;
                }
                csize += produced;
            }
            if (rc != 0) break;
        } while (zs.avail_out == 0);
    } while (rc == 0 && flush != Z_FINISH);

    deflateEnd(&zs);
    close(ifd);
    free(in);
    free(out);

    if (rc != 0) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "deflate failed");
        return -1;
    }
    if (crcOut) *crcOut = (uint32_t)checksum;
    if (usizeOut) *usizeOut = usize;
    if (csizeOut) *csizeOut = csize;
    return 0;
}

int fp_crc32_file(const char *path, uint32_t *crcOut, uint64_t *sizeOut) {
    if (!path) return -1;
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    uint8_t *buffer = malloc(FP_DEFLATE_CHUNK);
    if (!buffer) { close(fd); return -1; }

    uLong checksum = crc32(0, Z_NULL, 0);
    uint64_t total = 0;
    ssize_t r;
    while ((r = read(fd, buffer, FP_DEFLATE_CHUNK)) > 0) {
        checksum = crc32(checksum, buffer, (uInt)r);
        total += (uint64_t)r;
    }
    int failed = r < 0;
    free(buffer);
    close(fd);
    if (failed) return -1;
    if (crcOut) *crcOut = (uint32_t)checksum;
    if (sizeOut) *sizeOut = total;
    return 0;
}

static void fp_quiet_log(void *ctx, const char *msg) {
    (void)ctx;
    (void)msg;
}

int fp_zip_unpack(const char *ipaPath, const char *destDir, char *err, int errlen) {
    if (!ipaPath || !destDir) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing argument");
        return -1;
    }
    return zip_extract_all(ipaPath, destDir, err, errlen);
}

int fp_zip_pack(const char *srcDir, const char *outPath, char *err, int errlen) {
    if (!srcDir || !outPath) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing argument");
        return -1;
    }
    return zip_create_from_dir(srcDir, outPath, err, errlen);
}

int fp_probe_one(const char *path) {
    if (!path) return -1;
    int modes[] = { FP_MODE_R_CID2 };
    return fp_probe_file(path, modes, 1, fp_quiet_log, NULL);
}

typedef struct {
    fp_progress_cb entry_cb;
    fp_line_cb line_cb;
    fp_cancel_cb cancel_cb;
    void *user;
} fp_tree_ctx_t;

static void tree_log(void *ctx, const char *msg) {
    fp_tree_ctx_t *c = (fp_tree_ctx_t *)ctx;
    if (c && c->line_cb && msg) c->line_cb(c->user, msg);
}

static bool tree_cancel(void *ctx) {
    fp_tree_ctx_t *c = (fp_tree_ctx_t *)ctx;
    if (c && c->cancel_cb) return c->cancel_cb(c->user);
    return false;
}

static bool skip_subtree(FTS *fts, FTSENT *entry) {
    if (entry->fts_info != FTS_D) return false;
    if (entry->fts_level == 1 && strcmp(entry->fts_name, "Watch") == 0) {
        fts_set(fts, entry, FTS_SKIP);
    }
    return true;
}

int fp_count_targets(const char *appDir, int64_t *bytes) {
    if (bytes) *bytes = 0;
    if (!appDir) return 0;

    char *paths[2] = { (char *)appDir, NULL };
    FTS *fts = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    if (!fts) return 0;

    int count = 0;
    int64_t total = 0;
    FTSENT *entry;
    while ((entry = fts_read(fts)) != NULL) {
        if (skip_subtree(fts, entry)) continue;
        if (entry->fts_info != FTS_F) continue;
        if (!fp_is_macho(entry->fts_path)) continue;
        count++;
        if (entry->fts_statp) total += (int64_t)entry->fts_statp->st_size;
    }
    fts_close(fts);
    if (bytes) *bytes = total;
    return count;
}

int fp_decrypt_tree(const char *appDir,
                    fp_progress_cb cb,
                    fp_line_cb line,
                    fp_cancel_cb shouldCancel,
                    void *ctx,
                    int *failed,
                    int *skipped,
                    char *err,
                    int errlen) {
    if (failed) *failed = 0;
    if (skipped) *skipped = 0;
    if (!appDir) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing app dir");
        return -1;
    }

    fp_tree_ctx_t tree = { cb, line, shouldCancel, ctx };

    char *paths[2] = { (char *)appDir, NULL };
    FTS *fts = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    if (!fts) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "fts_open: %s", strerror(errno));
        return -1;
    }

    size_t baseLen = strlen(appDir);
    int done = 0, fail = 0, skip = 0;
    FTSENT *entry;

    while ((entry = fts_read(fts)) != NULL) {
        if (shouldCancel && shouldCancel(ctx)) { done = -2; break; }
        if (skip_subtree(fts, entry)) continue;
        if (entry->fts_info != FTS_F) continue;
        if (!fp_is_macho(entry->fts_path)) continue;

        const char *rel = entry->fts_path + baseLen;
        while (*rel == '/') rel++;

        int64_t size = entry->fts_statp ? (int64_t)entry->fts_statp->st_size : 0;

        if (line) line(ctx, rel);

        char tmp[PATH_MAX];
        int n = snprintf(tmp, sizeof tmp, "%s.fpdec", entry->fts_path);
        if (n <= 0 || (size_t)n >= sizeof tmp) {
            fail++;
            if (cb) cb(ctx, rel, -1, size);
            continue;
        }

        int r = fp_decrypt_file(entry->fts_path, tmp, tree_log, tree_cancel, &tree);
        if (r == 0) {
            if (rename(tmp, entry->fts_path) == 0) done++;
            else { unlink(tmp); fail++; if (cb) cb(ctx, rel, -1, size); continue; }
            if (cb) cb(ctx, rel, 0, size);
        } else if (r == -2) {
            unlink(tmp);
            done = -2;
            break;
        } else {
            unlink(tmp);
            if (r == 1) { skip++; if (cb) cb(ctx, rel, 1, size); }
            else { fail++; if (cb) cb(ctx, rel, -1, size); }
        }
    }

    fts_close(fts);
    if (failed) *failed = fail;
    if (skipped) *skipped = skip;
    if (done == -2) return -2;
    return done;
}

int fp_exec_memory_available(void) {
    void *p = mmap(NULL, 0x4000, PROT_READ | PROT_WRITE | PROT_EXEC,
                   MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p != MAP_FAILED) { munmap(p, 0x4000); return 1; }
    p = mmap(NULL, 0x4000, PROT_READ | PROT_WRITE | PROT_EXEC,
             MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
    if (p != MAP_FAILED) { munmap(p, 0x4000); return 1; }
    return 0;
}

struct fp_zipwriter {
    zipFile file;
    int failed;
};

static void fp_zipwriter_set_time(zip_fileinfo *info, int64_t mtime) {
    time_t raw = (time_t)mtime;
    struct tm value;
    if (mtime <= 0 || localtime_r(&raw, &value) == NULL) {
        info->tmz_date.tm_year = 1980;
        info->tmz_date.tm_mon = 0;
        info->tmz_date.tm_mday = 1;
        info->tmz_date.tm_hour = 0;
        info->tmz_date.tm_min = 0;
        info->tmz_date.tm_sec = 0;
        return;
    }
    int year = value.tm_year + 1900;
    if (year < 1980) year = 1980;
    if (year > 2044) year = 2044;
    info->tmz_date.tm_year = year;
    info->tmz_date.tm_mon = value.tm_mon;
    info->tmz_date.tm_mday = value.tm_mday;
    info->tmz_date.tm_hour = value.tm_hour;
    info->tmz_date.tm_min = value.tm_min;
    info->tmz_date.tm_sec = value.tm_sec;
}

static int fp_zipwriter_begin(fp_zipwriter *writer, const char *name, int method, int raw,
                              int level, uint32_t mode, int64_t mtime, int isDirectory) {
    if (!writer || writer->failed) return -1;
    zip_fileinfo info;
    memset(&info, 0, sizeof info);
    fp_zipwriter_set_time(&info, mtime);
    info.external_fa = ((uint32_t)mode << 16) | (isDirectory ? 0x10 : 0);
    int status = zipOpenNewFileInZip4_64(
        writer->file, name, &info,
        NULL, 0, NULL, 0, NULL,
        method, level, raw,
        -MAX_WBITS, 8, Z_DEFAULT_STRATEGY,
        NULL, 0, 0x031E, 0, 1
    );
    if (status != ZIP_OK) {
        writer->failed = 1;
        return -1;
    }
    return 0;
}

fp_zipwriter *fp_zipwriter_open(const char *path) {
    if (!path) return NULL;
    zipFile file = zipOpen64(path, APPEND_STATUS_CREATE);
    if (!file) return NULL;
    fp_zipwriter *writer = calloc(1, sizeof(*writer));
    if (!writer) { zipClose(file, NULL); return NULL; }
    writer->file = file;
    return writer;
}

int fp_zipwriter_add_raw(fp_zipwriter *writer, const char *name, int method,
                         uint32_t crc, uint64_t uncompressedSize,
                         int srcFd, uint64_t srcOffset, uint64_t compressedSize,
                         uint32_t mode, int64_t mtime) {
    if (!writer || !name || srcFd < 0) return -1;
    if (fp_zipwriter_begin(writer, name, method, 1, 1, mode, mtime, 0) != 0) return -1;

    uint8_t *buffer = malloc(FP_DEFLATE_CHUNK);
    if (!buffer) { writer->failed = 1; return -1; }

    uint64_t remaining = compressedSize;
    uint64_t offset = srcOffset;
    while (remaining > 0) {
        size_t want = (size_t)(remaining < FP_DEFLATE_CHUNK ? remaining : FP_DEFLATE_CHUNK);
        ssize_t got = pread(srcFd, buffer, want, (off_t)offset);
        if (got <= 0) { free(buffer); writer->failed = 1; return -1; }
        if (zipWriteInFileInZip(writer->file, buffer, (unsigned)got) != ZIP_OK) {
            free(buffer);
            writer->failed = 1;
            return -1;
        }
        remaining -= (uint64_t)got;
        offset += (uint64_t)got;
    }
    free(buffer);

    if (zipCloseFileInZipRaw64(writer->file, uncompressedSize, (uLong)crc) != ZIP_OK) {
        writer->failed = 1;
        return -1;
    }
    return 0;
}

int fp_zipwriter_add_file(fp_zipwriter *writer, const char *name, const char *srcPath,
                          uint32_t mode, int64_t mtime, int level) {
    if (!writer || !name || !srcPath) return -1;
    int fd = open(srcPath, O_RDONLY);
    if (fd < 0) return -1;
    if (fp_zipwriter_begin(writer, name, Z_DEFLATED, 0, level, mode, mtime, 0) != 0) {
        close(fd);
        return -1;
    }

    uint8_t *buffer = malloc(FP_DEFLATE_CHUNK);
    if (!buffer) { close(fd); writer->failed = 1; return -1; }

    int status = 0;
    ssize_t got;
    while ((got = read(fd, buffer, FP_DEFLATE_CHUNK)) > 0) {
        if (zipWriteInFileInZip(writer->file, buffer, (unsigned)got) != ZIP_OK) { status = -1; break; }
    }
    if (got < 0) status = -1;

    free(buffer);
    close(fd);
    if (status != 0) { writer->failed = 1; return -1; }
    if (zipCloseFileInZip(writer->file) != ZIP_OK) { writer->failed = 1; return -1; }
    return 0;
}

int fp_zipwriter_add_data(fp_zipwriter *writer, const char *name, const void *bytes, int length,
                          uint32_t mode, int64_t mtime) {
    if (!writer || !name || length < 0) return -1;
    if (fp_zipwriter_begin(writer, name, 0, 0, 1, mode, mtime, 0) != 0) return -1;
    if (length > 0 && zipWriteInFileInZip(writer->file, bytes, (unsigned)length) != ZIP_OK) {
        writer->failed = 1;
        return -1;
    }
    if (zipCloseFileInZip(writer->file) != ZIP_OK) { writer->failed = 1; return -1; }
    return 0;
}

int fp_zipwriter_add_dir(fp_zipwriter *writer, const char *name, uint32_t mode, int64_t mtime) {
    if (!writer || !name) return -1;
    if (fp_zipwriter_begin(writer, name, 0, 0, 1, mode, mtime, 1) != 0) return -1;
    if (zipCloseFileInZip(writer->file) != ZIP_OK) { writer->failed = 1; return -1; }
    return 0;
}

int fp_zipwriter_close(fp_zipwriter *writer, char *err, int errlen) {
    if (!writer) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing writer");
        return -1;
    }
    int status = writer->failed ? -1 : 0;
    if (zipClose(writer->file, NULL) != ZIP_OK) status = -1;
    free(writer);
    if (status != 0 && err && errlen > 0) snprintf(err, (size_t)errlen, "zip close failed");
    return status;
}

void fp_zipwriter_abort(fp_zipwriter *writer) {
    if (!writer) return;
    zipClose(writer->file, NULL);
    free(writer);
}
