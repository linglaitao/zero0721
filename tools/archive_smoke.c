#include "ArchiveReader.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <locale.h>

static int check(const char *root, const char *file) {
    char path[4096], block[65536];
    snprintf(path,sizeof(path),"%s/%s",root,file);
    ZRReader *r = NULL;
    int rc = zr_open(path,&r);
    if (rc < 0) return rc;
    int count = 0;
    const char *name;
    int64_t size;
    while ((rc = zr_next(r,&name,&size)) > 0) {
        if (rc == ZR_DIRECTORY) continue;
        int64_t total = 0;
        while ((rc = zr_read(r,block,sizeof(block))) > 0) total += rc;
        if (rc < 0) break;
        assert(size == total);
        count++;
    }
    zr_close(r);
    printf("%s: %d files, status %d\n", file, count, rc);
    fflush(stdout);
    return rc < 0 ? rc : count;
}
int main(int argc, char **argv) {
    setlocale(LC_ALL, "");
    assert(argc == 2);
    assert(check(argv[1],"midnight.7z") >= 10);
    assert(check(argv[1],"basic.rar") == 1);
    assert(check(argv[1],"locked.7z") == ZR_ENCRYPTED);
    assert(check(argv[1],"protected.7z") == ZR_ENCRYPTED);
    return 0;
}
