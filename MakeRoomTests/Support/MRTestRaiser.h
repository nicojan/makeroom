#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Test-only helper whose method raises an NSException named "MRTest".
@interface MRTestRaiser : NSObject
+ (void)raise;
@end

NS_ASSUME_NONNULL_END
