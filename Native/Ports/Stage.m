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
    SEL selector = NSSelectorFromString(@"dialWindow");
    if (controller && [controller respondsToSelector:selector]) {
        return ((UIWindow *(*)(id, SEL))objc_msgSend)(controller, selector);
    }
    return nil;
}
+ (void)command:(NSString *)command controller:(UIViewController *)controller {
    id<ZRController> stage = (id<ZRController>)controller;
    if ([command isEqual:@"stop"] && [controller respondsToSelector:@selector(stop)]) [stage stop];
    else if ([command isEqual:@"menu"] && [controller respondsToSelector:@selector(rightClick)]) [stage rightClick];
    else if ([controller respondsToSelector:@selector(sendKey:)]) [stage sendKey:command];
}
@end
