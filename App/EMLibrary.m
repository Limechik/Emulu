#import "EMLibrary.h"
#import "EMLocalization.h"
#import <CommonCrypto/CommonDigest.h>
#include "util/zip.h"

static const NSUInteger MetadataLimit = 256 * 1024;
static const unsigned long long ArchiveLimit = 64ULL * 1024 * 1024;

static NSString *Trim(NSString *value)
{
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static BOOL IsRegularFile(NSDictionary *attributes, unsigned long long limit)
{
    return [[attributes fileType] isEqualToString:NSFileTypeRegular] && [attributes fileSize] <= limit;
}

static NSDictionary *ReadProperties(NSData *data, BOOL manifest)
{
    if (!data) return nil;
    NSString *source = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if (!source) source = [[[NSString alloc] initWithData:data encoding:NSWindowsCP1252StringEncoding] autorelease];
    if (!source) source = [[[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] autorelease];
    source = [source stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    source = [source stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    if ([source hasPrefix:@"\uFEFF"]) source = [source substringFromIndex:1];

    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    NSString *key = nil;
    NSMutableString *value = nil;
    for (NSString *line in [source componentsSeparatedByString:@"\n"]) {
        if (manifest && key && [line hasPrefix:@" "]) {
            [value appendString:[line substringFromIndex:1]];
            continue;
        }
        if (key) [properties setObject:Trim(value) forKey:key];
        key = nil;
        if (manifest && [line length] == 0) break;
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound || colon.location == 0) continue;
        key = [Trim([line substringToIndex:colon.location]) lowercaseString];
        value = [NSMutableString stringWithString:[line substringFromIndex:colon.location + 1]];
    }
    if (key) [properties setObject:Trim(value) forKey:key];
    return properties;
}

static NSDictionary *ReadJAD(NSString *path, NSData **contents)
{
    if (!IsRegularFile([[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL],
                       MetadataLimit)) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSDictionary *properties = ReadProperties(data, NO);
    if (!properties) return nil;

    // Normalize legacy encodings and line endings before passing the JAD to the VM.
    NSMutableString *normalized = [NSMutableString string];
    NSString *original = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if (!original) original = [[[NSString alloc] initWithData:data encoding:NSWindowsCP1252StringEncoding] autorelease];
    if (!original) original = [[[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] autorelease];
    for (NSString *line in [original componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        if ([line length]) [normalized appendFormat:@"%@\n", line];
    }
    *contents = [normalized dataUsingEncoding:NSUTF8StringEncoding];
    return properties;
}

static NSString *SuiteDigest(NSString *identity)
{
    NSData *bytes = [identity dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1([bytes bytes], (CC_LONG)[bytes length], digest);
    NSMutableString *hex = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof digest; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

@interface EMMIDlet ()
@property(nonatomic, copy, readwrite) NSString *name;
@property(nonatomic, copy, readwrite) NSString *className;
@end
@implementation EMMIDlet
- (void)dealloc
{
    [_name release];
    [_className release];
    [super dealloc];
}
@end

@interface EMSuite ()
@property(nonatomic, copy, readwrite) NSString *path;
@property(nonatomic, copy, readwrite) NSString *title;
@property(nonatomic, copy, readwrite) NSString *subtitle;
@property(nonatomic, copy) NSString *problemKey;
@property(nonatomic, copy, readwrite) NSArray *midlets;
@property(nonatomic, copy, readwrite) NSData *jad;
@property(nonatomic, copy, readwrite) NSString *storagePath;
@property(nonatomic, copy, readwrite) NSString *logDirectory;
@property(nonatomic, copy, readwrite) NSString *settingsKey;
@property(nonatomic, copy, readwrite) NSString *controlSettingsKey;
@end
@implementation EMSuite
- (NSString *)problem
{
    return _problemKey ? EMLocalized(_problemKey) : nil;
}

- (void)dealloc
{
    [_path release];
    [_title release];
    [_subtitle release];
    [_problemKey release];
    [_midlets release];
    [_jad release];
    [_storagePath release];
    [_logDirectory release];
    [_settingsKey release];
    [_controlSettingsKey release];
    [super dealloc];
}
@end

@implementation EMLibrary {
    NSString *_documents;
    NSString *_supportRoot;
}

- (id)init
{
    self = [super init];
    if (self) {
        _documents = [[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) lastObject] copy];
        _gameDirectory = [@"/var/mobile/Emulu" copy];
        NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) lastObject];
        _supportRoot = [[library stringByAppendingPathComponent:@"Application Support/Emulu"] copy];
        [[NSFileManager defaultManager] createDirectoryAtPath:_gameDirectory withIntermediateDirectories:YES
                                                   attributes:nil error:NULL];
    }
    return self;
}

- (void)dealloc
{
    [_documents release];
    [_gameDirectory release];
    [_supportRoot release];
    [super dealloc];
}

- (NSDictionary *)jadForPath:(NSString *)jar candidates:(NSArray *)paths contents:(NSData **)data
{
    NSString *stem = [[jar lastPathComponent] stringByDeletingPathExtension];
    NSString *parent = [jar stringByDeletingLastPathComponent];
    NSDictionary *best = nil;
    NSInteger bestScore = 0;
    for (NSString *path in paths) {
        if (![[[path pathExtension] lowercaseString] isEqualToString:@"jad"]) continue;
        NSData *bytes = nil;
        NSDictionary *props = ReadJAD(path, &bytes);
        if (!props) continue;
        NSString *jarURL = [props objectForKey:@"midlet-jar-url"];
        NSString *referenced = [[[NSURL URLWithString:jarURL ?: @""] path] lastPathComponent];
        BOOL named = [referenced length] && [referenced caseInsensitiveCompare:[jar lastPathComponent]] == NSOrderedSame;
        BOOL sameStem = [stem caseInsensitiveCompare:[[path lastPathComponent] stringByDeletingPathExtension]] == NSOrderedSame;
        if (!named && ([referenced length] || !sameStem)) continue;
        NSInteger score = (named ? 2 : 1) + ([[path stringByDeletingLastPathComponent] isEqualToString:parent] ? 2 : 0);
        if (score <= bestScore) continue;
        best = props;
        *data = bytes;
        bestScore = score;
    }
    return best;
}

- (EMSuite *)suiteAtPath:(NSString *)path withDescriptors:(NSArray *)paths
{
    EMSuite *suite = [[[EMSuite alloc] init] autorelease];
    suite.path = path;
    suite.title = [[path lastPathComponent] stringByDeletingPathExtension];
    suite.subtitle = [path lastPathComponent];

    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    if (!IsRegularFile(attributes, ArchiveLimit)) {
        suite.problemKey = @"library.problem_file";
        return suite;
    }
    Zip *jar = zip_open_file([path fileSystemRepresentation]);
    if (!jar) {
        suite.problemKey = @"library.problem_archive";
        return suite;
    }
    ZipEntry *manifest = zip_find(jar, "META-INF/MANIFEST.MF");
    uint32_t length = 0;
    uint8_t *raw = manifest && manifest->usize <= MetadataLimit ? zip_read(jar, manifest, &length) : NULL;
    NSData *bytes = raw ? [NSData dataWithBytesNoCopy:raw length:length freeWhenDone:YES] : nil;
    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    NSDictionary *manifestProps = ReadProperties(bytes, YES);
    if (manifestProps) [properties addEntriesFromDictionary:manifestProps];
    NSData *jad = nil;
    NSDictionary *jadProps = [self jadForPath:path candidates:paths contents:&jad];
    if (jadProps) {
        [properties addEntriesFromDictionary:jadProps];
        suite.jad = jad;
    }

    NSMutableArray *midlets = [NSMutableArray array];
    for (NSUInteger i = 1; i <= 256; i++) {
        NSString *key = [NSString stringWithFormat:@"midlet-%lu", (unsigned long)i];
        NSArray *fields = [[properties objectForKey:key] componentsSeparatedByString:@","];
        if ([fields count] < 3) continue;
        NSString *className = Trim([fields lastObject]);
        if (![className length]) continue;
        NSString *relativeClassPath = [[className stringByReplacingOccurrencesOfString:@"." withString:@"/"] stringByAppendingString:@".class"];
        if (!zip_find(jar, [relativeClassPath UTF8String])) continue;
        EMMIDlet *midlet = [[EMMIDlet alloc] init];
        midlet.name = Trim([fields objectAtIndex:0]);
        if (![midlet.name length]) midlet.name = className;
        midlet.className = className;
        [midlets addObject:midlet];
        [midlet release];
    }
    zip_close(jar);
    suite.midlets = midlets;

    NSString *title = [properties objectForKey:@"midlet-name"];
    NSString *vendor = [properties objectForKey:@"midlet-vendor"];
    NSString *version = [properties objectForKey:@"midlet-version"];
    if ([title length]) suite.title = title;
    NSMutableArray *summary = [NSMutableArray array];
    if ([vendor length]) [summary addObject:vendor];
    if ([version length]) [summary addObject:version];
    if ([summary count]) suite.subtitle = [summary componentsJoinedByString:@" · "];
    if (![midlets count]) suite.problemKey = @"library.problem_midlet";

    NSString *identity = [title length] && [vendor length]
        ? [NSString stringWithFormat:@"%@\n%@", vendor, title]
        : [[path lastPathComponent] lowercaseString];
    NSString *digest = SuiteDigest(identity);
    suite.storagePath = [[_supportRoot stringByAppendingPathComponent:@"RMS"] stringByAppendingPathComponent:digest];
    suite.logDirectory = [[_supportRoot stringByAppendingPathComponent:@"Logs"] stringByAppendingPathComponent:digest];
    suite.settingsKey = [@"Emulu.Screen." stringByAppendingString:digest];
    suite.controlSettingsKey = [@"Emulu.Controls." stringByAppendingString:digest];
    return suite;
}

- (EMSuite *)demoSuite
{
    NSString *path = [[NSBundle mainBundle] pathForResource:@"EmuluDemo" ofType:@"jar"];
    return path ? [self suiteAtPath:path withDescriptors:nil] : nil;
}

- (NSArray *)suites
{
    NSFileManager *files = [NSFileManager defaultManager];
    NSArray *roots = [NSArray arrayWithObjects:_gameDirectory,
                      [_documents stringByAppendingPathComponent:@"Emulu"], _documents,
                      [_documents stringByAppendingPathComponent:@"Inbox"], nil];
    NSMutableArray *jars = [NSMutableArray array];
    NSMutableArray *descriptors = [NSMutableArray array];
    for (NSString *root in roots) {
        BOOL primary = [root isEqualToString:_gameDirectory];
        NSArray *names = [[files contentsOfDirectoryAtPath:root error:NULL]
                          sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
        for (NSString *name in names) {
            NSString *ext = [[name pathExtension] lowercaseString];
            NSString *path = [root stringByAppendingPathComponent:name];
            if ([ext isEqualToString:@"jar"]) {
                if (!primary && [files contentsEqualAtPath:path andPath:[_gameDirectory stringByAppendingPathComponent:name]]) continue;
                [jars addObject:path];
            }
            if ([ext isEqualToString:@"jad"]) [descriptors addObject:path];
        }
    }

    NSMutableArray *result = [NSMutableArray array];
    for (NSString *jar in jars) {
        @autoreleasepool {
            [result addObject:[self suiteAtPath:jar withDescriptors:descriptors]];
        }
    }
    return [result sortedArrayUsingComparator:^NSComparisonResult(EMSuite *a, EMSuite *b) {
        return [a.title localizedCaseInsensitiveCompare:b.title];
    }];
}

- (BOOL)importURL:(NSURL *)url error:(NSError **)error
{
    NSString *source = [[url path] stringByStandardizingPath];
    NSString *extension = [[source pathExtension] lowercaseString];
    BOOL isJad = [extension isEqualToString:@"jad"];
    NSFileManager *files = [NSFileManager defaultManager];
    NSDictionary *attributes = source ? [files attributesOfItemAtPath:source error:NULL] : nil;
    if (![url isFileURL] || (!isJad && ![extension isEqualToString:@"jar"]) ||
        !IsRegularFile(attributes, isJad ? MetadataLimit : ArchiveLimit)) {
        if (error) *error = [NSError errorWithDomain:@"Emulu" code:1 userInfo:
                             [NSDictionary dictionaryWithObject:EMLocalized(@"library.invalid_import")
                                                         forKey:NSLocalizedDescriptionKey]];
        return NO;
    }

    NSString *parent = [source stringByDeletingLastPathComponent];
    if ([parent isEqualToString:_gameDirectory]) return YES;
    NSString *destination = [_gameDirectory stringByAppendingPathComponent:[source lastPathComponent]];
    if ([files fileExistsAtPath:destination] && [files contentsEqualAtPath:source andPath:destination]) return YES;
    if (![files createDirectoryAtPath:_gameDirectory withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    return [files copyItemAtPath:source toPath:destination error:error];
}
@end
