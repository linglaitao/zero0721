// The native host and the Renios framework are generated together at a pinned revision.
#if __has_include("renpy_native_ios.mm")
#import "Stage.h"
#include "renpy_native_ios.mm"
#include <unistd.h>

@interface ZRRenpyStage : UIViewController <ZRController>
@end

@implementation ZRRenpyStage {
    NSString *_root, *_save, *_font, *_session;
    void *_handle;
    CADisplayLink *_display;
    int _frame;
}
- (instancetype)initWithRoot:(NSString *)root saves:(NSString *)saves font:(NSString *)font {
    if ((self = [super init])) {
        _root = [root copy]; _save = [saves copy]; _font = [font copy];
    }
    return self;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_handle || _session) return;
    NSString *app = NSBundle.mainBundle.bundlePath;
    NSString *sdk = [app stringByAppendingPathComponent:@"renpy-runtime"];
    _session = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *issue = nil;
    for (NSString *path in @[_session, _save]) {
        if (![fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&issue]) {
            [self failed:issue.localizedDescription]; return;
        }
    }
    for (NSString *name in @[@"embedded.py", @"host.py", @"overlay.rpy"]) {
        NSString *from = [[app stringByAppendingPathComponent:@"PortAssets"] stringByAppendingPathComponent:name];
        if (![fm copyItemAtPath:from toPath:[_session stringByAppendingPathComponent:name] error:&issue]) {
            [self failed:issue.localizedDescription]; return;
        }
    }
    NSDictionary *info = @{@"game":_root, @"sdk":sdk, @"saves":_save, @"ui_font":_font,
                            @"parent_pid":@(getpid()), @"embedded":@YES, @"debug":@NO};
    NSString *path = [_session stringByAppendingPathComponent:@"manifest.json"];
    NSData *data = [NSJSONSerialization dataWithJSONObject:info options:0 error:&issue];
    if (![data writeToFile:path options:NSDataWritingAtomic error:&issue]) { [self failed:issue.localizedDescription]; return; }
    self.view.backgroundColor = UIColor.blackColor;
    char *error = nullptr;
    NSLog(@"RenpyStage: native open begin sdk=%@", sdk);
    _handle = aether_renpy_native_open((uint64_t)(__bridge void *)self.view, sdk.UTF8String, path.UTF8String,
        [_session stringByAppendingPathComponent:@"embedded.py"].UTF8String,
        [sdk stringByAppendingPathComponent:@"lib/python3.12/site-packages"].UTF8String, &error);
    NSLog(@"RenpyStage: native open end handle=%@", _handle ? @"ok" : @"null");
    if (!_handle) { [self failed:error ? [NSString stringWithUTF8String:error] : @"Renios 初始化失败"]; free(error); return; }
    // Aether's container disables hitTest; touches land on self.view and reach us
    // through the view controller responder chain without an overlay subview.
    [self resize];
    _display = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    [_display addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pause:) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resume:) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)failed:(NSString *)message {
    NSLog(@"RenpyStage failed: %@", message);
    [self stop];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds, 18, 12)];
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    label.numberOfLines = 0; label.textColor = UIColor.whiteColor;
    label.accessibilityIdentifier = @"native-error";
    label.text = [@"Ren’Py 无法启动\n" stringByAppendingString:message ?: @"请检查游戏数据和版本。"];
    [self.view addSubview:label];
}
- (void)resize {
    if (_handle && self.view.bounds.size.width > 0 && self.view.bounds.size.height > 0)
        aether_renpy_native_rect(_handle,0,0,1,1);
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self resize]; }
- (void)frame:(CADisplayLink *)link {
    if (!_handle) return;
    // SDL can reapply the full UIWindow frame after a system menu closes.
    // Keep its drawable in the same bounds used for normalized input.
    AetherRenpyNativeHost *host = (__bridge AetherRenpyNativeHost *)_handle;
    if (host.view && host.view.superview == host.parent &&
        !CGRectEqualToRect(host.view.frame, host.parent.bounds)) {
        host.view.frame = host.parent.bounds;
        [host.view setNeedsLayout];
        [host.view layoutIfNeeded];
    }
    if (!aether_renpy_native_step(_handle)) { [self failed:@"原生渲染循环已停止。"]; return; }
    if (++_frame % 20 != 0) return;
    NSData *data = [NSData dataWithContentsOfFile:[_session stringByAppendingPathComponent:@"state.json"]];
    if (!data || data.length > 1048576) return;
    NSDictionary *state = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![state isKindOfClass:NSDictionary.class]) return;
    if ([state[@"phase"] isEqual:@"error"] || [state[@"phase"] isEqual:@"failed"]) {
        [self failed:[state[@"error"] description]];
    } else if ([state[@"phase"] isEqual:@"exited"]) {
        [self stop];
        [ZRStage exitController:self];
    }
}
- (void)send:(NSDictionary *)event {
    if (!_handle) return;
    NSData *data = [NSJSONSerialization dataWithJSONObject:event options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (json) aether_renpy_native_input(_handle,json.UTF8String);
}
- (void)sendKey:(NSString *)key {
    for (NSNumber *down in @[@YES,@NO]) [self send:@{@"type":@"key",@"key":key,@"pressed":down}];
}
- (void)rightClick { [self sendKey:@"esc"]; }
- (void)touch:(UITouch *)touch kind:(NSString *)kind down:(BOOL)down {
    CGPoint p = [touch locationInView:self.view];
    CGSize size = self.view.bounds.size;
    if (size.width < 1 || size.height < 1) return;
    [self send:@{@"type":kind,@"button":@1,@"touch":@YES,@"pressed":@(down),@"x":@(p.x/size.width),@"y":@(p.y/size.height)}];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touch:touches.anyObject kind:@"button" down:YES]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touch:touches.anyObject kind:@"button" down:NO]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touch:touches.anyObject kind:@"move" down:YES]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }
- (void)pause:(NSNotification *)note { if (_handle) aether_renpy_native_pause(_handle,true); }
- (void)resume:(NSNotification *)note { if (_handle) aether_renpy_native_pause(_handle,false); }
- (void)stop {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_display invalidate]; _display=nil;
    if (_handle) { aether_renpy_native_close(_handle); _handle=nullptr; }
    if (_session) [NSFileManager.defaultManager removeItemAtPath:_session error:nil];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [self stop]; }
@end
#endif
