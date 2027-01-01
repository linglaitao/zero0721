"""Build the pinned 7z / RAR readers for the current iOS SDK or the Linux test host."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tarfile

root = Path(__file__).resolve().parents[1]
vendor = root / "Vendor/Archive"
apple = sys.platform == "darwin"
out = Path(os.environ["DERIVED_FILE_DIR"]) if apple else root / "build/archive-host"
out.mkdir(parents=True, exist_ok=True)
work = out / "file-readers"
work.mkdir(exist_ok=True)
env = os.environ.copy()
for key in ("CC", "CXX", "CFLAGS", "CXXFLAGS", "CPPFLAGS", "LDFLAGS", "SDKROOT", "ARCHS",
            "MACOSX_DEPLOYMENT_TARGET", "IPHONEOS_DEPLOYMENT_TARGET", "LD", "AR", "LIBTOOL", "CMAKE_PREFIX_PATH"):
    env.pop(key, None)

def run(*args):
    subprocess.run([str(x) for x in args], cwd=work, env=env, check=True)

def unpack(name, expected):
    pkg = vendor / (name + ".tar.xz")
    if hashlib.sha256(pkg.read_bytes()).hexdigest() != expected:
        raise ValueError("Invalid source archive " + name)
    dest = work / name
    if not (dest / ".ready").exists():
        with tarfile.open(pkg) as tar:
            for item in tar:
                if not item.isfile() or not item.name.startswith(name + "/"):
                    continue
                target = (work / item.name).resolve()
                if dest.resolve() not in target.parents:
                    raise ValueError("Source path outside archive")
                target.parent.mkdir(exist_ok=True, parents=True)
                target.write_bytes(tar.extractfile(item).read())
        (dest / ".ready").touch()
    return dest

common = ["-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=OFF", "-DBUILD_TESTING=OFF"]
parallel = str(min(8, os.cpu_count() or 2))
if apple:
    platform = os.environ["PLATFORM_NAME"]
    sdk = subprocess.check_output(["xcrun", "--sdk", platform, "--show-sdk-path"], text=True).strip()
    archs = ";".join(os.environ["ARCHS"].split())
    common += ["-DCMAKE_SYSTEM_NAME=iOS", "-DCMAKE_OSX_SYSROOT=" + sdk,
               "-DCMAKE_OSX_ARCHITECTURES=" + archs, "-DCMAKE_OSX_DEPLOYMENT_TARGET=17.0",
               "-DCMAKE_FIND_FRAMEWORK=LAST", "-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local"]
    print("Archive target", platform, archs, flush=True)

xz = unpack("xz-5.8.5", "753b33d20371fc0765e202763ef7771000b255fcb0b73951cf8c2baa86be47d2")
archive = unpack("libarchive-3.8.12", "eee4c0cd98fd69ca77fa1d8aaca8fc5ecbb93551f3f577ab4fa81cee86faa950")

# iOS devices ship only the C locale: setlocale() accepts just "C"/"POSIX"/
# "" there, so nl_langinfo(CODESET) stays "US-ASCII" (the Simulator sees the
# host's locale files and hides this). libarchive then refuses every UTF-16
# 7z/ZIP filename with "Pathname cannot be converted from UTF-16 to current
# locale". App paths are UTF-8 end to end, so convert archive names straight
# to UTF-8 on Apple platforms instead of consulting the process locale.
strings = archive / "libarchive/archive_string.c"
source = strings.read_text()
if "zero0721_utf8_names" not in source:
    anchor = ("#if HAVE_LOCALE_CHARSET && HAVE_LOCALCHARSET_H && !defined(__APPLE__)\n"
              "\t/* locale_charset() is broken on Mac OS */")
    assert source.count(anchor) == 1
    source = source.replace(anchor,
        "/* zero0721_utf8_names */\n"
        "#if defined(__APPLE__)\n"
        "\treturn \"UTF-8\";\n"
        "#elif HAVE_LOCALE_CHARSET && HAVE_LOCALCHARSET_H\n"
        "\t/* locale_charset() is broken on Mac OS */")
    strings.write_text(source)
run("cmake", "-S", xz, "-B", "xz", *common, "-DXZ_THREADS=no", "-DXZ_NLS=OFF",
    "-DXZ_TOOL_XZ=OFF", "-DXZ_DOC=OFF", "-DXZ_TOOL_SCRIPTS=OFF")
run("cmake", "--build", "xz", "--target", "liblzma", "--parallel", parallel)
lzma = next((work / "xz").rglob("liblzma.a"))

# Only readers for the selected containers. No command pipelines, device files,
# external helper programs, writers, or filesystem extraction are used by this app.
cmake = archive / "libarchive/CMakeLists.txt"
marker = "ADD_LIBRARY(archive_static STATIC"
source = cmake.read_text()
if "zero0721_readers" not in source:
    assert source.count(marker) == 1
    source = source.replace(marker, """# zero0721_readers
LIST(FILTER libarchive_SOURCES EXCLUDE REGEX "^archive_(write|read_disk|read_extract|read_append|read_set_format|read_support_)")
LIST(APPEND libarchive_SOURCES archive_read_support_filter_none.c
    archive_read_support_format_7zip.c archive_read_support_format_rar.c archive_read_support_format_rar5.c)
""" + marker)
    cmake.write_text(source)
disable = "OPENSSL MD LIBB2 LZ4 ZSTD LIBXML2 BSDXML EXPAT PCREPOSIX PCRE2POSIX LIBGCC TAR CPIO CAT UNZIP XATTR ACL TEST INSTALL WERROR"
options = ["-DENABLE_" + key + "=OFF" for key in disable.split()]
options += ["-DLIBLZMA_LIBRARY=" + str(lzma), "-DLIBLZMA_LIBRARY_RELEASE=" + str(lzma),
            "-DLIBLZMA_INCLUDE_DIR=" + str(xz / "src/liblzma/api"), "-DENABLE_LZMA=ON"]
if apple:
    options += ["-DLIBICONV_PATH=" + sdk + "/usr/lib/libiconv.tbd",
                "-DZLIB_LIBRARY=" + sdk + "/usr/lib/libz.tbd", "-DZLIB_INCLUDE_DIR=" + sdk + "/usr/include",
                "-DBZIP2_LIBRARY_RELEASE=" + str(out / "libsuika.a"),
                "-DBZIP2_LIBRARY=" + str(out / "libsuika.a"),
                "-DBZIP2_INCLUDE_DIR=" + str(out / ("suika-" + archs.split(";")[0]) / "bzip2-1.0.6")]
run("cmake", "-S", archive, "-B", "archive", *common, *options)
config = (work / "archive/config.h").read_text()
for flag in ("HAVE_LIBLZMA", "HAVE_LZMA_H", "HAVE_ZLIB_H", "HAVE_BZLIB_H"):
    if ("#define " + flag + " 1") not in config:
        raise RuntimeError("Missing archive dependency: " + flag)
run("cmake", "--build", "archive", "--target", "archive_static", "--parallel", parallel)
lib = next((work / "archive").rglob("libarchive.a"))
include = "-I" + str(archive / "libarchive")
bridge = root / "Native/ArchiveReader.c"
if apple:
    objects = []
    for arch in os.environ["ARCHS"].split():
        target = arch + "-apple-ios17.0" + ("-simulator" if platform == "iphonesimulator" else "")
        obj = work / (arch + ".o")
        run("xcrun", "clang", "-target", target, "-isysroot", sdk, include, "-Os", "-c", bridge, "-o", obj)
        objects.append(obj)
    run("xcrun", "libtool", "-static", "-o", out / "libzr.a", lib, lzma, *objects)
else:
    run("cc", include, "-I" + str(root / "Native"), bridge, root / "tools/archive_smoke.c",
        lib, lzma, "-lz", "-lbz2", "-o", "archive-smoke")
    run(work / "archive-smoke", root / "TestData")
