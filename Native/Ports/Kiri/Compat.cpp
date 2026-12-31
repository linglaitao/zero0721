#include "tjsCommHead.h"
#include "PluginImpl.h"

// Called once before SDL_AppInit. The Windows-only menu plugin is not built on iOS,
// but stock KAG3 startup.tjs calls Plugins.link("menu.dll") without try/catch.
// Declaring menu.dll bundled makes link() a no-op success and canLink() true.
extern "C" void ZRKrkrPrepareCompatibility() {
    TVPRegisterBundledPlugin(TJS_W("menu.dll"));
}
