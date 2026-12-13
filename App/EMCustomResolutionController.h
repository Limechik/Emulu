#import "EMTheme.h"

BOOL EMResolutionIsSupported(CGSize size);

@interface EMCustomResolutionController : EMThemedTableController
- (id)initWithSize:(CGSize)size save:(void (^)(CGSize size))save;
@end
