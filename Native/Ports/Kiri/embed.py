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
replace("sdl3/environ/stdapp.cpp", """\t\tcheckLastDelimiter(projectPath, delimiter);
\t} else {""", """\t\tif (std::filesystem::is_regular_file(p)) projectPath += ">";
        else checkLastDelimiter(projectPath, delimiter);
    } else {""")
replace("sdl3/environ/app.cpp", '_DataPath = TJS_W("user://./");',
        '''if (TVPGetCommandLine(TJS_W("-datapath"), &val))
        _DataPath = ((ttstr)val).AsStdString();
    else
        _DataPath = TJS_W("user://./");''')
with (core / 'CMakeLists.txt').open("a") as out:
    out.write("""
add_library(ZeroKiri SHARED "${ZERO_KIRI_PORT}/Port.mm")
target_compile_options(ZeroKiri PRIVATE -fobjc-arc)
target_link_libraries(ZeroKiri PRIVATE "$<LINK_LIBRARY:WHOLE_ARCHIVE,krkrz>" SDL3::SDL3 "-framework UIKit" "-framework QuartzCore")
set_target_properties(ZeroKiri PROPERTIES FRAMEWORK TRUE MACOSX_FRAMEWORK_IDENTIFIER app.linglaitao.zero0721.krkr
    INSTALL_NAME_DIR "@rpath" BUILD_WITH_INSTALL_NAME_DIR YES XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE YES)
""")
