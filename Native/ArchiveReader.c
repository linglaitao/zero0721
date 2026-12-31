#include "ArchiveReader.h"
#include <archive.h>
#include <archive_entry.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

struct ZRReader { struct archive *archive; };

static int contains(const char *text, const char *word) {
    if (!text) return 0;
    for (; *text; text++) if (!strncasecmp(text, word, strlen(word))) return 1;
    return 0;
}

static int failure(struct archive *a) {
    const char *reason = archive_error_string(a);
    if (archive_read_has_encrypted_entries(a) == 1 || contains(reason, "encrypt") ||
        contains(reason, "passphrase") || contains(reason, "password")) return ZR_ENCRYPTED;
    if (contains(reason, "volume") || contains(reason, "split")) return ZR_SPLIT;
    if (contains(reason, "unsupported") || contains(reason, "not supported")) return ZR_UNSUPPORTED;
    return ZR_INVALID;
}

int zr_open(const char *path, ZRReader **out) {
    *out = NULL;
    struct archive *a = archive_read_new();
    if (!a) return ZR_INVALID;
    archive_read_support_filter_none(a);
    archive_read_support_format_7zip(a);
    archive_read_support_format_rar(a);
    archive_read_support_format_rar5(a);
    if (archive_read_open_filename(a, path, 65536) != ARCHIVE_OK) {
        int result = failure(a);
        archive_read_free(a);
        return result;
    }
    *out = malloc(sizeof(ZRReader));
    if (!*out) { archive_read_free(a); return ZR_INVALID; }
    (*out)->archive = a;
    return 0;
}

int zr_next(ZRReader *reader, const char **name, int64_t *size) {
    struct archive *a = reader->archive;
    struct archive_entry *entry = NULL;
    int status = archive_read_next_header(a, &entry);
    if (status == ARCHIVE_EOF) return ZR_END;
    if (status != ARCHIVE_OK || !entry) return failure(a);
    if (archive_entry_is_encrypted(entry)) return ZR_ENCRYPTED;
    int type = archive_entry_filetype(entry);
    if (archive_entry_symlink(entry) || archive_entry_hardlink(entry) ||
        (type != AE_IFREG && type != AE_IFDIR)) return ZR_UNSAFE;
    *name = archive_entry_pathname_utf8(entry);
    if (!*name || !**name) return ZR_FILENAME;
    *size = archive_entry_size(entry);
    if (*size < 0 || (type == AE_IFREG && !archive_entry_size_is_set(entry))) return ZR_INVALID;
    return type == AE_IFDIR ? ZR_DIRECTORY : ZR_FILE;
}

int zr_read(ZRReader *reader, void *buffer, size_t capacity) {
    la_ssize_t count = archive_read_data(reader->archive, buffer, capacity);
    return count < 0 ? failure(reader->archive) : (int)count;
}

void zr_close(ZRReader *reader) {
    if (reader) { archive_read_free(reader->archive); free(reader); }
}
