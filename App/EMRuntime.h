#import <UIKit/UIKit.h>
#include "pal/pal.h"

@class EMRunLogEntry;

@interface EMRuntime : NSObject
- (id)initWithArchive:(NSString *)archive className:(NSString *)className name:(NSString *)name
                  jad:(NSData *)jad storage:(NSString *)storage logs:(NSString *)logs size:(CGSize)size;
- (void)startWithCompletion:(void (^)(NSString *error, EMRunLogEntry *entry))completion;
- (void)sendEvent:(NjEvent)event;
- (void)setSuspended:(BOOL)suspended;
- (void)stop;
- (CGImageRef)copyFrameAfter:(NSUInteger *)generation CF_RETURNS_RETAINED;
- (NSArray *)softLabels;
@end
