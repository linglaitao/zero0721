#import "Stage.h"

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
    UIViewController<ZRController> *controller = [(id<ZRController>)[type alloc] initWithRoot:root saves:saves font:font];
    return controller;
}
+ (void)command:(NSString *)command controller:(UIViewController *)controller {
    id<ZRController> stage = (id<ZRController>)controller;
    if ([command isEqual:@"stop"] && [controller respondsToSelector:@selector(stop)]) [stage stop];
    else if ([command isEqual:@"menu"] && [controller respondsToSelector:@selector(rightClick)]) [stage rightClick];
    else if ([controller respondsToSelector:@selector(sendKey:)]) [stage sendKey:command];
}
@end
