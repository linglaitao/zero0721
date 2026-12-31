"""Compile the Suika2 engine-ios C list and its pinned dependencies for each SDK slice."""
import concurrent.futures
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile

root = Path(__file__).resolve().parents[1]
sources = root / 'Native/Suika'
vendor = root / 'Vendor/Suika'
apple = sys.platform == 'darwin'
win = os.name == 'nt'
zig = str(root / '.local/zig/ziglang/zig.exe')
cc = [subprocess.check_output(['xcrun','--find','clang'],text=True).strip()] if apple else [zig, 'cc'] if win else ['cc']
ar = ['xcrun', 'ar'] if apple else [zig, 'ar'] if win else ['ar']
out = Path(os.environ["DERIVED_FILE_DIR"]) if apple else root / 'build/suika'
out.mkdir(parents=True, exist_ok=True)
platform = os.environ.get("PLATFORM_NAME", "host")
architectures = os.environ["ARCHS"].split() if apple else ["host"]


def unpack(dst):
    for line in (vendor / 'SHA256SUMS').read_text().splitlines():
        digest, name = line.split()
        file = vendor / name
        if hashlib.sha256(file.read_bytes()).hexdigest() != digest:
            raise RuntimeError('Hash mismatch for ' + name)
        with tarfile.open(file) as tar:
            # Only regular source files from the locked archives are needed.
            for f in tar:
                if not f.isfile():
                    continue
                if f.name.startswith('/') or '..' in Path(f.name).parts or '\\' in f.name:
                    raise ValueError(f.name)
                target = dst / f.name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(tar.extractfile(f).read())
    (dst/'libogg-1.3.3/include/ogg/config_types.h').write_text(
        '#include <stdint.h>\n' + ''.join(
            f'typedef {s}int{bits}_t ogg_{s}int{bits}_t;\n'
            for bits in (16, 32, 64) for s in ('','u')))
    shutil.copyfile(dst/'jpeg-9e/jconfig.txt', dst/'jpeg-9e/jconfig.h')
    shutil.copyfile(dst/'libpng-1.6.35/scripts/pnglibconf.h.prebuilt', dst/'libpng-1.6.35/pnglibconf.h')


def compile_slice(arch):
    work = out / ('suika-' + arch)
    work.mkdir(exist_ok=True)
    signature = hashlib.sha256((vendor/'SHA256SUMS').read_bytes() + unpack.__code__.co_code).hexdigest()
    marker = work/'prepared'
    if not marker.exists() or marker.read_text() != signature:
        unpack(work)
        marker.write_text(signature)
    flags = ['-std=gnu11','-fno-strict-aliasing','-fwrapv','-O1','-DNDEBUG','-fvisibility=hidden',
             '-Wno-deprecated-declarations','-Wno-unused-command-line-argument','-Wno-incompatible-pointer-types-discards-qualifiers']
    if apple:
        flags += ["-Wno-deprecated-non-prototype"]
        target = arch + '-apple-ios17.0' + ('-simulator' if platform == 'iphonesimulator' else '')
        flags += ['-target', target, '-isysroot', os.environ['SDKROOT']]
    else:
        flags += ['-DS2_HEADLESS']
    if win:
        flags += ["-Wno-deprecated-non-prototype"]
        flags += ['-Wno-ignored-attributes','-g0']
    files = []
    def add(folder, names, extra=()):
        for name in names:
            files.append((folder/name, [*extra, '-I'+str(folder)]))
    def glob(folder, pattern, exclude=()):
        return sorted(str(p.relative_to(folder)) for p in folder.glob(pattern) if p.name not in exclude)

    z = work/'zlib-1.2.11'
    # Apple's zlib avoids legacy zutil.h redefining fdopen on SDK 26.
    if not apple:
        add(z, glob(z,'*.c', ['example.c','minigzip.c']), [] if win else ['-DHAVE_UNISTD_H'])
    bz = work/'bzip2-1.0.6'
    add(bz,'blocksort.c huffman.c crctable.c randtable.c compress.c decompress.c bzlib.c'.split())
    brotli = work/'brotli-1.1.0/c'
    add(brotli,glob(brotli,'common/*.c')+glob(brotli,'dec/*.c'),['-I'+str(brotli/'include')])
    png = work/'libpng-1.6.35'
    if apple:
        # TARGET_OS_MAC also covers iOS. Only classic Mac compilers needed fp.h.
        (png/'fp.h').write_text('#include <math.h>\n')
    add(png,glob(png,'png*.c',['pngtest.c']),['-I'+str(z),'-DPNG_ARM_NEON_OPT=0','-DPNG_INTEL_SSE_OPT=0'])
    jpg = work/'jpeg-9e'
    jpeg = (jpg/'Makefile.am').read_text().split('LIBSOURCES =',1)[1].split('@MEMORYMGR@',1)[0]
    add(jpg,re.findall(r'\w+\.c',jpeg)+['jmemnobs.c'])
    webp = work/'libwebp-1.3.2'
    for directory in ('dec','utils','dsp','enc'):
        add(webp,glob(webp,'src/'+directory+'/*.c'))
    ogg = work/'libogg-1.3.3'
    add(ogg,['src/bitwise.c','src/framing.c'],['-I'+str(ogg/'include')])
    vorbis = work/'libvorbis-1.3.6'
    add(vorbis/'lib',glob(vorbis/'lib','*.c',['psytune.c','tone.c','barkmel.c']),
        ['-I'+str(ogg/'include'),'-I'+str(vorbis/'include')])
    ft = work/'freetype-2.13.2'
    modules = 'autofit bdf bzip2 cache cff cid gzip lzw pcf pfr psaux pshinter psnames raster sdf sfnt smooth svg truetype type1 type42 winfonts'.split()
    modules = [f'src/{m}/{m}.c' for m in modules if m not in ('bzip2','cache','cid','gzip','lzw','winfonts')]
    modules += ['src/'+p+'.c' for p in 'bzip2/ftbzip2 cache/ftcache cid/type1cid gzip/ftgzip lzw/ftlzw winfonts/winfnt'.split()]
    modules += ['src/base/'+n+'.c' for n in 'ftbase ftbbox ftbdf ftbitmap ftcid ftdebug ftfstype ftgasp ftglyph ftgxval ftinit ftmm ftotval ftpatent ftpfr ftstroke ftsynth ftsystem fttype1 ftwinfnt'.split()]
    add(ft,modules,['-DFT2_BUILD_LIBRARY','-DFT_CONFIG_OPTION_SYSTEM_ZLIB','-DFT_CONFIG_OPTION_USE_BZIP2',
                    '-DFT_CONFIG_OPTION_USE_BROTLI','-DFT_CONFIG_OPTION_USE_PNG',
                    *['-I'+str(p) for p in (ft/'include',z,bz,brotli/'include',png)]])
    engine = (vendor/'ios-sources.txt').read_text().splitlines()
    assert sorted(f.name for f in sources.rglob('*.c')) == engine
    includes = ['-I'+str(p) for p in (ft/'include',ogg/'include',vorbis/'include',png,jpg,webp/'src',z)]
    add(sources,[n for n in engine if n!='aunit.c'],includes)
    if apple:
        add(sources,['apple/aunit.c'],includes + (['-DS2_TRACE'] if os.environ.get('CONFIGURATION') == 'Debug' else []))
    def build(pair):
        f, extra = pair
        if apple:
            extra = [item for item in extra if item != '-I'+str(z)]
        obj = work / (hashlib.sha256(str(f).encode()).hexdigest()[:10]+'-'+f.stem+'.o')
        if not obj.exists() or obj.stat().st_mtime < max(marker.stat().st_mtime,f.stat().st_mtime,headers if sources in f.parents else 0, Path(__file__).stat().st_mtime):
            subprocess.run(cc+flags+extra+['-c',str(f),'-o',str(obj)],check=True)
        return obj
    headers = max(h.stat().st_mtime for h in sources.rglob('*.h'))
    print('Suika2',arch,platform,len(files),'translation units',flush=True)
    with concurrent.futures.ThreadPoolExecutor(min(6, os.cpu_count() or 2)) as pool:
        # Report all failed units together on a new SDK.
        pending = [pool.submit(build,item) for item in files]
        concurrent.futures.wait(pending)
        objects = [p.result() for p in pending]
    archive = work / 'libsuika.a'
    if archive.exists():
        archive.unlink()
    pack = ['xcrun','libtool','-static','-o',archive.name] if apple else ar+['rcs',archive.name]
    subprocess.run(pack+[f.name for f in objects], cwd=work,check=True)
    return archive


if __name__ == '__main__':
    libraries = [compile_slice(a) for a in architectures]
    if apple and len(libraries)>1:
        subprocess.run(['xcrun','lipo','-create',*libraries,'-output',out/'libsuika.a'],check=True)
    else:
        shutil.copyfile(libraries[0],out/'libsuika.a')
