#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
__attribute__((visibility("default")))
@interface ZROnsStage : UIViewController
- (instancetype)initWithRoot:(NSString *)root saves:(NSString *)saves font:(NSString *)font;
- (void)stop;
- (void)rightClick;
@end
NS_ASSUME_NONNULL_END
