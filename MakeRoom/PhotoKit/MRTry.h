#import <Foundation/Foundation.h>
#import <Photos/Photos.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs the block and returns the NSException it raised, or nil when it finished normally.
/// Swift cannot catch NSExceptions, so every private PhotoKit call goes through this.
FOUNDATION_EXPORT NSException * _Nullable MRTry(void (NS_NOESCAPE ^ _Nonnull block)(void));

/// Reads `[object valueForKey:key]` with the call itself inside @try/@catch, so no Swift frame sits between
/// the raise and the catch. Returns nil when the key is missing, the value is nil, or anything raised.
/// The key always comes from the caller; no key name lives in this file.
FOUNDATION_EXPORT id _Nullable MRValueForKey(NSObject *object, NSString *key);

/// Copies nothing: sets `value` for `key` on `options`, fetches assets with them and collects the local
/// identifiers, all inside @try/@catch. Returns nil when anything raised.
FOUNDATION_EXPORT NSSet<NSString *> * _Nullable MRFetchIDsWithOption(PHFetchOptions *options, NSString *key, id value);

NS_ASSUME_NONNULL_END
