#import "MRTry.h"

NSException * _Nullable MRTry(void (NS_NOESCAPE ^ _Nonnull block)(void)) {
    @try {
        block();
        return nil;
    } @catch (NSException *exception) {
        return exception;
    }
}

id _Nullable MRValueForKey(NSObject *object, NSString *key) {
    @try {
        return [object valueForKey:key];
    } @catch (NSException *exception) {
        return nil;
    }
}

NSSet<NSString *> * _Nullable MRFetchIDsWithOption(PHFetchOptions *options, NSString *key, id value) {
    @try {
        [options setValue:value forKey:key];
        NSMutableSet<NSString *> *ids = [NSMutableSet set];
        PHFetchResult<PHAsset *> *result = [PHAsset fetchAssetsWithOptions:options];
        [result enumerateObjectsUsingBlock:^(PHAsset *asset, NSUInteger idx, BOOL *stop) {
            [ids addObject:asset.localIdentifier];
        }];
        return ids;
    } @catch (NSException *exception) {
        return nil;
    }
}
