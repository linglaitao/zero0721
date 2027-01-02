#import "Stage.h"
#import <objc/runtime.h>
#import <objc/message.h>

static const void *ZRStageExitKey = &ZRStageExitKey;

@implementation ZRStage
+ (UIViewController *)open:(NSString *)port root:(NSString *)root saves:(NSString *)saves {
    NSDictionary *classes = @{@"ZeroONS":@"ZROnsStage", @"ZeroKiri":@"ZRKrkrStage", @"AetherRenpy":@"ZRRenpyStage"};
    NSString *name = classes[port];
    if (!name) return nil;
    NSBundle *app = NSBundle.mainBundle;
    if (![port isEqual:@"AetherRenpy"]) {
        NSString *path = [app.privateFrameworksPath stringByAppendingPathComponent:[port stringByAppendingString:@".framework"]];
        NSBundle *framework = [NSBundle bundleWithPath:path];
        if (![framework loadAndReturnError:nil]) return nil;
    }
    Class type = NSClassFromString(name);
    if (![type isSubclassOfClass:UIViewController.class] || ![type instancesRespondToSelector:@selector(initWithRoot:saves:font:)]) return nil;
    NSString *font = [app.bundlePath stringByAppendingPathComponent:@"PortAssets/font.ttf"];
    if ([port isEqual:@"ZeroONS"]) {
        NSString *onsFont = [app.bundlePath stringByAppendingPathComponent:@"PortAssets/OnsFont.ttf"];
        // Use the full host font by default. The observatory subset only contains
        // the glyphs used by that story. An explicit game default.ttf still wins.
        if (![NSFileManager.defaultManager fileExistsAtPath:font]) font = onsFont;
    }
    UIViewController<ZRController> *controller = [(id<ZRController>)[type alloc] initWithRoot:root saves:saves font:font];
    return controller;
}
+ (void)setExitHandler:(void (^)(void))handler forController:(UIViewController *)controller {
    objc_setAssociatedObject(controller, ZRStageExitKey, handler, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
+ (void)exitController:(UIViewController *)controller {
    void (^handler)(void) = objc_getAssociatedObject(controller, ZRStageExitKey);
    if (handler) handler();
    else [controller dismissViewControllerAnimated:YES completion:nil];
}
+ (UIWindow *)overlayWindowForController:(UIViewController *)controller {
    if (!controller) return nil;
    SEL selector = NSSelectorFromString(@"dialWindow");
    if ([controller respondsToSelector:selector]) {
        UIWindow *window = ((UIWindow *(*)(id, SEL))objc_msgSend)(controller, selector);
        if (window) return window;
    }
    // Prebuilt engine frameworks can predate -dialWindow. The engine attaches its
    // SDL window to the host window scene, so fall back to the other visible window
    // in that scene, preferring the key window the engine just raised.
    UIWindow *host = controller.view.window;
    UIWindowScene *scene = host.windowScene;
    if (!scene) return nil;
    UIWindow *found = nil;
    for (UIWindow *window in scene.windows) {
        if (window == host || window.hidden || window.alpha < 0.5) continue;
        CGRect bounds = window.bounds;
        if (CGRectGetWidth(bounds) < 200 || CGRectGetHeight(bounds) < 200) continue;
        if (window.isKeyWindow) return window;
        if (!found) found = window;
    }
    return found;
}
+ (void)command:(NSString *)command controller:(UIViewController *)controller {
    id<ZRController> stage = (id<ZRController>)controller;
    if ([command isEqual:@"stop"] && [controller respondsToSelector:@selector(stop)]) [stage stop];
    else if ([command isEqual:@"menu"] && [controller respondsToSelector:@selector(rightClick)]) [stage rightClick];
    else if ([controller respondsToSelector:@selector(sendKey:)]) [stage sendKey:command];
}
@end
