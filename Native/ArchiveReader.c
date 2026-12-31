#include "ArchiveReader.h"
#include <archive.h>
#include <archive_entry.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

struct ZRReader {
    struct archive *archive;
    char error[512];
};

// Error text for a failed zr_open (no reader to attach it to).
static _Thread_local char open_error[512];

static void remember(char *slot, size_t capacity, const char *reason) {
    snprintf(slot, capacity, "%s", reason ? reason : "");
}

static int contains(const char *text, const char *word) {
    if (!text) return 0;
    for (; *text; text++) if (!strncasecmp(text, word, strlen(word))) return 1;
    return 0;
}

// Classify a libarchive failure, keeping the real error string in `slot`
// so the caller can surface it instead of guessing.
static int failure(struct archive *a, char *slot, size_t capacity) {
    const char *reason = archive_error_string(a);
    remember(slot, capacity, reason);
    if (archive_read_has_encrypted_entries(a) == 1 || contains(reason, "encrypt") ||
        contains(reason, "passphrase") || contains(reason, "password")) return ZR_ENCRYPTED;
    if (contains(reason, "volume") || contains(reason, "split")) return ZR_SPLIT;
    if (contains(reason, "unsupported") || contains(reason, "not supported")) return ZR_UNSUPPORTED;
    return ZR_INVALID;
}

// libarchive converts archive filenames (7z stores UTF-16LE) through the
// process locale. An iOS app that never calls setlocale stays in the "C"
// locale (US-ASCII), so every Chinese/Japanese filename fails conversion
// with ARCHIVE_WARN and a NULL pathname -- which used to be reported as a
// damaged archive. Switch the C locale to UTF-8 once, before any reader
// is created. Only the C library locale is touched; Foundation/Swift
// localization does not use it.
static void ensure_utf8_locale(void) {
    static int done = 0;
    if (done) return;
    done = 1;
    const char *current = setlocale(LC_ALL, NULL);
    if (current && (contains(current, "utf-8") || contains(current, "utf8"))) return;
    if (setlocale(LC_ALL, "en_US.UTF-8")) return;
    if (setlocale(LC_ALL, "C.UTF-8")) return;
    setlocale(LC_ALL, "UTF-8");
}

int zr_open(const char *path, ZRReader **out) {
    *out = NULL;
    open_error[0] = '\0';
    ensure_utf8_locale();
    struct archive *a = archive_read_new();
    if (!a) { remember(open_error, sizeof(open_error), "out of memory"); return ZR_INVALID; }
    archive_read_support_filter_none(a);
    archive_read_support_format_7zip(a);
    archive_read_support_format_rar(a);
    archive_read_support_format_rar5(a);
    int status = archive_read_open_filename(a, path, 65536);
    // ARCHIVE_WARN on open (e.g. a header quirk libarchive recovered from)
    // still yields a usable reader; only hard failures abort.
    if (status != ARCHIVE_OK && status != ARCHIVE_WARN) {
        int result = failure(a, open_error, sizeof(open_error));
        archive_read_free(a);
        return result;
    }
    *out = malloc(sizeof(ZRReader));
    if (!*out) {
        remember(open_error, sizeof(open_error), "out of memory");
        archive_read_free(a);
        return ZR_INVALID;
    }
    (*out)->archive = a;
    remember((*out)->error, sizeof((*out)->error),
             status == ARCHIVE_WARN ? archive_error_string(a) : "");
    return 0;
}

int zr_next(ZRReader *reader, const char **name, int64_t *size) {
    struct archive *a = reader->archive;
    struct archive_entry *entry = NULL;
    int status = archive_read_next_header(a, &entry);
    if (status == ARCHIVE_EOF) return ZR_END;
    // ARCHIVE_WARN is recoverable (filename conversion hiccup, header
    // quirk): keep going as long as we got an entry, and remember the
    // warning text in case a later step fails for real.
    if (status == ARCHIVE_WARN && entry)
        remember(reader->error, sizeof(reader->error), archive_error_string(a));
    else if (status != ARCHIVE_OK || !entry)
        return failure(a, reader->error, sizeof(reader->error));
    if (archive_entry_is_encrypted(entry)) {
        remember(reader->error, sizeof(reader->error), "archive entry is encrypted");
        return ZR_ENCRYPTED;
    }
    int type = archive_entry_filetype(entry);
    if (archive_entry_symlink(entry) || archive_entry_hardlink(entry) ||
        (type != AE_IFREG && type != AE_IFDIR)) {
        remember(reader->error, sizeof(reader->error), "archive contains a link or special file");
        return ZR_UNSAFE;
    }
    *name = archive_entry_pathname_utf8(entry);
    if (!*name || !**name) *name = archive_entry_pathname(entry);
    if (!*name || !**name) {
        // Truly unreadable name: report it with libarchive's own words.
        if (!reader->error[0])
            remember(reader->error, sizeof(reader->error), archive_error_string(a));
        return ZR_FILENAME;
    }
    *size = archive_entry_size(entry);
    if (*size < 0 || (type == AE_IFREG && !archive_entry_size_is_set(entry))) {
        remember(reader->error, sizeof(reader->error), "archive entry has no usable size");
        return ZR_INVALID;
    }
    return type == AE_IFDIR ? ZR_DIRECTORY : ZR_FILE;
}

int zr_read(ZRReader *reader, void *buffer, size_t capacity) {
    la_ssize_t count = archive_read_data(reader->archive, buffer, capacity);
    if (count == ARCHIVE_WARN) {
        // e.g. a CRC mismatch reported after the data was delivered.
        // Treat as end-of-entry; the Swift side still verifies the exact
        // byte count, so a truncated file is caught there with sizes.
        remember(reader->error, sizeof(reader->error),
                 archive_error_string(reader->archive));
        return 0;
    }
    return count < 0 ? failure(reader->archive, reader->error, sizeof(reader->error))
                     : (int)count;
}

const char *zr_last_error(ZRReader *reader) {
    return reader ? reader->error : "";
}

const char *zr_open_error(void) {
    return open_error;
}

void zr_close(ZRReader *reader) {
    if (reader) { archive_read_free(reader->archive); free(reader); }
}
