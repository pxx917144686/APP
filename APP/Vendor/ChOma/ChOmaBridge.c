#include "ChOmaBridge.h"
#include "Fat.h"
#include "MachO.h"
#include "CSBlob.h"
#include "CodeDirectory.h"
#include "MemoryStream.h"
#include "MachOLoadCommand.h"
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#include <stdarg.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <limits.h>
#include <sys/stat.h>
#include <mach-o/loader.h>
#include <mach-o/fat.h>
#include <libkern/OSByteOrder.h>

#define CHOMA_PLATFORM_IOS 2
#define CHOMA_HASHTYPE_SHA256 2
#define CHOMA_PAGE_SIZE 0x4000

static char g_error[512];

static int choma_fail(int code, const char *format, ...)
{
    va_list args;
    va_start(args, format);
    vsnprintf(g_error, sizeof(g_error), format, args);
    va_end(args);
    return code;
}

const char *choma_last_error(void)
{
    return g_error;
}

static uint64_t choma_align(uint64_t value, uint64_t alignment)
{
    uint64_t mask = alignment - 1;
    return (value + mask) & ~mask;
}

static MachO *choma_slice_at(Fat *fat, int32_t index)
{
    if (!fat || fat->slicesCount == 0) return NULL;
    if (index >= 0) {
        if ((uint32_t)index >= fat->slicesCount) return NULL;
        return fat->slices[index];
    }
    MachO *arm64e = NULL;
    MachO *arm64eX1 = NULL;
    MachO *arm64 = NULL;
    for (uint32_t i = 0; i < fat->slicesCount; i++) {
        MachO *slice = fat->slices[i];
        if (!slice) continue;
        if (slice->archDescriptor.cputype != CPU_TYPE_ARM64) continue;
        uint32_t subtype = (uint32_t)slice->archDescriptor.cpusubtype & 0xFF;
        if (subtype == CPU_SUBTYPE_ARM64E) {
            if (!arm64e) arm64e = slice;
        } else if (subtype == 12) {
            if (!arm64eX1) arm64eX1 = slice;
        } else if (!arm64) {
            arm64 = slice;
        }
    }
    if (arm64e) return arm64e;
    if (arm64eX1) return arm64eX1;
    if (arm64) return arm64;
    return fat->slices[0];
}

static MachO *choma_pick_slice(Fat *fat)
{
    return choma_slice_at(fat, -1);
}

typedef int (*choma_slice_op)(const char *path, void *context);

typedef struct {
    uint32_t cpuType;
    uint32_t cpuSubType;
    uint64_t offset;
    uint64_t size;
    uint32_t align;
} choma_arch_entry;

static int choma_copy_range(int sourceFd, uint64_t sourceOffset, int targetFd, uint64_t count)
{
    uint8_t buffer[65536];
    uint64_t remaining = count;
    uint64_t cursor = sourceOffset;
    while (remaining > 0) {
        size_t chunk = remaining > sizeof(buffer) ? sizeof(buffer) : (size_t)remaining;
        ssize_t got = pread(sourceFd, buffer, chunk, (off_t)cursor);
        if (got <= 0) return -1;
        size_t written = 0;
        while (written < (size_t)got) {
            ssize_t put = write(targetFd, buffer + written, (size_t)got - written);
            if (put <= 0) return -1;
            written += (size_t)put;
        }
        cursor += (uint64_t)got;
        remaining -= (uint64_t)got;
    }
    return 0;
}

static int choma_write_zeros(int fd, uint64_t count)
{
    uint8_t zeros[4096] = {0};
    uint64_t remaining = count;
    while (remaining > 0) {
        size_t chunk = remaining > sizeof(zeros) ? sizeof(zeros) : (size_t)remaining;
        ssize_t put = write(fd, zeros, chunk);
        if (put <= 0) return -1;
        remaining -= (uint64_t)put;
    }
    return 0;
}

static int choma_temp_path(char *out, size_t size)
{
    const char *dir = getenv("TMPDIR");
    if (!dir || dir[0] == 0) dir = "/tmp";
    int written = snprintf(out, size, "%s/choma-XXXXXX", dir);
    if (written <= 0 || (size_t)written >= size) return -1;
    return 0;
}

static int choma_apply_slice_op(const char *path, int32_t sliceIndex, choma_slice_op op, void *context)
{
    Fat *fat = fat_init_from_path(path);
    if (!fat) return choma_fail(choma_error_open, "unable to open %s", path);
    uint32_t count = fat->slicesCount;
    int32_t index = sliceIndex;
    if (index < 0) {
        MachO *preferred = choma_pick_slice(fat);
        index = 0;
        for (uint32_t i = 0; i < count; i++) {
            if (fat->slices[i] == preferred) {
                index = (int32_t)i;
                break;
            }
        }
    }
    if ((uint32_t)index >= count || !fat->slices[index]) {
        fat_free(fat);
        return choma_fail(choma_error_argument, "slice index out of range");
    }

    choma_arch_entry *entries = calloc(count, sizeof(choma_arch_entry));
    uint64_t *originalOffsets = calloc(count, sizeof(uint64_t));
    if (!entries || !originalOffsets) {
        free(entries);
        free(originalOffsets);
        fat_free(fat);
        return choma_fail(choma_error_memory, "out of memory");
    }
    bool needsRebuild = count > 1 || fat->slices[index]->archDescriptor.offset != 0;
    for (uint32_t i = 0; i < count; i++) {
        MachO *slice = fat->slices[i];
        if (!slice) {
            free(entries);
            free(originalOffsets);
            fat_free(fat);
            return choma_fail(choma_error_argument, "fat contains unreadable slice");
        }
        entries[i].cpuType = (uint32_t)slice->archDescriptor.cputype;
        entries[i].cpuSubType = (uint32_t)slice->archDescriptor.cpusubtype;
        entries[i].offset = slice->archDescriptor.offset;
        entries[i].size = slice->archDescriptor.size;
        entries[i].align = slice->archDescriptor.align;
        originalOffsets[i] = slice->archDescriptor.offset;
    }
    fat_free(fat);

    if (!needsRebuild) {
        free(entries);
        free(originalOffsets);
        return op(path, context);
    }

    char sliceTemplate[PATH_MAX];
    if (choma_temp_path(sliceTemplate, sizeof(sliceTemplate)) != 0) {
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "unable to prepare temporary file");
    }
    int sliceFd = mkstemp(sliceTemplate);
    if (sliceFd < 0) {
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "unable to create temporary slice: %s", strerror(errno));
    }

    int sourceFd = open(path, O_RDONLY);
    if (sourceFd < 0) {
        close(sliceFd);
        unlink(sliceTemplate);
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_open, "unable to open %s", path);
    }
    int result = choma_copy_range(sourceFd, entries[index].offset, sliceFd, entries[index].size);
    close(sourceFd);
    close(sliceFd);
    if (result != 0) {
        unlink(sliceTemplate);
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "unable to extract slice");
    }

    result = op(sliceTemplate, context);
    if (result != choma_ok) {
        unlink(sliceTemplate);
        free(entries);
        free(originalOffsets);
        return result;
    }

    struct stat sourceStat;
    mode_t mode = 0644;
    if (stat(path, &sourceStat) == 0) mode = sourceStat.st_mode & 07777;

    struct stat sliceStat;
    if (stat(sliceTemplate, &sliceStat) != 0) {
        unlink(sliceTemplate);
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "unable to inspect rewritten slice");
    }
    entries[index].size = (uint64_t)sliceStat.st_size;

    bool wide = false;
    for (uint32_t i = 0; i < count; i++) {
        if (entries[i].size > 0xFFFFFFFF || entries[i].offset > 0xFFFFFFFF) wide = true;
    }

    char fatTemplate[PATH_MAX];
    if (snprintf(fatTemplate, sizeof(fatTemplate), "%s.choma-XXXXXX", path) >= (int)sizeof(fatTemplate)) {
        unlink(sliceTemplate);
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "path too long");
    }
    int fatFd = mkstemp(fatTemplate);
    if (fatFd < 0) {
        unlink(sliceTemplate);
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "unable to create temporary fat file: %s", strerror(errno));
    }

    uint32_t headerSize = (uint32_t)(sizeof(struct fat_header) + (uint64_t)count * (wide ? sizeof(struct fat_arch_64) : sizeof(struct fat_arch)));
    uint64_t cursor = choma_align(headerSize, CHOMA_PAGE_SIZE);
    for (uint32_t i = 0; i < count; i++) {
        uint64_t alignment = 1ULL << (entries[i].align > 24 ? 24 : entries[i].align);
        if (alignment < 4096) alignment = 4096;
        cursor = choma_align(cursor, alignment);
        entries[i].offset = cursor;
        cursor += entries[i].size;
    }
    uint64_t totalSize = entries[count - 1].offset + entries[count - 1].size;

    struct fat_header header;
    header.magic = OSSwapHostToBigInt32(wide ? FAT_MAGIC_64 : FAT_MAGIC);
    header.nfat_arch = OSSwapHostToBigInt32(count);
    result = 0;
    if (write(fatFd, &header, sizeof(header)) != (ssize_t)sizeof(header)) result = -1;
    for (uint32_t i = 0; i < count && result == 0; i++) {
        if (wide) {
            struct fat_arch_64 arch;
            memset(&arch, 0, sizeof(arch));
            arch.cputype = (cpu_type_t)OSSwapHostToBigInt32(entries[i].cpuType);
            arch.cpusubtype = (cpu_subtype_t)OSSwapHostToBigInt32(entries[i].cpuSubType);
            arch.offset = OSSwapHostToBigInt64(entries[i].offset);
            arch.size = OSSwapHostToBigInt64(entries[i].size);
            arch.align = OSSwapHostToBigInt32(entries[i].align);
            if (write(fatFd, &arch, sizeof(arch)) != (ssize_t)sizeof(arch)) result = -1;
        } else {
            struct fat_arch arch;
            memset(&arch, 0, sizeof(arch));
            arch.cputype = (cpu_type_t)OSSwapHostToBigInt32(entries[i].cpuType);
            arch.cpusubtype = (cpu_subtype_t)OSSwapHostToBigInt32(entries[i].cpuSubType);
            arch.offset = OSSwapHostToBigInt32((uint32_t)entries[i].offset);
            arch.size = OSSwapHostToBigInt32((uint32_t)entries[i].size);
            arch.align = OSSwapHostToBigInt32(entries[i].align);
            if (write(fatFd, &arch, sizeof(arch)) != (ssize_t)sizeof(arch)) result = -1;
        }
    }
    if (result == 0) {
        if (choma_write_zeros(fatFd, choma_align(headerSize, CHOMA_PAGE_SIZE) - headerSize) != 0) result = -1;
    }

    int originalFd = -1;
    int newSliceFd = -1;
    for (uint32_t i = 0; i < count && result == 0; i++) {
        uint64_t position = lseek(fatFd, 0, SEEK_CUR);
        if (position > entries[i].offset) {
            result = -1;
            break;
        }
        if (choma_write_zeros(fatFd, entries[i].offset - position) != 0) {
            result = -1;
            break;
        }
        if ((int32_t)i == index) {
            if (newSliceFd < 0) newSliceFd = open(sliceTemplate, O_RDONLY);
            if (newSliceFd < 0 || choma_copy_range(newSliceFd, 0, fatFd, entries[i].size) != 0) result = -1;
        } else {
            if (originalFd < 0) originalFd = open(path, O_RDONLY);
            if (originalFd < 0 || choma_copy_range(originalFd, originalOffsets[i], fatFd, entries[i].size) != 0) result = -1;
        }
    }
    if (originalFd >= 0) close(originalFd);
    if (newSliceFd >= 0) close(newSliceFd);

    if (result == 0 && ftruncate(fatFd, (off_t)totalSize) != 0) result = -1;
    if (result == 0) fchmod(fatFd, mode);
    close(fatFd);
    unlink(sliceTemplate);

    if (result != 0) {
        unlink(fatTemplate);
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "unable to rebuild fat binary");
    }
    if (rename(fatTemplate, path) != 0) {
        unlink(fatTemplate);
        free(entries);
        free(originalOffsets);
        return choma_fail(choma_error_write, "unable to replace %s: %s", path, strerror(errno));
    }
    free(entries);
    free(originalOffsets);
    return choma_ok;
}

static int choma_read_header(MachO *macho, struct mach_header_64 *header)
{
    if (!macho || macho->is32Bit) return choma_fail(choma_error_format, "32-bit mach-o is not supported");
    if (macho_read_at_offset(macho, 0, sizeof(*header), header) != 0) {
        return choma_fail(choma_error_format, "unable to read mach header");
    }
    if (header->magic != MH_MAGIC_64) {
        return choma_fail(choma_error_format, "unsupported mach header magic 0x%x", header->magic);
    }
    return choma_ok;
}

static uint64_t choma_first_data_offset(MachO *macho, uint64_t headerEnd)
{
    __block uint64_t best = UINT64_MAX;
    macho_enumerate_load_commands(macho, ^(struct load_command loadCommand, uint64_t offset, void *cmd, bool *stop) {
        switch (loadCommand.cmd) {
            case LC_SEGMENT_64: {
                struct segment_command_64 *segment = (struct segment_command_64 *)cmd;
                if (segment->filesize > 0 && segment->fileoff >= headerEnd && segment->fileoff < best) {
                    best = segment->fileoff;
                }
                struct section_64 *sections = (struct section_64 *)((uint8_t *)cmd + sizeof(struct segment_command_64));
                if ((uint64_t)segment->nsects * sizeof(struct section_64) + sizeof(struct segment_command_64) > loadCommand.cmdsize) {
                    break;
                }
                for (uint32_t i = 0; i < segment->nsects; i++) {
                    uint64_t sectionOffset = sections[i].offset;
                    if (sections[i].size > 0 && sectionOffset >= headerEnd && sectionOffset < best) {
                        best = sectionOffset;
                    }
                }
                break;
            }
            case LC_SYMTAB: {
                struct symtab_command *symtab = (struct symtab_command *)cmd;
                if (symtab->nsyms > 0 && symtab->symoff >= headerEnd && symtab->symoff < best) best = symtab->symoff;
                if (symtab->strsize > 0 && symtab->stroff >= headerEnd && symtab->stroff < best) best = symtab->stroff;
                break;
            }
            case LC_DYSYMTAB: {
                struct dysymtab_command *dysymtab = (struct dysymtab_command *)cmd;
                if (dysymtab->tocoff > 0 && dysymtab->tocoff < best) best = dysymtab->tocoff;
                if (dysymtab->modtaboff > 0 && dysymtab->modtaboff < best) best = dysymtab->modtaboff;
                if (dysymtab->extrefsymoff > 0 && dysymtab->extrefsymoff < best) best = dysymtab->extrefsymoff;
                if (dysymtab->indirectsymoff > 0 && dysymtab->indirectsymoff < best) best = dysymtab->indirectsymoff;
                if (dysymtab->extreloff > 0 && dysymtab->extreloff < best) best = dysymtab->extreloff;
                if (dysymtab->locreloff > 0 && dysymtab->locreloff < best) best = dysymtab->locreloff;
                break;
            }
            case LC_DYLD_INFO:
            case LC_DYLD_INFO_ONLY: {
                struct dyld_info_command *info = (struct dyld_info_command *)cmd;
                uint32_t offsets[] = {
                    info->rebase_off, info->bind_off, info->weak_bind_off,
                    info->lazy_bind_off, info->export_off
                };
                uint32_t sizes[] = {
                    info->rebase_size, info->bind_size, info->weak_bind_size,
                    info->lazy_bind_size, info->export_size
                };
                for (int i = 0; i < 5; i++) {
                    if (sizes[i] > 0 && offsets[i] >= headerEnd && offsets[i] < best) best = offsets[i];
                }
                break;
            }
            case LC_FUNCTION_STARTS:
            case LC_DATA_IN_CODE:
            case LC_CODE_SIGNATURE:
            case LC_DYLD_EXPORTS_TRIE:
            case LC_DYLD_CHAINED_FIXUPS: {
                struct linkedit_data_command *data = (struct linkedit_data_command *)cmd;
                if (data->datasize > 0 && data->dataoff >= headerEnd && data->dataoff < best) best = data->dataoff;
                break;
            }
            case LC_ENCRYPTION_INFO:
            case LC_ENCRYPTION_INFO_64: {
                struct encryption_info_command *info = (struct encryption_info_command *)cmd;
                if (info->cryptsize > 0 && info->cryptoff >= headerEnd && info->cryptoff < best) best = info->cryptoff;
                break;
            }
            default:
                break;
        }
    });
    return best == UINT64_MAX ? headerEnd : best;
}

static int choma_remove_load_command(MachO *macho, uint64_t commandOffset, uint32_t commandSize, struct mach_header_64 *header)
{
    uint64_t headerEnd = sizeof(struct mach_header_64) + header->sizeofcmds;
    if (commandOffset < sizeof(struct mach_header_64) || commandOffset + commandSize > headerEnd) {
        return choma_fail(choma_error_format, "load command out of range");
    }
    uint64_t tailLength = headerEnd - (commandOffset + commandSize);
    if (tailLength > 0) {
        uint8_t *tail = malloc((size_t)tailLength);
        if (!tail) return choma_fail(choma_error_memory, "out of memory");
        if (macho_read_at_offset(macho, commandOffset + commandSize, (size_t)tailLength, tail) != 0) {
            free(tail);
            return choma_fail(choma_error_format, "unable to read load command tail");
        }
        int writeResult = macho_write_at_offset(macho, commandOffset, (size_t)tailLength, tail);
        free(tail);
        if (writeResult != 0) return choma_fail(choma_error_write, "unable to shift load commands");
    }
    uint8_t *zeros = calloc(1, commandSize);
    if (!zeros) return choma_fail(choma_error_memory, "out of memory");
    macho_write_at_offset(macho, headerEnd - commandSize, commandSize, zeros);
    free(zeros);

    header->ncmds -= 1;
    header->sizeofcmds -= commandSize;
    if (macho_write_at_offset(macho, 0, sizeof(*header), header) != 0) {
        return choma_fail(choma_error_write, "unable to update mach header");
    }
    macho->machHeader.ncmds = header->ncmds;
    macho->machHeader.sizeofcmds = header->sizeofcmds;
    return choma_ok;
}

int choma_inspect(const char *path, choma_slice_info *outSlices, uint32_t capacity, uint32_t *outCount)
{
    if (!path || !outSlices || capacity == 0) return choma_fail(choma_error_argument, "invalid arguments");
    Fat *fat = fat_init_from_path(path);
    if (!fat) return choma_fail(choma_error_open, "unable to open %s", path);
    uint32_t total = fat->slicesCount;
    if (outCount) *outCount = total;
    uint32_t limit = total < capacity ? total : capacity;
    memset(outSlices, 0, sizeof(choma_slice_info) * capacity);
    for (uint32_t i = 0; i < limit; i++) {
        MachO *slice = fat->slices[i];
        if (!slice) continue;
        choma_slice_info *info = &outSlices[i];
        struct mach_header *header = macho_get_mach_header(slice);
        info->cpuType = (uint32_t)header->cputype;
        info->cpuSubType = (uint32_t)header->cpusubtype;
        info->fileType = (uint32_t)header->filetype;
        info->commandCount = (uint32_t)header->ncmds;
        info->encrypted = macho_is_encrypted(slice);
        uint32_t signatureOffset = 0;
        uint32_t signatureSize = 0;
        if (macho_find_code_signature_bounds(slice, &signatureOffset, &signatureSize) == 0) {
            info->signatureOffset = signatureOffset;
            info->signatureSize = signatureSize;
            info->signedBinary = signatureSize > 0;
        }
        macho_enumerate_load_commands(slice, ^(struct load_command loadCommand, uint64_t offset, void *cmd, bool *stop) {
            if (loadCommand.cmd == LC_BUILD_VERSION) {
                struct build_version_command *build = (struct build_version_command *)cmd;
                info->buildVersion = true;
                info->platform = build->platform;
                info->minOS = build->minos;
                info->sdk = build->sdk;
                *stop = true;
            } else if (loadCommand.cmd == LC_VERSION_MIN_IPHONEOS || loadCommand.cmd == LC_VERSION_MIN_MACOSX || loadCommand.cmd == LC_VERSION_MIN_TVOS || loadCommand.cmd == LC_VERSION_MIN_WATCHOS) {
                struct version_min_command *version = (struct version_min_command *)cmd;
                info->platform = CHOMA_PLATFORM_IOS;
                info->minOS = version->version;
                info->sdk = version->sdk;
            }
        });
    }
    fat_free(fat);
    return choma_ok;
}

int choma_signature(const char *path, int32_t sliceIndex, choma_signature_info *out)
{
    if (!path || !out) return choma_fail(choma_error_argument, "invalid arguments");
    memset(out, 0, sizeof(*out));
    Fat *fat = fat_init_from_path(path);
    if (!fat) return choma_fail(choma_error_open, "unable to open %s", path);
    MachO *slice = choma_slice_at(fat, sliceIndex);
    if (!slice) {
        fat_free(fat);
        return choma_fail(choma_error_format, "no mach-o slice found");
    }
    CS_SuperBlob *superblob = macho_read_code_signature(slice);
    if (!superblob) {
        fat_free(fat);
        return choma_fail(choma_error_no_signature, "binary is not signed");
    }
    CS_DecodedSuperBlob *decoded = csd_superblob_decode(superblob);
    if (!decoded) {
        free(superblob);
        fat_free(fat);
        return choma_fail(choma_error_format, "unable to decode code signature");
    }
    out->present = true;
    CS_DecodedBlob *cmsBlob = csd_superblob_find_blob(decoded, CSSLOT_SIGNATURESLOT, NULL);
    out->hasCMS = cmsBlob != NULL && csd_blob_get_size(cmsBlob) > sizeof(CS_GenericBlob);
    out->hasEntitlements = csd_superblob_find_blob(decoded, CSSLOT_ENTITLEMENTS, NULL) != NULL;
    out->hasDEREntitlements = csd_superblob_find_blob(decoded, CSSLOT_DER_ENTITLEMENTS, NULL) != NULL;
    int hashType = 0;
    if (csd_superblob_calculate_best_cdhash(decoded, out->cdhash, &hashType) == 0) {
        out->hashType = (uint8_t)hashType;
    }
    CS_DecodedBlob *bestDirectory = csd_superblob_find_best_code_directory(decoded);
    if (bestDirectory) {
        out->flags = csd_code_directory_get_flags(bestDirectory);
        char *identifier = csd_code_directory_copy_identifier(bestDirectory, NULL);
        if (identifier) {
            snprintf(out->identifier, sizeof(out->identifier), "%s", identifier);
            free(identifier);
        }
        char *teamID = csd_code_directory_copy_team_id(bestDirectory, NULL);
        if (teamID) {
            snprintf(out->teamID, sizeof(out->teamID), "%s", teamID);
            free(teamID);
        }
    }
    csd_superblob_free(decoded);
    free(superblob);
    fat_free(fat);
    return choma_ok;
}

int choma_dylib_list(const char *path, char **outString)
{
    if (!path || !outString) return choma_fail(choma_error_argument, "invalid arguments");
    *outString = NULL;
    Fat *fat = fat_init_from_path(path);
    if (!fat) return choma_fail(choma_error_open, "unable to open %s", path);
    MachO *slice = choma_pick_slice(fat);
    if (!slice) {
        fat_free(fat);
        return choma_fail(choma_error_format, "no mach-o slice found");
    }
    __block size_t capacity = 4096;
    __block size_t length = 0;
    __block char *buffer = malloc(capacity);
    if (!buffer) {
        fat_free(fat);
        return choma_fail(choma_error_memory, "out of memory");
    }
    buffer[0] = 0;
    __block bool failed = false;
    macho_enumerate_dependencies(slice, ^(const char *dylibPath, uint32_t cmd, struct dylib *dylib, bool *stop) {
        size_t needed = strlen(dylibPath) + 2;
        if (length + needed > capacity) {
            size_t next = capacity * 2 + needed;
            char *grown = realloc(buffer, next);
            if (!grown) {
                failed = true;
                *stop = true;
                return;
            }
            buffer = grown;
            capacity = next;
        }
        if (length > 0) buffer[length++] = '\n';
        memcpy(buffer + length, dylibPath, strlen(dylibPath));
        length += strlen(dylibPath);
        buffer[length] = 0;
    });
    fat_free(fat);
    if (failed) {
        free(buffer);
        return choma_fail(choma_error_memory, "out of memory");
    }
    *outString = buffer;
    return choma_ok;
}

static int choma_strip_thin(const char *path, void *context)
{
    bool *outChanged = (bool *)context;
    if (outChanged) *outChanged = false;
    if (!path) return choma_fail(choma_error_argument, "invalid path");
    MachO *macho = macho_init_for_writing(path);
    if (!macho) return choma_fail(choma_error_open, "unable to open %s for writing", path);
    struct mach_header_64 header;
    int result = choma_read_header(macho, &header);
    if (result != choma_ok) {
        macho_free(macho);
        return result;
    }

    __block uint64_t signatureCommandOffset = 0;
    __block uint32_t signatureCommandSize = 0;
    __block uint32_t signatureOffset = 0;
    __block uint32_t signatureSize = 0;
    __block uint64_t linkeditCommandOffset = 0;
    __block struct segment_command_64 linkedit = {0};
    __block bool linkeditFound = false;

    macho_enumerate_load_commands(macho, ^(struct load_command loadCommand, uint64_t offset, void *cmd, bool *stop) {
        if (loadCommand.cmd == LC_CODE_SIGNATURE) {
            struct linkedit_data_command *data = (struct linkedit_data_command *)cmd;
            signatureCommandOffset = offset;
            signatureCommandSize = loadCommand.cmdsize;
            signatureOffset = data->dataoff;
            signatureSize = data->datasize;
        } else if (loadCommand.cmd == LC_SEGMENT_64) {
            struct segment_command_64 *segment = (struct segment_command_64 *)cmd;
            if (strcmp(segment->segname, "__LINKEDIT") == 0) {
                linkeditCommandOffset = offset;
                memcpy(&linkedit, segment, sizeof(linkedit));
                linkeditFound = true;
            }
        }
    });

    if (signatureCommandSize == 0) {
        macho_free(macho);
        return choma_fail(choma_error_no_signature, "binary has no LC_CODE_SIGNATURE");
    }

    uint64_t fileSize = memory_stream_get_size(macho_get_stream(macho));
    if ((uint64_t)signatureOffset + signatureSize > fileSize) {
        macho_free(macho);
        return choma_fail(choma_error_format, "code signature exceeds file size");
    }

    bool truncate = ((uint64_t)signatureOffset + signatureSize) == fileSize;
    if (!truncate) {
        bool tailEmpty = true;
        uint64_t tailLength = fileSize - ((uint64_t)signatureOffset + signatureSize);
        if (tailLength <= 4096) {
            uint8_t *tail = malloc((size_t)tailLength);
            if (tail) {
                if (macho_read_at_offset(macho, (uint64_t)signatureOffset + signatureSize, (size_t)tailLength, tail) == 0) {
                    for (uint64_t i = 0; i < tailLength; i++) {
                        if (tail[i] != 0) {
                            tailEmpty = false;
                            break;
                        }
                    }
                } else {
                    tailEmpty = false;
                }
                free(tail);
            } else {
                tailEmpty = false;
            }
        } else {
            tailEmpty = false;
        }
        truncate = tailEmpty;
    }

    result = choma_remove_load_command(macho, signatureCommandOffset, signatureCommandSize, &header);
    if (result != choma_ok) {
        macho_free(macho);
        return result;
    }

    if (truncate) {
        if (linkeditFound && signatureOffset > linkedit.fileoff) {
            uint64_t newFileSize = (uint64_t)signatureOffset;
            uint64_t newSegmentSize = newFileSize - linkedit.fileoff;
            linkedit.filesize = newSegmentSize;
            linkedit.vmsize = choma_align(newSegmentSize, CHOMA_PAGE_SIZE);
            if (macho_write_at_offset(macho, linkeditCommandOffset, sizeof(linkedit), &linkedit) != 0) {
                macho_free(macho);
                return choma_fail(choma_error_write, "unable to update __LINKEDIT header");
            }
        }
        if (memory_stream_trim(macho_get_stream(macho), 0, fileSize - signatureOffset) != 0) {
            macho_free(macho);
            return choma_fail(choma_error_write, "unable to truncate code signature");
        }
    }

    macho_free(macho);
    if (outChanged) *outChanged = true;
    return choma_ok;
}

typedef struct {
    const char *dylibPath;
    bool weak;
    bool *changed;
} choma_inject_context;

static int choma_inject_thin(const char *path, void *context)
{
    choma_inject_context *inject = (choma_inject_context *)context;
    const char *dylibPath = inject->dylibPath;
    bool weak = inject->weak;
    bool *outChanged = inject->changed;
    if (outChanged) *outChanged = false;
    if (!path || !dylibPath || dylibPath[0] == 0) return choma_fail(choma_error_argument, "invalid arguments");
    MachO *macho = macho_init_for_writing(path);
    if (!macho) return choma_fail(choma_error_open, "unable to open %s for writing", path);
    struct mach_header_64 header;
    int result = choma_read_header(macho, &header);
    if (result != choma_ok) {
        macho_free(macho);
        return result;
    }

    __block bool exists = false;
    macho_enumerate_load_commands(macho, ^(struct load_command loadCommand, uint64_t offset, void *cmd, bool *stop) {
        if (loadCommand.cmd == LC_LOAD_DYLIB || loadCommand.cmd == LC_LOAD_WEAK_DYLIB || loadCommand.cmd == LC_REEXPORT_DYLIB) {
            struct dylib_command *command = (struct dylib_command *)cmd;
            if (command->dylib.name.offset < loadCommand.cmdsize) {
                const char *name = (const char *)cmd + command->dylib.name.offset;
                if (strcmp(name, dylibPath) == 0) {
                    exists = true;
                    *stop = true;
                }
            }
        }
    });
    if (exists) {
        macho_free(macho);
        return choma_ok;
    }

    uint32_t nameLength = (uint32_t)strlen(dylibPath) + 1;
    uint32_t commandSize = (uint32_t)choma_align(sizeof(struct dylib_command) + nameLength, 8);
    uint64_t headerEnd = sizeof(struct mach_header_64) + header.sizeofcmds;
    uint64_t dataStart = choma_first_data_offset(macho, headerEnd);
    if (dataStart < headerEnd + commandSize) {
        macho_free(macho);
        return choma_fail(choma_error_no_space, "no header padding for a %u byte load command", commandSize);
    }

    uint8_t *buffer = calloc(1, commandSize);
    if (!buffer) {
        macho_free(macho);
        return choma_fail(choma_error_memory, "out of memory");
    }
    struct dylib_command *command = (struct dylib_command *)buffer;
    command->cmd = weak ? LC_LOAD_WEAK_DYLIB : LC_LOAD_DYLIB;
    command->cmdsize = commandSize;
    command->dylib.name.offset = sizeof(struct dylib_command);
    command->dylib.timestamp = 2;
    command->dylib.current_version = 0x10000;
    command->dylib.compatibility_version = 0x10000;
    memcpy(buffer + sizeof(struct dylib_command), dylibPath, nameLength);

    if (macho_write_at_offset(macho, headerEnd, commandSize, buffer) != 0) {
        free(buffer);
        macho_free(macho);
        return choma_fail(choma_error_write, "unable to write load command");
    }
    free(buffer);

    header.ncmds += 1;
    header.sizeofcmds += commandSize;
    if (macho_write_at_offset(macho, 0, sizeof(header), &header) != 0) {
        macho_free(macho);
        return choma_fail(choma_error_write, "unable to update mach header");
    }
    macho->machHeader.ncmds = header.ncmds;
    macho->machHeader.sizeofcmds = header.sizeofcmds;

    macho_free(macho);
    if (outChanged) *outChanged = true;
    return choma_ok;
}

static int choma_remove_thin(const char *path, void *context)
{
    choma_inject_context *inject = (choma_inject_context *)context;
    const char *dylibPath = inject->dylibPath;
    bool *outChanged = inject->changed;
    if (outChanged) *outChanged = false;
    if (!path || !dylibPath) return choma_fail(choma_error_argument, "invalid arguments");
    MachO *macho = macho_init_for_writing(path);
    if (!macho) return choma_fail(choma_error_open, "unable to open %s for writing", path);
    struct mach_header_64 header;
    int result = choma_read_header(macho, &header);
    if (result != choma_ok) {
        macho_free(macho);
        return result;
    }

    __block uint64_t commandOffset = 0;
    __block uint32_t commandSize = 0;
    macho_enumerate_load_commands(macho, ^(struct load_command loadCommand, uint64_t offset, void *cmd, bool *stop) {
        if (loadCommand.cmd == LC_LOAD_DYLIB || loadCommand.cmd == LC_LOAD_WEAK_DYLIB || loadCommand.cmd == LC_REEXPORT_DYLIB) {
            struct dylib_command *command = (struct dylib_command *)cmd;
            if (command->dylib.name.offset < loadCommand.cmdsize) {
                const char *name = (const char *)cmd + command->dylib.name.offset;
                if (strcmp(name, dylibPath) == 0) {
                    commandOffset = offset;
                    commandSize = loadCommand.cmdsize;
                    *stop = true;
                }
            }
        }
    });

    if (commandSize == 0) {
        macho_free(macho);
        return choma_fail(choma_error_not_found, "dylib %s is not linked", dylibPath);
    }

    result = choma_remove_load_command(macho, commandOffset, commandSize, &header);
    macho_free(macho);
    if (result != choma_ok) return result;
    if (outChanged) *outChanged = true;
    return choma_ok;
}

static bool choma_parse_version(const char *text, uint32_t *out)
{
    if (!text || text[0] == 0) return false;
    unsigned major = 0;
    unsigned minor = 0;
    unsigned patch = 0;
    int matched = sscanf(text, "%u.%u.%u", &major, &minor, &patch);
    if (matched < 1) return false;
    if (major > 0xFFFF || minor > 0xFF || patch > 0xFF) return false;
    *out = (major << 16) | (minor << 8) | patch;
    return true;
}

typedef struct {
    uint32_t platform;
    uint32_t minOS;
    uint32_t sdk;
    bool hasMinOS;
    bool hasSDK;
} choma_platform_context;

static int choma_platform_thin(const char *path, void *context)
{
    choma_platform_context *platformContext = (choma_platform_context *)context;
    uint32_t platform = platformContext->platform;
    uint32_t minOSValue = platformContext->minOS;
    uint32_t sdkValue = platformContext->sdk;
    bool hasMinOS = platformContext->hasMinOS;
    bool hasSDK = platformContext->hasSDK;
    if (!path) return choma_fail(choma_error_argument, "invalid path");

    MachO *macho = macho_init_for_writing(path);
    if (!macho) return choma_fail(choma_error_open, "unable to open %s for writing", path);
    struct mach_header_64 header;
    int result = choma_read_header(macho, &header);
    if (result != choma_ok) {
        macho_free(macho);
        return result;
    }

    __block bool patched = false;
    macho_enumerate_load_commands(macho, ^(struct load_command loadCommand, uint64_t offset, void *cmd, bool *stop) {
        if (loadCommand.cmd == LC_BUILD_VERSION) {
            struct build_version_command *build = (struct build_version_command *)cmd;
            build->platform = platform;
            if (hasMinOS) build->minos = minOSValue;
            if (hasSDK) build->sdk = sdkValue;
            macho_write_at_offset(macho, offset, loadCommand.cmdsize, cmd);
            patched = true;
            *stop = true;
        } else if (loadCommand.cmd == LC_VERSION_MIN_IPHONEOS && platform == CHOMA_PLATFORM_IOS) {
            struct version_min_command *version = (struct version_min_command *)cmd;
            if (hasMinOS) version->version = minOSValue;
            if (hasSDK) version->sdk = sdkValue;
            macho_write_at_offset(macho, offset, loadCommand.cmdsize, cmd);
            patched = true;
            *stop = true;
        }
    });

    macho_free(macho);
    if (!patched) return choma_fail(choma_error_not_found, "binary has no build version load command");
    return choma_ok;
}

int choma_strip_signature(const char *path, int32_t sliceIndex, bool *outChanged)
{
    if (outChanged) *outChanged = false;
    if (!path) return choma_fail(choma_error_argument, "invalid path");
    return choma_apply_slice_op(path, sliceIndex, choma_strip_thin, outChanged);
}

int choma_inject_dylib(const char *path, int32_t sliceIndex, const char *dylibPath, bool weak, bool *outChanged)
{
    if (outChanged) *outChanged = false;
    if (!path || !dylibPath || dylibPath[0] == 0) return choma_fail(choma_error_argument, "invalid arguments");
    choma_inject_context context;
    context.dylibPath = dylibPath;
    context.weak = weak;
    context.changed = outChanged;
    return choma_apply_slice_op(path, sliceIndex, choma_inject_thin, &context);
}

int choma_remove_dylib(const char *path, int32_t sliceIndex, const char *dylibPath, bool *outChanged)
{
    if (outChanged) *outChanged = false;
    if (!path || !dylibPath) return choma_fail(choma_error_argument, "invalid arguments");
    choma_inject_context context;
    context.dylibPath = dylibPath;
    context.weak = false;
    context.changed = outChanged;
    return choma_apply_slice_op(path, sliceIndex, choma_remove_thin, &context);
}

int choma_set_platform(const char *path, int32_t sliceIndex, uint32_t platform, const char *minOS, const char *sdk)
{
    if (!path) return choma_fail(choma_error_argument, "invalid path");
    choma_platform_context context;
    memset(&context, 0, sizeof(context));
    context.platform = platform;
    if (minOS && minOS[0]) {
        if (!choma_parse_version(minOS, &context.minOS)) return choma_fail(choma_error_argument, "invalid minOS %s", minOS);
        context.hasMinOS = true;
    }
    if (sdk && sdk[0]) {
        if (!choma_parse_version(sdk, &context.sdk)) return choma_fail(choma_error_argument, "invalid sdk %s", sdk);
        context.hasSDK = true;
    }
    return choma_apply_slice_op(path, sliceIndex, choma_platform_thin, &context);
}

typedef struct {
    uint8_t cdhash[20];
    uint8_t hashType;
    uint16_t flags;
} choma_trust_cache_entry;

static int choma_entry_compare(const void *left, const void *right)
{
    return memcmp(left, right, 20);
}

static uint32_t choma_trust_cache_entry_size(uint32_t version)
{
    return version >= 2 ? 24 : 22;
}

int choma_trust_cache_build(const uint8_t *cdhashes, uint32_t count, uint32_t version, uint8_t **outBytes, uint32_t *outSize)
{
    if (!cdhashes || count == 0 || !outBytes || !outSize) return choma_fail(choma_error_argument, "invalid arguments");
    if (version < 1 || version > 2) return choma_fail(choma_error_argument, "unsupported trust cache version %u", version);
    uint32_t entrySize = choma_trust_cache_entry_size(version);
    uint64_t total = 24 + (uint64_t)entrySize * count;
    if (total > 0xFFFFFFFF) return choma_fail(choma_error_argument, "trust cache too large");

    uint8_t *bytes = calloc(1, (size_t)total);
    if (!bytes) return choma_fail(choma_error_memory, "out of memory");

    uint32_t header[6];
    header[0] = version;
    arc4random_buf(&header[1], 16);
    header[5] = count;
    memcpy(bytes, header, 24);

    choma_trust_cache_entry *entries = calloc(count, sizeof(choma_trust_cache_entry));
    if (!entries) {
        free(bytes);
        return choma_fail(choma_error_memory, "out of memory");
    }
    for (uint32_t i = 0; i < count; i++) {
        memcpy(entries[i].cdhash, cdhashes + (size_t)i * 20, 20);
        entries[i].hashType = CHOMA_HASHTYPE_SHA256;
        entries[i].flags = 0;
    }
    qsort(entries, count, sizeof(choma_trust_cache_entry), choma_entry_compare);

    for (uint32_t i = 0; i < count; i++) {
        uint8_t *slot = bytes + 24 + (size_t)i * entrySize;
        memcpy(slot, entries[i].cdhash, 20);
        slot[20] = entries[i].hashType;
        slot[21] = (uint8_t)(entries[i].flags & 0xFF);
        if (version >= 2) {
            slot[22] = 0;
            slot[23] = 0;
        }
    }
    free(entries);

    *outBytes = bytes;
    *outSize = (uint32_t)total;
    return choma_ok;
}

int choma_trust_cache_write(const uint8_t *cdhashes, uint32_t count, uint32_t version, const char *outPath)
{
    if (!outPath) return choma_fail(choma_error_argument, "invalid path");
    uint8_t *bytes = NULL;
    uint32_t size = 0;
    int result = choma_trust_cache_build(cdhashes, count, version, &bytes, &size);
    if (result != choma_ok) return result;
    FILE *file = fopen(outPath, "wb");
    if (!file) {
        free(bytes);
        return choma_fail(choma_error_open, "unable to create %s", outPath);
    }
    size_t written = fwrite(bytes, 1, size, file);
    fclose(file);
    free(bytes);
    if (written != size) return choma_fail(choma_error_write, "unable to write trust cache");
    return choma_ok;
}

void choma_free_bytes(void *ptr)
{
    free(ptr);
}
