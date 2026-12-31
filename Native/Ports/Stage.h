#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@protocol ZRController
- (instancetype)initWithRoot:(NSString *)root saves:(NSString *)saves font:(NSString *)font;
- (void)rightClick;
- (void)stop;
@optional
- (void)sendKey:(NSString *)key;
@end
@interface ZRStage : NSObject
+ (nullable UIViewController *)open:(NSString *)port root:(NSString *)root saves:(NSString *)saves NS_SWIFT_NAME(open(_:root:saves:));
+ (void)command:(NSString *)command controller:(UIViewController *)controller NS_SWIFT_NAME(send(_:to:));
@end
NS_ASSUME_NONNULL_END
