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

// Windows-only "win32dialog.dll": games and k2compat.tjs call
// Plugins.link("win32dialog.dll") at startup and abort when it cannot load.
// Upstream registers one script class through ncbind; define the same class
// (messageBox through System.inform) so linking succeeds on iOS.
const tjs_char *kWin32DialogStub = TJS_W(
    "class WIN32Dialog\n"
    "{\n"
    "  var owner; var modeless = false; var visible = false; var caption = \"\";\n"
    "  function WIN32Dialog(win = void) { owner = win; }\n"
    "  function messageBox(message, captionText = \"\", type = 0)\n"
    "  {\n"
    "    try { System.inform(message, captionText); } catch (e) {}\n"
    "    return 1;\n"
    "  }\n"
    "  function loadResource(name) { return false; }\n"
    "  function makeTemplate() { return 1; }\n"
    "  function open() { visible = true; }\n"
    "  function close() { visible = false; }\n"
    "  function show(flag = true) { visible = flag; }\n"
    "  function getItemText(id) { return \"\"; }\n"
    "  function setItemText(id, text) { return 1; }\n"
    "  function setItemEnabled(id, flag) {}\n"
    "  function getItemEnabled(id) { return true; }\n"
    "  function getItemInt(id) { return 0; }\n"
    "  function setItemInt(id, v) {}\n"
    "  function isExistentItem(id) { return false; }\n"
    "}\n");

int32_t STDCALL Win32DialogStubLink(iTVPFunctionExporter *) {
    iTJSDispatch2 *global = TVPGetScriptDispatch();
    if (!global) return TJS_S_OK;
    tTJSVariant val;
    bool have = false;
    if (TJS_SUCCEEDED(global->PropGet(0, TJS_W("WIN32Dialog"), NULL, &val, global))) {
        have = (val.Type() == tvtObject && val.AsObject() != NULL);
    }
    global->Release();
    if (!have && TVPGetScriptEngine()) {
        TVPGetScriptEngine()->ExecScript(ttstr(kWin32DialogStub));
    }
    return TJS_S_OK;
}

int32_t STDCALL Win32DialogStubUnlink() {
    return TJS_S_OK;
}

iTVPStaticPlugin sWin32DialogPlugin = { TJS_W("win32dialog"), Win32DialogStubLink, Win32DialogStubUnlink };
}

extern "C" void ZRKrkrPrepareCompatibility() {
    TVPRegisterPlugin(&sMenuPlugin);
    TVPRegisterPlugin(&sWin32DialogPlugin);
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
