#pragma once
#include <stddef.h>
#include <stdint.h>

// The cursor never writes files. Swift validates names, budgets and destination paths.
typedef struct ZRReader ZRReader;
enum { ZR_END = 0, ZR_FILE = 1, ZR_DIRECTORY = 2,
       ZR_INVALID = -1, ZR_ENCRYPTED = -2, ZR_UNSAFE = -3, ZR_UNSUPPORTED = -4,
       ZR_SPLIT = -5, ZR_FILENAME = -6 };
int zr_open(const char *path, ZRReader **out);
int zr_next(ZRReader *reader, const char **name, int64_t *size);
int zr_read(ZRReader *reader, void *buffer, size_t capacity);
void zr_close(ZRReader *reader);
// Real libarchive error/warning text for the most recent failure on this
// reader ("" when none). Lets the UI say what actually went wrong instead
// of one generic "archive is damaged" message for every cause.
const char *zr_last_error(ZRReader *reader);
// Same, for a failed zr_open where no reader exists. Thread-local storage.
const char *zr_open_error(void);
