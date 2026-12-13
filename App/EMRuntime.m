#import "EMRuntime.h"
#import "EMLocalization.h"
#import "EMRunLog.h"
#import "EMAudio.h"
#import "EMHTTP.h"
#include "EMSocket.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>
#include <time.h>
#include "midp/midp.h"
#include "util/zip.h"
#include "vm/vm.h"

#define EVENT_CAPACITY 128
#define LOG_CAPACITY 4096

static pthread_mutex_t stateLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t inputChanged = PTHREAD_COND_INITIALIZER;
static EMRuntime *activeRuntime;
static jmp_buf vmFailure;
static char failureMessage[512];

@interface EMRuntime () {
@public
    NSString *_archive;
    NSString *_mainClass;
    NSString *_name;
    NSString *_logDirectory;
    EMRunLog *_journal;
    NSData *_jad;
    NSString *_storage;
    CGSize _size;
    NjEvent _events[EVENT_CAPACITY];
    unsigned _eventCount;
    BOOL _suspending;
    BOOL _suspended;
    BOOL _stopping;
    int64_t _stopDeadline;
    uint32_t *_frame;
    NSUInteger _frameGeneration;
    NSArray *_labels;
    char _log[LOG_CAPACITY];
    unsigned _logLength;
}
- (NSString *)run;
@end

int64_t pal_time_ms(void)
{
    return (int64_t)(CACurrentMediaTime() * 1000.0);
}

int64_t pal_epoch_ms(void)
{
    struct timeval now;
    gettimeofday(&now, NULL);
    return (int64_t)now.tv_sec * 1000 + now.tv_usec / 1000;
}

void pal_console_write(const char *text, int length)
{
    if (length <= 0) return;
    EMRuntime *runtime = activeRuntime;
    if (!runtime) return;
    [runtime->_journal appendBytes:text length:(NSUInteger)length];
    unsigned count = MIN((unsigned)length, LOG_CAPACITY - 1);
    unsigned oldCount = MIN(runtime->_logLength, LOG_CAPACITY - 1 - count);
    memmove(runtime->_log, runtime->_log + runtime->_logLength - oldCount, oldCount);
    memcpy(runtime->_log + oldCount, text + length - count, count);
    runtime->_logLength = oldCount + count;
    runtime->_log[runtime->_logLength] = 0;
    fwrite(text, 1, (size_t)length, stderr);
}

bool pal_poll_event(NjEvent *event)
{
    EMRuntime *runtime = activeRuntime;
    pthread_mutex_lock(&stateLock);
    BOOL ready = NO;
    if (runtime->_stopping && pal_time_ms() >= runtime->_stopDeadline) {
        *event = (NjEvent){EV_QUIT, 0, 0};
        ready = YES;
    } else if (runtime->_eventCount) {
        *event = runtime->_events[0];
        runtime->_eventCount--;
        memmove(runtime->_events, runtime->_events + 1,
                runtime->_eventCount * sizeof(NjEvent));
        ready = YES;
    }
    pthread_mutex_unlock(&stateLock);
    return ready;
}

void pal_wait(int64_t deadline)
{
    EMRuntime *runtime = activeRuntime;
    pthread_mutex_lock(&stateLock);
    if (runtime->_stopping && (deadline < 0 || deadline > runtime->_stopDeadline)) {
        deadline = runtime->_stopDeadline;
    }
    if (!runtime->_eventCount) {
        if (deadline < 0) {
            pthread_cond_wait(&inputChanged, &stateLock);
        } else {
            int64_t remaining = deadline - pal_time_ms();
            if (remaining > 0) {
                struct timespec delay = {(time_t)(remaining / 1000), (long)(remaining % 1000) * 1000000L};
                pthread_cond_timedwait_relative_np(&inputChanged, &stateLock, &delay);
            }
        }
    }
    pthread_mutex_unlock(&stateLock);
}

static void PollRuntime(void)
{
    EMRuntime *runtime = activeRuntime;
    pthread_mutex_lock(&stateLock);
    while (runtime->_suspended && runtime->_suspending && !runtime->_stopping) {
        pthread_cond_wait(&inputChanged, &stateLock);
    }
    BOOL expired = runtime->_stopping && pal_time_ms() >= runtime->_stopDeadline;
    pthread_mutex_unlock(&stateLock);
    if (expired) vm.exit_requested = true;
    else midp_poll();
}

void emulu_pause_ready(void)
{
    // Called after Java's pauseApp so the scheduler can suspend all MIDlet threads.
    pthread_mutex_lock(&stateLock);
    activeRuntime->_suspended = activeRuntime->_suspending;
    pthread_mutex_unlock(&stateLock);
}

void pal_screen_size(int *width, int *height)
{
    *width = (int)activeRuntime->_size.width;
    *height = (int)activeRuntime->_size.height;
}

void pal_present(const uint16_t *pixels, int width, int height)
{
    EMRuntime *runtime = activeRuntime;
    if (width != (int)runtime->_size.width || height != (int)runtime->_size.height) return;
    pthread_mutex_lock(&stateLock);
    uint32_t *frame = runtime->_frame;
    int count = width * height;
    for (int i = 0; i < count; i++) {
        unsigned color = pixels[i];
        unsigned r = color & 31;
        unsigned g = (color >> 5) & 31;
        unsigned b = (color >> 10) & 31;
        frame[i] = 0xff000000u | ((r * 255 / 31) << 16) | ((g * 255 / 31) << 8) | (b * 255 / 31);
    }
    runtime->_frameGeneration++;
    pthread_mutex_unlock(&stateLock);
}

void pal_soft_labels(const char *left, const char *right)
{
    @autoreleasepool {
        NSString *first = left ? [NSString stringWithUTF8String:left] : nil;
        NSString *second = right ? [NSString stringWithUTF8String:right] : nil;
        NSArray *labels = [NSArray arrayWithObjects:first ?: @"", second ?: @"", nil];
        pthread_mutex_lock(&stateLock);
        [activeRuntime->_labels release];
        activeRuntime->_labels = [labels retain];
        pthread_mutex_unlock(&stateLock);
    }
}

const char *pal_data_dir(void)
{
    // The NSString stays owned by the active runtime throughout VM execution.
    return [activeRuntime->_storage UTF8String];
}

void pal_fatal(const char *message)
{
    snprintf(failureMessage, sizeof failureMessage, "%s", message);
    longjmp(vmFailure, 1);
}

static int RunVM(Zip *system, Zip *archive, NSData *jad, const char *className)
{
    volatile bool ownsArchives = false;
    if (setjmp(vmFailure)) {
        if (!ownsArchives) {
            zip_close(system);
            zip_close(archive);
        }
        return 1;
    }
    volatile int stackAnchor = 0;
    heap_set_stack_base((void *)&stackAnchor);
    VMOptions options = {16 * 1024 * 1024, 8192, 512, false, false, false};
    // Register the archives first so shutdown always closes them after a failure.
    vm_init(&options);
    res_set_system(system);
    res_add_app_zip(archive);
    ownsArchives = true;
    midp_init();
    EMRegisterHTTP();
    EMRegisterSockets();
    if ([jad length]) res_set_jad([jad bytes], (uint32_t)[jad length]);
    const char *arguments[] = {"-midlet", className};
    if (!vm_boot(arguments, 2)) return 1;
    vm_poll_hook = PollRuntime;
    int code = vm_run();
    return vm.uncaught ? 1 : code;
}

static void QueueEvent(EMRuntime *runtime, NjEvent event)
{
    unsigned count = runtime->_eventCount;
    if (event.type == EV_POINTER_DRAG && count && runtime->_events[count - 1].type == event.type) {
        runtime->_events[count - 1] = event;
        return;
    }
    // Reserve room for key releases and lifecycle events during input bursts.
    if (count >= EVENT_CAPACITY - 16 &&
        (event.type == EV_POINTER_DRAG || event.type == EV_KEY_DOWN)) return;
    if (count == EVENT_CAPACITY) {
        memmove(runtime->_events, runtime->_events + 1, (count - 1) * sizeof(NjEvent));
        count--;
    }
    runtime->_events[count] = event;
    runtime->_eventCount = count + 1;
    pthread_cond_signal(&inputChanged);
}

@implementation EMRuntime

- (id)initWithArchive:(NSString *)archive className:(NSString *)className name:(NSString *)name
                  jad:(NSData *)jad storage:(NSString *)storage logs:(NSString *)logs size:(CGSize)size
{
    self = [super init];
    if (self) {
        _archive = [archive copy];
        _mainClass = [className copy];
        _name = [name copy];
        _logDirectory = [logs copy];
        _jad = [jad copy];
        _storage = [storage copy];
        _size = size;
        _frame = calloc((size_t)size.width * (size_t)size.height, sizeof *_frame);
        _labels = [[NSArray alloc] initWithObjects:@"", @"", nil];
    }
    return self;
}

- (void)dealloc
{
    free(_frame);
    [_archive release];
    [_mainClass release];
    [_name release];
    [_logDirectory release];
    [_journal release];
    [_jad release];
    [_storage release];
    [_labels release];
    [super dealloc];
}

- (void)startWithCompletion:(void (^)(NSString *error, EMRunLogEntry *entry))completion
{
    NSAssert([NSThread isMainThread], @"Start the VM from the UI thread");
    if (activeRuntime) {
        completion(EMLocalized(@"vm.busy"), nil);
        return;
    }
    activeRuntime = [self retain];
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient error:NULL];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSString *screen = [NSString stringWithFormat:@"%d × %d", (int)_size.width, (int)_size.height];
            _journal = [[EMRunLog alloc] initWithDirectory:_logDirectory midlet:_name className:_mainClass
                                                  archive:[_archive lastPathComponent] screen:screen];
            NSString *error = [self run];
            EMRunLogEntry *entry = [_journal finishWithError:error];
            [_journal release];
            _journal = nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                EMRuntime *finished = activeRuntime;
                activeRuntime = nil;
                [finished release];
                completion(error, entry);
            });
        }
    });
}

- (NSString *)run
{
    if (!_frame) return EMLocalized(@"vm.screen_memory");
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:_storage withIntermediateDirectories:YES
                                                   attributes:nil error:&error]) return [error localizedDescription];
    NSString *classlib = [[NSBundle mainBundle] pathForResource:@"classlib" ofType:@"jar"];
    Zip *system = classlib ? zip_open_file([classlib fileSystemRepresentation]) : NULL;
    if (!system) return EMLocalized(@"vm.classlib_unavailable");
    Zip *archive = zip_open_file([_archive fileSystemRepresentation]);
    if (!archive) {
        zip_close(system);
        return EMLocalized(@"library.problem_archive");
    }

    failureMessage[0] = 0;
    EMStartAudio();
    int code = RunVM(system, archive, _jad, [_mainClass UTF8String]);
    char status[48];
    int length = snprintf(status, sizeof status, "\nJVM exit code: %d\n", code);
    if (length > 0) [_journal appendBytes:status length:(NSUInteger)length];
    EMShutdownSockets();
    EMShutdownHTTP();
    midp_shutdown();
    vm_shutdown();
    EMStopAudio();
    if (code == 0) return nil;
    NSString *detail = failureMessage[0] ? [NSString stringWithUTF8String:failureMessage] : nil;
    if (!_journal && ![detail length] && _logLength) {
        detail = [[[NSString alloc] initWithBytes:_log length:_logLength encoding:NSUTF8StringEncoding] autorelease];
        if (!detail) detail = [[[NSString alloc] initWithBytes:_log length:_logLength encoding:NSISOLatin1StringEncoding] autorelease];
        if ([detail length] > 460) detail = [detail substringFromIndex:[detail length] - 460];
    }
    if (![detail length]) return EMLocalized(@"vm.generic_error");
    return [NSString stringWithFormat:EMLocalized(@"vm.error_format"), detail];
}

- (void)sendEvent:(NjEvent)event
{
    pthread_mutex_lock(&stateLock);
    if (!_stopping && !_suspending) QueueEvent(self, event);
    pthread_mutex_unlock(&stateLock);
}

- (void)setSuspended:(BOOL)suspended
{
    pthread_mutex_lock(&stateLock);
    if (!_stopping && suspended != _suspending) {
        _suspending = suspended;
        QueueEvent(self, (NjEvent){suspended ? EV_PAUSE : EV_RESUME, 0, 0});
        pthread_cond_signal(&inputChanged);
    }
    pthread_mutex_unlock(&stateLock);
    EMSuspendAudio(suspended);
}

- (void)stop
{
    pthread_mutex_lock(&stateLock);
    if (!_stopping) {
        _stopping = YES;
        _stopDeadline = pal_time_ms() + 600;
        _eventCount = 0;
        QueueEvent(self, (NjEvent){EV_STOP, 0, 0});
    }
    pthread_mutex_unlock(&stateLock);
}

- (CGImageRef)copyFrameAfter:(NSUInteger *)generation
{
    size_t width = (size_t)_size.width;
    size_t height = (size_t)_size.height;
    size_t rowBytes = width * sizeof *_frame;
    pthread_mutex_lock(&stateLock);
    if (_frameGeneration == *generation) {
        pthread_mutex_unlock(&stateLock);
        return NULL;
    }
    NSData *data = [[NSData alloc] initWithBytes:_frame length:rowBytes * height];
    *generation = _frameGeneration;
    pthread_mutex_unlock(&stateLock);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    [data release];
    CGColorSpaceRef colors = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(width, height, 8, 32, rowBytes, colors,
                                      kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst,
                                      provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(colors);
    CGDataProviderRelease(provider);
    return image;
}

- (NSArray *)softLabels
{
    pthread_mutex_lock(&stateLock);
    NSArray *value = [_labels retain];
    pthread_mutex_unlock(&stateLock);
    return [value autorelease];
}
@end
