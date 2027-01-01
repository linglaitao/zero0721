#include "tjsCommHead.h"
#include "PluginImpl.h"
#include "ScriptMgnIntf.h"
#include "tjs.h"

namespace {
// Equivalent to the MenuItem polyfill used by KAG3 on platforms without menu.dll.
const tjs_char *kMenuItemStub = TJS_W(
    "class MenuItem\n"
    "{\n"
    "  var caption; var checked; var enabled; var group; var radio; var shortcut;\n"
    "  var visible; var parent; var children; var root; var window; var index;\n"
    "  function MenuItem() { children = []; }\n"
    "  function finalize() {}\n"
    "  function add() {}\n"
    "  function insert() {}\n"
    "  function remove() {}\n"
    "  function popup() {}\n"
    "  function onClick() {}\n"
    "  function fireClick() {}\n"
    "}\n"
    "if (typeof global.Window === \"Object\") global.Window.menu = new MenuItem();\n");

int32_t STDCALL MenuStubLink(iTVPFunctionExporter *) {
    iTJSDispatch2 *global = TVPGetScriptDispatch();
    if (!global) return TJS_S_OK;
    tTJSVariant val;
    bool have = false;
    if (TJS_SUCCEEDED(global->PropGet(0, TJS_W("MenuItem"), NULL, &val, global))) {
        have = (val.Type() == tvtObject && val.AsObject() != NULL);
    }
    global->Release();
    if (!have && TVPGetScriptEngine()) {
        TVPGetScriptEngine()->ExecScript(ttstr(kMenuItemStub));
    }
    return TJS_S_OK;
}

int32_t STDCALL MenuStubUnlink() {
    return TJS_S_OK;
}

iTVPStaticPlugin sMenuPlugin = { TJS_W("menu"), MenuStubLink, MenuStubUnlink };
}

extern "C" void ZRKrkrPrepareCompatibility() {
    TVPRegisterPlugin(&sMenuPlugin);
}

extern "C" bool ZRKrkrExecTJS(const char *utf8) {
    if (!utf8 || !TVPGetScriptEngine()) return false;
    // A game may provide a different KAG implementation without bookmark APIs.
    // Do not propagate exceptions through the Objective-C display link.
    try {
        TVPGetScriptEngine()->ExecScript(ttstr(utf8));
        return true;
    } catch (...) {
        return false;
    }
}
