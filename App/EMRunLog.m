#import "EMRunLog.h"
#import "EMLocalization.h"
#include "EMLogStream.h"
#include <errno.h>
#include <string.h>

static NSString *ProcessIdentifier(void)
{
    static NSString *identifier;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        identifier = [[[NSProcessInfo processInfo] globallyUniqueString] copy];
    });
    return identifier;
}

static NSString *FilePath(NSString *base, NSString *extension)
{
    return [base stringByAppendingPathExtension:extension];
}

static NSString *IOError(int error)
{
    return error ? [NSString stringWithUTF8String:strerror(error)] : nil;
}

@interface EMRunLogEntry ()
@property(nonatomic, copy) NSString *base;
@property(nonatomic, copy) NSDictionary *metadata;
- (id)initWithBase:(NSString *)base metadata:(NSDictionary *)metadata;
@end

@implementation EMRunLogEntry

- (id)initWithBase:(NSString *)base metadata:(NSDictionary *)metadata
{
    self = [super init];
    if (self) {
        _base = [base copy];
        _metadata = [metadata copy];
    }
    return self;
}

- (void)dealloc
{
    [_base release];
    [_metadata release];
    [super dealloc];
}

+ (NSArray *)entriesInDirectory:(NSString *)directory
{
    if (![directory length]) return [NSArray array];
    NSFileManager *files = [NSFileManager defaultManager];
    NSMutableArray *entries = [NSMutableArray array];
    for (NSString *name in [files contentsOfDirectoryAtPath:directory error:NULL]) {
        if (![[name pathExtension] isEqualToString:@"plist"]) continue;
        NSString *path = [directory stringByAppendingPathComponent:name];
        NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfFile:path];
        if (![[metadata objectForKey:@"startedAt"] isKindOfClass:[NSDate class]] ||
            ![[metadata objectForKey:@"midlet"] isKindOfClass:[NSString class]]) continue;
        EMRunLogEntry *entry = [[EMRunLogEntry alloc] initWithBase:[path stringByDeletingPathExtension] metadata:metadata];
        [entries addObject:entry];
        [entry release];
    }
    return [entries sortedArrayUsingComparator:^NSComparisonResult(EMRunLogEntry *a, EMRunLogEntry *b) {
        return [b.startedAt compare:a.startedAt];
    }];
}

- (NSDate *)startedAt
{
    return [_metadata objectForKey:@"startedAt"];
}

- (NSString *)midlet
{
    return [_metadata objectForKey:@"midlet"];
}

- (EMRunStatus)status
{
    NSString *status = [_metadata objectForKey:@"status"];
    if ([status isEqualToString:@"finished"]) return EMRunFinished;
    if ([status isEqualToString:@"failed"]) return EMRunFailed;
    if ([[_metadata objectForKey:@"process"] isEqualToString:ProcessIdentifier()]) return EMRunActive;
    return EMRunInterrupted;
}

- (NSString *)statusTitle
{
    switch (self.status) {
        case EMRunActive: return EMLocalized(@"logs.status_running");
        case EMRunFinished: return EMLocalized(@"logs.status_finished");
        case EMRunFailed: return EMLocalized(@"logs.status_failed");
        case EMRunInterrupted: return EMLocalized(@"logs.status_interrupted");
    }
    return @"";
}

- (NSString *)summary
{
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = EMInterfaceLocale();
    formatter.dateStyle = NSDateFormatterMediumStyle;
    formatter.timeStyle = NSDateFormatterMediumStyle;
    NSMutableString *summary = [NSMutableString stringWithFormat:@"%@\n%@  ·  %@\n",
                                self.midlet, self.statusTitle, [formatter stringFromDate:self.startedAt]];
    [formatter release];
    [summary appendFormat:EMLocalized(@"logs.run_info"),
        [_metadata objectForKey:@"archive"], [_metadata objectForKey:@"className"], [_metadata objectForKey:@"screen"]];
    NSString *reason = [_metadata objectForKey:@"error"];
    if (self.status == EMRunInterrupted) reason = EMLocalized(@"logs.interrupted_reason");
    if ([reason length]) [summary appendFormat:@"\n%@\n", reason];
    NSString *writeError = [_metadata objectForKey:@"writeError"];
    if ([writeError length]) [summary appendFormat:EMLocalized(@"logs.write_error_format"), writeError];
    return summary;
}

- (NSString *)output
{
    NSData *older = [NSData dataWithContentsOfFile:FilePath(_base, @"prev")];
    NSData *newer = [NSData dataWithContentsOfFile:FilePath(_base, @"log")];
    NSMutableData *data = [NSMutableData data];
    if (older) [data appendData:older];
    if (newer) [data appendData:newer];
    if (![data length]) return @"";

    // Rotation can cut a UTF-8 character at the start of the retained tail.
    const unsigned char *bytes = [data bytes];
    NSUInteger skip = 0;
    while (skip < [data length] && (bytes[skip] & 0xc0) == 0x80) skip++;
    NSString *decoded = [[[NSString alloc] initWithBytes:bytes + skip length:[data length] - skip
                                                encoding:NSUTF8StringEncoding] autorelease];
    if (!decoded) decoded = [[[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] autorelease];
    return decoded ?: @"";
}
@end

@implementation EMRunLog {
    NSString *_base;
    NSMutableDictionary *_metadata;
    EMLogStream *_stream;
}

- (id)initWithDirectory:(NSString *)directory midlet:(NSString *)midlet className:(NSString *)className
                 archive:(NSString *)archive screen:(NSString *)screen
{
    self = [super init];
    if (!self) return nil;
    NSFileManager *files = [NSFileManager defaultManager];
    NSDictionary *permissions = [NSDictionary dictionaryWithObject:[NSNumber numberWithInt:0700]
                                                            forKey:NSFilePosixPermissions];
    if (![directory length] ||
        ![files createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:permissions error:NULL]) {
        [self release];
        return nil;
    }

    CFUUIDRef uuid = CFUUIDCreate(kCFAllocatorDefault);
    CFStringRef identity = uuid ? CFUUIDCreateString(kCFAllocatorDefault, uuid) : NULL;
    if (uuid) CFRelease(uuid);
    if (!identity) {
        [self release];
        return nil;
    }
    _base = [[directory stringByAppendingPathComponent:(NSString *)identity] copy];
    CFRelease(identity);
    _metadata = [[NSMutableDictionary alloc] initWithObjectsAndKeys:[NSDate date], @"startedAt",
        midlet ?: @"", @"midlet", className ?: @"", @"className", archive ?: @"", @"archive",
        screen ?: @"", @"screen", ProcessIdentifier(), @"process", @"active", @"status", nil];

    NSString *metaPath = FilePath(_base, @"plist");
    if (![_metadata writeToFile:metaPath atomically:YES]) {
        [self release];
        return nil;
    }
    _stream = EMLogStreamOpen([FilePath(_base, @"log") fileSystemRepresentation],
                              [FilePath(_base, @"prev") fileSystemRepresentation]);
    if (!_stream) {
        [_metadata setObject:IOError(errno) ?: EMLocalized(@"logs.file_unavailable") forKey:@"writeError"];
        [_metadata writeToFile:metaPath atomically:YES];
    }

    NSArray *entries = [EMRunLogEntry entriesInDirectory:directory];
    for (NSUInteger i = 12; i < [entries count]; i++) {
        EMRunLogEntry *entry = [entries objectAtIndex:i];
        if ([entry.base isEqualToString:_base] || entry.status == EMRunActive) continue;
        for (NSString *suffix in [NSArray arrayWithObjects:@"plist", @"log", @"prev", nil]) {
            [files removeItemAtPath:FilePath(entry.base, suffix) error:NULL];
        }
    }
    return self;
}

- (void)dealloc
{
    EMLogStreamClose(_stream);
    [_base release];
    [_metadata release];
    [super dealloc];
}

- (void)appendBytes:(const char *)bytes length:(NSUInteger)length
{
    EMLogStreamWrite(_stream, bytes, length);
}

- (EMRunLogEntry *)finishWithError:(NSString *)error
{
    int writeError = EMLogStreamClose(_stream);
    _stream = NULL;
    if (writeError) [_metadata setObject:IOError(writeError) ?: EMLocalized(@"logs.file_unavailable") forKey:@"writeError"];
    [_metadata setObject:error ? @"failed" : @"finished" forKey:@"status"];
    if (error) [_metadata setObject:error forKey:@"error"];
    if (![_metadata writeToFile:FilePath(_base, @"plist") atomically:YES]) {
        [_metadata setObject:EMLocalized(@"logs.result_save_failed") forKey:@"writeError"];
    }
    return [[[EMRunLogEntry alloc] initWithBase:_base metadata:_metadata] autorelease];
}
@end
