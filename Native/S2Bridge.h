#include "ArchiveReader.h"
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
/// The original engine owns global state. Only one session can be open, on the main thread.
@interface S2Session : NSObject
@property(nonatomic,readonly) UIView *viewport;
@property(nonatomic,copy,nullable) void (^ended)(NSString *message);
- (nullable NSString *)beginAt:(NSURL *)root saves:(NSURL *)folder NS_SWIFT_NAME(begin(root:saves:));
- (void)suspendEngine:(BOOL)paused NS_SWIFT_NAME(suspend(_:));
- (NSString *)checkpoint:(BOOL)restore NS_SWIFT_NAME(checkpoint(restore:));
- (void)shutdown;
@end
NS_ASSUME_NONNULL_END
