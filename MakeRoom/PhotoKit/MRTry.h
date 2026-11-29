#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs the block and returns the NSException it raised, or nil when it finished normally.
/// Swift cannot catch NSExceptions, so every private PhotoKit call goes through this.
FOUNDATION_EXPORT NSException * _Nullable MRTry(void (NS_NOESCAPE ^ _Nonnull block)(void));

NS_ASSUME_NONNULL_END
