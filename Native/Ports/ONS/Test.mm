#import "Port.h"
@interface App : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation App
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    NSString *dir = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"demo"];
    self.window.rootViewController = [[ZROnsStage alloc] initWithRoot:dir saves:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"] font:[dir stringByAppendingPathComponent:@"font/midnight.ttf"]];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(App.class)); }
}
