// Standalone iOS host for the exact same static-core framework the app ships.
#import "Stage.h"

@interface KiriProbe : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

@implementation KiriProbe
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSString *home = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = [home stringByAppendingPathComponent:@"data"];
    NSString *games = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"data"];
    NSError *error = nil;
    if (![fm copyItemAtPath:games toPath:root error:&error]) {
        NSLog(@"Probe copy failed %@", error);
        return NO;
    }
    UIViewController *stage = [ZRStage open:@"ZeroKiri" root:root saves:home];
    if (!stage) {
        NSLog(@"Probe cannot load ZeroKiri");
        return NO;
    }
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = stage;
    [self.window makeKeyAndVisible];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [ZRStage command:@"save1" controller:stage];
    });
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(KiriProbe.class));
    }
}
