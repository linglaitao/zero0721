#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#define SDL_MAIN_NOIMPL
#define SDL_MAIN_USE_CALLBACKS
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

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
}
- (instancetype)initWithRoot:(NSString *)root saves:(NSString *)saves font:(NSString *)font {
    if ((self = [super init])) {
        _root = [root copy];
        _name = [@"-appname=" stringByAppendingString:saves.lastPathComponent];
        _data = [NSString stringWithFormat:@"-datapath=%@/", saves];
    }
    return self;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_started) return;
    _started = YES;
    _host = self.view.window;
    SDL_SetMainReady();
    char *args[] = {(char *)NSBundle.mainBundle.executablePath.fileSystemRepresentation, (char *)_root.fileSystemRepresentation,
        (char *)_data.UTF8String, (char *)_name.UTF8String, nullptr};
    SDL_AppResult status = SDL_AppInit(&_state,4,args);
    _running = YES;
    if (status != SDL_APP_CONTINUE) { [self fail]; return; }
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(render:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (UIButton *)button:(NSString *)symbol title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.accessibilityLabel = title;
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
            [self button:@"xmark" title:@"退出" action:@selector(closeGame)],
            [self button:@"ellipsis" title:@"游戏菜单" action:@selector(rightClick)]]];
        _controls.spacing = 8; _controls.translatesAutoresizingMaskIntoConstraints = NO;
        [window addSubview:_controls];
        [NSLayoutConstraint activateConstraints:@[
            [_controls.leadingAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.leadingAnchor constant:8],
            [_controls.topAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.topAnchor constant:6]]];
        break;
    }
    SDL_free(windows);
}
- (void)render:(CADisplayLink *)link {
    if (!_running || _busy) return;
    _busy = YES;
    SDL_Event event;
    SDL_AppResult result = SDL_APP_CONTINUE;
    while (result == SDL_APP_CONTINUE && SDL_PollEvent(&event)) result = SDL_AppEvent(_state,&event);
    if (result == SDL_APP_CONTINUE) result = SDL_AppIterate(_state);
    _busy = NO;
    if (result == SDL_APP_FAILURE) { [self fail]; return; }
    if (result == SDL_APP_SUCCESS) { [self closeGame]; return; }
    if (!_controls) [self attachControls];
}
- (void)rightClick {
    SDL_Window *window = SDL_GetMouseFocus();
    if (!window) window = SDL_GetKeyboardFocus();
    if (!window) return;
    for (int i=0; i<2; i++) {
        SDL_Event e = {};
        e.type = i ? SDL_EVENT_MOUSE_BUTTON_UP : SDL_EVENT_MOUSE_BUTTON_DOWN;
        e.button.windowID = SDL_GetWindowID(window);
        e.button.button = SDL_BUTTON_RIGHT; e.button.down = !i;
        SDL_GetMouseState(&e.button.x, &e.button.y);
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
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)fail {
    NSString *reason = [NSString stringWithUTF8String:SDL_GetError()];
    [self stop];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds,18,20)];
    label.numberOfLines = 0; label.textColor = UIColor.whiteColor;
    label.text = [@"KiriKiri Z 启动失败，请检查启动脚本和所需插件。\n" stringByAppendingString:reason ?: @""];
    [self.view addSubview:label];
}
@end
