"""Switch the upstream executable to a static core without changing the engine renderer."""
from pathlib import Path
import sys

core = Path(sys.argv[1])
def replace(file, old, new):
    path = core / file
    s = path.read_text("utf8")
    if s.count(old) != 1:
        raise SystemExit("Unexpected upstream source in " + str(path) + " for " + old)
    path.write_text(s.replace(old, new), "utf8")

replace("CMakeLists.txt", "add_executable(${EXENAME} MACOSX_BUNDLE", "add_library(${EXENAME} STATIC")
replace("CMakeLists.txt", "if(COMMAND krkrz_platform_target_hook)", "if(FALSE)")
replace("sdl3/environ/main.cpp", "#define SDL_MAIN_USE_CALLBACKS", "#define SDL_MAIN_NOIMPL\n#define SDL_MAIN_USE_CALLBACKS")
replace("sdl3/environ/stdapp.cpp", """		checkLastDelimiter(projectPath, delimiter);
	} else {""", """		if (std::filesystem::is_regular_file(p)) projectPath += ">";
        else checkLastDelimiter(projectPath, delimiter);
    } else {""")
replace("sdl3/environ/stdapp.cpp", "#include <filesystem>", "#include <filesystem>\n#include <cstdlib>")
replace("sdl3/environ/stdapp.cpp", "\tstd::string projectPath;\n\tif (!acceptFileArgument && _nargs.size() > 1 &&",
        '\tstd::string projectPath;\n\tif (const char *envProj = getenv("KRKRZ_PROJECT_PATH")) { projectPath = envProj; if (std::filesystem::is_regular_file(std::filesystem::path(projectPath))) projectPath += ">"; else if (!projectPath.empty()) checkLastDelimiter(projectPath, delimiter); }\n\tif (!projectPath.empty()) {\n\t} else if (!acceptFileArgument && _nargs.size() > 1 &&')
replace("sdl3/environ/app.cpp", '_DataPath = TJS_W("user://./");',
        '''if (TVPGetCommandLine(TJS_W("-datapath"), &val))
        _DataPath = ((ttstr)val).AsStdString();
    else
        _DataPath = TJS_W("user://./");''')
with (core / 'CMakeLists.txt').open("a") as out:
    out.write("""
set_target_properties(krkrz PROPERTIES CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON CXX_EXTENSIONS OFF)
add_library(ZeroKiri SHARED "${ZERO_KIRI_PORT}/Port.mm" "${ZERO_KIRI_PORT}/Compat.cpp")
target_compile_features(ZeroKiri PRIVATE cxx_std_20)
# krkrz is built as a static target with PRIVATE definitions (notably UNICODE, which
# selects u16string for tjs_string). ZeroKiri embeds its headers and must match them.
get_target_property(_krkr_inc krkrz INCLUDE_DIRECTORIES)
if(_krkr_inc)
    target_include_directories(ZeroKiri PRIVATE ${_krkr_inc})
endif()
get_target_property(_krkr_def krkrz COMPILE_DEFINITIONS)
if(_krkr_def)
    target_compile_definitions(ZeroKiri PRIVATE ${_krkr_def})
endif()
set_source_files_properties("${ZERO_KIRI_PORT}/Port.mm" PROPERTIES COMPILE_OPTIONS -fobjc-arc)
target_include_directories(ZeroKiri PRIVATE ${KRKRZ_INC} ${KRKRZ_INC_GENERIC})
target_link_libraries(ZeroKiri PRIVATE "$<LINK_LIBRARY:WHOLE_ARCHIVE,krkrz>" SDL3::SDL3 "-framework UIKit" "-framework QuartzCore" "-liconv")
set_target_properties(ZeroKiri PROPERTIES FRAMEWORK TRUE MACOSX_FRAMEWORK_IDENTIFIER app.linglaitao.zero0721.krkr
    INSTALL_NAME_DIR "@rpath" BUILD_WITH_INSTALL_NAME_DIR YES XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE YES)
""")

# Chinese-translated KiriKiri games often store scripts and text as GBK /
# GB18030, while TJS narrow strings are hard-wired to CP932. Keep CP932 for
# valid Japanese text and try GB18030 only when CP932 rejects the bytes, so
# those games decode instead of throwing TJSNarrowToWideConversionError.
config = core / "common/tjs2/tjsConfig.cpp"
text = config.read_text("utf8")
if "zero0721_gbk_fallback" not in text:
    assert text.count("#include <errno.h>") == 1
    text = text.replace("#include <errno.h>",
        "#include <errno.h>\n#if defined(__APPLE__)\n#include <iconv.h>\n#include <vector>\n#endif", 1)
    start = text.index("size_t TJS_mbstowcs(tjs_char *pwcs, const tjs_nchar *s, size_t n)")
    end = text.index("size_t TJS_wcstombs(", start)
    text = text[:start] + """#if defined(__APPLE__)
/* zero0721_gbk_fallback */
static bool Zero0721GB18030ToWide(const tjs_nchar *s, std::vector<tjs_char> &out)
{
\tout.clear();
\tsize_t inlen = 0;
\twhile (s[inlen]) ++inlen;
\tif (inlen == 0) return true;
\ticonv_t cd = iconv_open("UTF-16LE", "GB18030");
\tif (cd == (iconv_t)-1) return false;
\tout.resize(inlen + 1);
\tchar *outp = reinterpret_cast<char *>(out.data());
\tsize_t outbytes = out.size() * sizeof(tjs_char);
\tconst char *inp = reinterpret_cast<const char *>(s);
\tsize_t inleft = inlen;
\tsize_t r = iconv(cd, &inp, &inleft, &outp, &outbytes);
\ticonv_close(cd);
\tif (r == (size_t)-1 || inleft != 0) { out.clear(); return false; }
\tout.resize((outp - reinterpret_cast<char *>(out.data())) / sizeof(tjs_char));
\treturn true;
}
#endif

size_t TJS_mbstowcs(tjs_char *pwcs, const tjs_nchar *s, size_t n)
{
\tif(pwcs && n == 0) return 0;

\tif(pwcs)
\t{
\t\tsize_t count = SJISToUnicodeString( s, pwcs, n );
#if defined(__APPLE__)
\t\tif (count == (size_t)-1) {
\t\t\tstd::vector<tjs_char> wide;
\t\t\tif (Zero0721GB18030ToWide(s, wide)) {
\t\t\t\tsize_t copy = wide.size() < n ? wide.size() : n;
\t\t\t\tfor (size_t i = 0; i < copy; ++i) pwcs[i] = wide[i];
\t\t\t\tif (n > copy) pwcs[copy] = TJS_W('\\0');
\t\t\t\treturn wide.size();
\t\t\t}
\t\t}
#endif
\t\tif( n > count )
\t\t{
\t\t\tpwcs[count] = TJS_W('\\0');
\t\t}
\t\treturn count;
\t}
\telse
\t{\t// count length
\t\tsize_t count = SJISToUnicodeString( s, NULL );
#if defined(__APPLE__)
\t\tif (count == (size_t)-1) {
\t\t\tstd::vector<tjs_char> wide;
\t\t\tif (Zero0721GB18030ToWide(s, wide)) return wide.size();
\t\t}
#endif
\t\treturn count;
\t}
}
//---------------------------------------------------------------------------
""" + text[end:]
    config.write_text(text, "utf8")

# The simulator probe samples the real float buffer, before it enters SDL.
# The audio callback only sets an atomic flag. UIKit handles file I/O.
audio = core / "sdl3/sound/audio.cpp"
text = audio.read_text("utf8")
call = "SDL_PutAudioStreamData(astream, &buffer[0], additional_amount);"
assert text.count(call) == 1
audio.write_text("""#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <atomic>
static std::atomic<bool> zrSound{false};
extern "C" bool zrKiriAudible() { return zrSound.load(); }
#endif
""" + text.replace(call, """#if TARGET_OS_SIMULATOR
    if (!zrSound.load()) {
        for (int i=0; i<frame_count * spec.channels; ++i) {
            float v = reinterpret_cast<const float *>(buffer.data())[i];
            if (v < -0.001f || v > 0.001f) { zrSound.store(true); break; }
        }
    }
#endif
    """ + call), "utf8")
