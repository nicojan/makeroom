#import "MRTestRaiser.h"

@implementation MRTestRaiser
+ (void)raise {
    @throw [NSException exceptionWithName:@"MRTest" reason:@"test exception" userInfo:nil];
}
@end
