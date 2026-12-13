#import <Foundation/Foundation.h>

typedef enum {
    EMRunActive,
    EMRunFinished,
    EMRunFailed,
    EMRunInterrupted
} EMRunStatus;

@interface EMRunLogEntry : NSObject
@property(nonatomic, readonly) EMRunStatus status;
@property(nonatomic, readonly) NSDate *startedAt;
@property(nonatomic, readonly) NSString *midlet;
@property(nonatomic, readonly) NSString *statusTitle;
@property(nonatomic, readonly) NSString *summary;
@property(nonatomic, readonly) NSString *output;
+ (NSArray *)entriesInDirectory:(NSString *)directory;
@end

@interface EMRunLog : NSObject
- (id)initWithDirectory:(NSString *)directory midlet:(NSString *)midlet
              className:(NSString *)className archive:(NSString *)archive screen:(NSString *)screen;
- (void)appendBytes:(const char *)bytes length:(NSUInteger)length;
- (EMRunLogEntry *)finishWithError:(NSString *)error;
@end
