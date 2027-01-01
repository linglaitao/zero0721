#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import "../Stage.h"
#define SDL_MAIN_NOIMPL
#define SDL_MAIN_USE_CALLBACKS
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#if TARGET_OS_SIMULATOR
extern "C" bool zrKiriAudible();
#endif
extern "C" void ZRKrkrPrepareCompatibility();
extern "C" bool ZRKrkrExecTJS(const char *utf8);

// UIKit owns the run loop. The engine retains its SDL3 renderer, event handlers,
// audio callback, TJS VM, storage and statically registered plugins.
__attribute__((visibility("default")))
@interface ZRKrkrStage : UIViewController
@end
@implementation ZRKrkrStage {
    NSString *_root, *_data, *_name;
    void *_state;
    BOOL _running, _started, _busy;
    CADisplayLink *_link;
    UIWindow *_engineWindow, *_host;
    UIStackView *_controls;
    NSMutableArray<NSString *> *_pendingTjs;
}
- (instancetype)initWithRoot:(NSString *)root saves:(NSString *)saves font:(NSString *)font {
    if ((self = [super init])) {
        _root = [root copy];
        _name = [@"-appname=" stringByAppendingString:saves.lastPathComponent];
        _data = [NSString stringWithFormat:@"-datapath=%@/", saves];
        _pendingTjs = [NSMutableArray new];
    }
    return self;
}
- (void)seedFonts {
    // The generic/SDL engine returns an empty OS font list on iOS. Seed the Noto CJK
    // fonts.json registry into the project's data folder unless the game ships its own.
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *bundled = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"PortAssets/KiriFonts"];
    for (NSString *item in @[@"fonts.json", @"fonts"]) {
        NSString *src = [bundled stringByAppendingPathComponent:item];
        NSString *dst = [_root stringByAppendingPathComponent:item];
        if ([fm fileExistsAtPath:src] && ![fm fileExistsAtPath:dst]) {
            [fm copyItemAtPath:src toPath:dst error:nil];
        }
    }
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_started) return;
    _started = YES;
    _host = self.view.window;
    // Leave games with their own polyfill font untouched. Stock KAG3 projects
    // without one need a fallback font on iOS, which has no generic OS registry.
    if (![_root.pathExtension.lowercaseString isEqualToString:@"xp3"] &&
        ![NSFileManager.defaultManager fileExistsAtPath:[_root stringByAppendingPathComponent:@"system_polyfill/font.ttf"]]) {
        [self seedFonts];
    }
    ZRKrkrPrepareCompatibility();
    // krkrz treats non-option argv[1] as a file argument when acceptfilenameargument
    // is set; give InitPath an explicit project directory via environment.
    setenv("KRKRZ_PROJECT_PATH", _root.fileSystemRepresentation, 1);
    NSLog(@"KRKR start project=%@ datapath=%@", _root, _data);
    SDL_SetMainReady();
    char *args[] = {(char *)NSBundle.mainBundle.executablePath.fileSystemRepresentation, (char *)_root.fileSystemRepresentation,
        (char *)_data.UTF8String, (char *)_name.UTF8String, nullptr};
    SDL_AppResult status = SDL_AppInit(&_state,4,args);
    unsetenv("KRKRZ_PROJECT_PATH");
    _running = YES;
    if (status != SDL_APP_CONTINUE) { [self fail]; return; }
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(render:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (UIButton *)button:(NSString *)symbol title:(NSString *)title ident:(NSString *)ident action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.accessibilityLabel = title;
    button.accessibilityIdentifier = ident;
    button.tintColor = UIColor.whiteColor;
    button.backgroundColor = [UIColor colorWithWhite:0 alpha:0.52];
    button.layer.cornerRadius = 22;
    [button.widthAnchor constraintEqualToConstant:44].active = YES;
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)attachControls {
    int count = 0;
    SDL_Window **windows = SDL_GetWindows(&count);
    for (int i=0; windows && i<count; ++i) {
        UIWindow *window = (__bridge UIWindow *)SDL_GetPointerProperty(SDL_GetWindowProperties(windows[i]), SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr);
        if (!window || window.hidden || window==_host) continue;
        _engineWindow = window;
        if (window.windowScene != _host.windowScene) window.windowScene = _host.windowScene;
        [window makeKeyAndVisible];
        _controls = [[UIStackView alloc] initWithArrangedSubviews:@[
            [self button:@"xmark" title:@"退出" ident:@"krkr-exit" action:@selector(closeGame)],
            [self button:@"square.and.arrow.down" title:@"存档槽位1" ident:@"krkr-save" action:@selector(saveSlot1)],
            [self button:@"clock.arrow.circlepath" title:@"读档槽位1" ident:@"krkr-load" action:@selector(loadSlot1)],
            [self button:@"ellipsis" title:@"右键菜单" ident:@"krkr-menu" action:@selector(rightClick)]]];
        // Keep the row out of the title and dialogue on 4:3 games.
        _controls.axis = UILayoutConstraintAxisVertical;
        _controls.spacing = 8; _controls.translatesAutoresizingMaskIntoConstraints = NO;
        [window addSubview:_controls];
        [NSLayoutConstraint activateConstraints:@[
            [_controls.leadingAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.leadingAnchor constant:8],
            [_controls.centerYAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.centerYAnchor]]];
        break;
    }
    SDL_free(windows);
}
- (void)saveSlot1 { [self sendKey:@"save1"]; }
- (void)loadSlot1 { [self sendKey:@"load1"]; }
- (void)sendKey:(NSString *)key {
    if ([key isEqual:@"save1"]) { [_pendingTjs addObject:@"if (typeof global.kag === \"Object\") kag.saveBookMark(0, true);"]; return; }
    if ([key isEqual:@"load1"]) { [_pendingTjs addObject:@"if (typeof global.kag === \"Object\") kag.loadBookMark(0, true);"]; return; }
    int keycode = 0;
    if ([key isEqual:@"esc"]) keycode = SDLK_ESCAPE;
    else if ([key isEqual:@"enter"] || [key isEqual:@"return"]) keycode = SDLK_RETURN;
    else if ([key isEqual:@"space"]) keycode = SDLK_SPACE;
    if (!keycode) return;
    SDL_Window *window = SDL_GetKeyboardFocus();
    if (!window) { int n = 0; SDL_Window **ws = SDL_GetWindows(&n); if (ws && n) window = ws[0]; SDL_free(ws); }
    for (int i=0; i<2; i++) {
        SDL_Event e = {};
        e.type = i ? SDL_EVENT_KEY_UP : SDL_EVENT_KEY_DOWN;
        e.key.windowID = window ? SDL_GetWindowID(window) : 0;
        e.key.key = keycode; e.key.down = !i;
        SDL_PushEvent(&e);
    }
}
- (void)render:(CADisplayLink *)link {
    if (!_running || _busy) return;
    _busy = YES;
#if TARGET_OS_SIMULATOR
    static bool logged = false;
    if (!logged && zrKiriAudible() && getenv("ZERO_PORT_TRACE")) {
        logged = true;
        [@"KiriKiri Z SDL float PCM" writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/kiri.pcm-ok"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
#endif
    if (_pendingTjs.count) {
        NSArray<NSString *> *batch = [_pendingTjs copy];
        [_pendingTjs removeAllObjects];
        for (NSString *script in batch) ZRKrkrExecTJS(script.UTF8String);
    }
    SDL_Event event;
    SDL_AppResult result = SDL_APP_CONTINUE;
    while (result == SDL_APP_CONTINUE && SDL_PollEvent(&event)) {
        // Simulated gamepad hotplug triggers InitPadMapping -> resource:// gamecontrollerdb.txt,
        // which aborts in SDLResourceMedia on iOS. Touch/keyboard play does not use pads.
        if (event.type == SDL_EVENT_JOYSTICK_ADDED || event.type == SDL_EVENT_GAMEPAD_ADDED) continue;
        result = SDL_AppEvent(_state,&event);
    }
    if (result == SDL_APP_CONTINUE) result = SDL_AppIterate(_state);
    _busy = NO;
    if (result == SDL_APP_FAILURE) { [self fail]; return; }
    if (result == SDL_APP_SUCCESS) { [self closeGame]; return; }
    if (!_controls) [self attachControls];
}
- (void)rightClick {
    SDL_Window *window = SDL_GetMouseFocus();
    if (!window) window = SDL_GetKeyboardFocus();
    if (!window) {
        int count = 0;
        SDL_Window **windows = SDL_GetWindows(&count);
        if (windows && count) window = windows[0];
        SDL_free(windows);
    }
    if (!window) return;
    int w = 0, h = 0;
    SDL_GetWindowSize(window, &w, &h);
    for (int i=0; i<2; i++) {
        SDL_Event e = {};
        e.type = i ? SDL_EVENT_MOUSE_BUTTON_UP : SDL_EVENT_MOUSE_BUTTON_DOWN;
        e.button.windowID = SDL_GetWindowID(window);
        e.button.x = w > 0 ? w * 0.5f : 200;
        e.button.y = h > 0 ? h * 0.5f : 200;
        e.button.button = SDL_BUTTON_RIGHT; e.button.down = !i;
        SDL_PushEvent(&e);
    }
}
- (void)stop {
    if (!_running) return;
    _running = NO;
    [_link invalidate]; _link = nil;
    [_controls removeFromSuperview]; _controls = nil;
    SDL_AppQuit(_state,SDL_APP_SUCCESS); _state = nullptr;
    SDL_Quit();
    _engineWindow.hidden = YES; _engineWindow = nil;
    [_host makeKeyAndVisible]; _host = nil;
}
- (void)closeGame {
    [self stop];
    // ZRStage lives in the host executable, not in this framework; resolve it at runtime.
    Class stage = NSClassFromString(@"ZRStage");
    SEL exitSel = NSSelectorFromString(@"exitController:");
    if (stage && [stage respondsToSelector:exitSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(stage, exitSel, self);
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}
- (void)fail {
    NSString *reason = [NSString stringWithUTF8String:SDL_GetError()];
    [self stop];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds,18,20)];
    label.numberOfLines = 0; label.textColor = UIColor.whiteColor;
    label.accessibilityIdentifier = @"native-error";
    label.text = [@"KiriKiri Z 启动失败，请检查启动脚本和所需插件。\n" stringByAppendingString:reason ?: @""];
    [self.view addSubview:label];
}
@end
