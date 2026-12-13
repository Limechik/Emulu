#import "EMTheme.h"
@class EMRunLogEntry;

@interface EMJournalController : EMThemedTableController
- (id)initWithDirectory:(NSString *)directory;
@end

UIViewController *EMLogDetails(EMRunLogEntry *entry, NSString *fallback);
