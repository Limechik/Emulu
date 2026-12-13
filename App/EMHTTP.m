#import <Foundation/Foundation.h>
#include "EMHTTP.h"
#include "vm/vm.h"

static const NSUInteger ResponseLimit = 4 * 1024 * 1024;
static const NSUInteger RequestLimit = 1024 * 1024;

@interface EMHTTPRequest : NSObject
@property(nonatomic, readonly) BOOL ready;
@property(nonatomic, readonly) NSInteger status;
@property(nonatomic, readonly) NSString *error;
@property(nonatomic, readonly) NSArray *headers;
@property(nonatomic, readonly) NSData *body;
- (void)start:(NSURLRequest *)request;
- (void)cancel;
@end

@implementation EMHTTPRequest {
    NSURLConnection *_connection;
    NSMutableData *_received;
    NSTimer *_deadline;
    BOOL _finished;
}

- (BOOL)ready
{
    @synchronized (self) {
        return _finished;
    }
}

- (void)finish:(NSString *)error
{
    // All writes occur on the main run loop. The VM only reads the snapshots after ready.
    @synchronized (self) {
        if (_finished) return;
        // Releasing the timer and connection may release their last references to the delegate.
        [self retain];
        _error = [error copy];
        _body = _received;
        _received = nil;
        _finished = YES;
    }
    [_deadline invalidate];
    [_deadline release];
    _deadline = nil;
    [_connection cancel];
    [_connection release];
    _connection = nil;
    [self release];
}

- (void)dealloc
{
    [_received release];
    [_error release];
    [_body release];
    [_headers release];
    [super dealloc];
}

- (void)start:(NSURLRequest *)request
{
    _received = [[NSMutableData alloc] init];
    _connection = [[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:NO];
    if (!_connection) {
        [self finish:@"Could not create HTTP connection"];
        return;
    }
    [_connection scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    _deadline = [[NSTimer timerWithTimeInterval:15 target:self selector:@selector(timeout:)
                                      userInfo:nil repeats:NO] retain];
    [[NSRunLoop mainRunLoop] addTimer:_deadline forMode:NSRunLoopCommonModes];
    [_connection start];
}

- (void)timeout:(NSTimer *)timer
{
    [self finish:@"HTTP request timed out"];
}

- (void)cancel
{
    if (!self.ready) [self finish:@"HTTP request cancelled"];
}

- (void)recordResponse:(NSHTTPURLResponse *)response
{
    _status = response.statusCode;
    NSDictionary *fields = response.allHeaderFields;
    NSArray *keys = [[fields allKeys] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
    NSMutableArray *ordered = [NSMutableArray arrayWithObjects:@"",
                               [NSHTTPURLResponse localizedStringForStatusCode:_status], nil];
    for (NSString *key in keys) {
        if ([ordered count] >= 2 + 2 * 128) break;
        NSString *value = [[fields objectForKey:key] description];
        if ([value length] <= 8192) {
            [ordered addObject:key];
            [ordered addObject:value];
        }
    }
    [_headers release];
    _headers = [ordered copy];
}

- (NSURLRequest *)connection:(NSURLConnection *)connection willSendRequest:(NSURLRequest *)request
           redirectResponse:(NSURLResponse *)redirectResponse
{
    if (self.ready) return nil;
    if (!redirectResponse) return request;
    if ([redirectResponse isKindOfClass:[NSHTTPURLResponse class]]) {
        [self recordResponse:(NSHTTPURLResponse *)redirectResponse];
        [self finish:nil];
    } else {
        [self finish:@"Invalid HTTP redirect"];
    }
    return nil;
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response
{
    if (self.ready) return;
    if (![response isKindOfClass:[NSHTTPURLResponse class]]) {
        [self finish:@"Invalid HTTP response"];
        return;
    }
    [self recordResponse:(NSHTTPURLResponse *)response];
    if (response.expectedContentLength > (long long)ResponseLimit) [self finish:@"HTTP response too large"];
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data
{
    if (self.ready) return;
    if ([data length] > ResponseLimit - [_received length]) {
        [self finish:@"HTTP response too large"];
    } else {
        [_received appendData:data];
    }
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection
{
    [self finish:_status ? nil : @"Missing HTTP response"];
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error
{
    [self finish:[error localizedDescription]];
}

- (NSCachedURLResponse *)connection:(NSURLConnection *)connection
                 willCacheResponse:(NSCachedURLResponse *)cachedResponse
{
    return nil;
}
@end

// The VM thread alone owns this table. CFNetwork owns the in-flight requests on the main thread.
static NSMutableDictionary *requests;
static int nextRequest;

static NSString *FromJava(Object *string)
{
    if (!string) return nil;
    Object *value = GET_REF(string, vm.f_String_value);
    int offset = GET_INT(string, vm.f_String_offset), count = GET_INT(string, vm.f_String_count);
    if (!value || count < 0 || offset < 0 || offset > ARRAY_LEN(value) - count) return nil;
    return [[[NSString alloc] initWithCharacters:ARRAY_DATA(value, jchar) + offset length:(NSUInteger)count] autorelease];
}

static Object *ToJava(Thread *thread, NSString *string)
{
    return string ? str_new_utf8(thread, [string UTF8String]) : NULL;
}

static NSURL *HTTPURL(NSString *string)
{
    NSURL *url = [string length] <= 8192 ? [NSURL URLWithString:string] : nil;
    NSString *scheme = [[url scheme] lowercaseString];
    if ((![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) ||
        ![[url host] length] || [url user] || [url password]) return nil;
    return url;
}

static EMHTTPRequest *Request(int identifier)
{
    return [requests objectForKey:[NSNumber numberWithInt:identifier]];
}

static int URLPart(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        NSURL *url = HTTPURL(FromJava(args[0].ref));
        NSString *part = nil;
        switch (args[1].i) {
            case 0: part = [[url scheme] lowercaseString]; break;
            case 1: part = [url host]; break;
            case 2: part = [url path]; break;
            case 3: part = [url fragment]; break;
            case 4: part = [url query]; break;
            case 5: part = [[url port] stringValue]; break;
        }
        ret->ref = ToJava(t, part);
    }
    return NATIVE_OK;
}

static int Begin(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        NSURL *url = HTTPURL(FromJava(args[0].ref));
        NSString *method = FromJava(args[1].ref);
        Object *headers = args[2].ref;
        Object *body = args[3].ref;
        if (!url || !headers || ARRAY_LEN(headers) > 128 || ARRAY_LEN(headers) % 2 ||
            (body && (unsigned)ARRAY_LEN(body) > RequestLimit) || [requests count] >= 8 ||
            (![method isEqualToString:@"GET"] && ![method isEqualToString:@"HEAD"] &&
             ![method isEqualToString:@"POST"])) return NATIVE_OK;

        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
        request.HTTPMethod = method;
        request.HTTPShouldHandleCookies = NO;
        for (int i = 0; i < ARRAY_LEN(headers); i += 2) {
            NSString *key = FromJava(ARRAY_DATA(headers, Object *)[i]);
            NSString *value = FromJava(ARRAY_DATA(headers, Object *)[i + 1]);
            if (![key length] || !value) return NATIVE_OK;
            [request setValue:value forHTTPHeaderField:key];
        }
        if (body) request.HTTPBody = [NSData dataWithBytes:ARRAY_DATA(body, uint8_t)
                                                    length:(NSUInteger)ARRAY_LEN(body)];

        EMHTTPRequest *transfer = [[EMHTTPRequest alloc] init];
        int identifier = ++nextRequest;
        [requests setObject:transfer forKey:[NSNumber numberWithInt:identifier]];
        dispatch_async(dispatch_get_main_queue(), ^{ [transfer start:request]; });
        [transfer release];
        ret->i = identifier;
    }
    return NATIVE_OK;
}

static int Ready(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        EMHTTPRequest *request = Request(args[0].i);
        ret->i = !request || request.ready;
    }
    return NATIVE_OK;
}

static int Status(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        EMHTTPRequest *request = Request(args[0].i);
        ret->i = request.ready ? (jint)request.status : 0;
    }
    return NATIVE_OK;
}

static int FieldCount(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        EMHTTPRequest *request = Request(args[0].i);
        ret->i = request.ready ? (jint)([request.headers count] / 2) : 0;
    }
    return NATIVE_OK;
}

static int HeaderField(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        EMHTTPRequest *request = Request(args[0].i);
        NSArray *headers = request.ready ? request.headers : nil;
        unsigned index = (unsigned)args[1].i;
        if (index < [headers count] / 2) {
            ret->ref = ToJava(t, [headers objectAtIndex:2 * index + (args[2].i ? 0 : 1)]);
        }
    }
    return NATIVE_OK;
}

static int Body(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        EMHTTPRequest *request = Request(args[0].i);
        NSData *bytes = request.ready ? request.body : nil;
        if (bytes) {
            Array *data = vm_new_prim_array(t, 'B', (jint)[bytes length]);
            if (data) {
                memcpy(ARRAY_DATA(data, uint8_t), [bytes bytes], [bytes length]);
                ret->ref = (Object *)data;
            }
        }
    }
    return NATIVE_OK;
}

static int Error(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        EMHTTPRequest *request = Request(args[0].i);
        ret->ref = ToJava(t, !request ? @"HTTP connection closed" : (request.ready ? request.error : nil));
    }
    return NATIVE_OK;
}

static int Cancel(Thread *t, Slot *args, Slot *ret)
{
    @autoreleasepool {
        NSNumber *key = [NSNumber numberWithInt:args[0].i];
        EMHTTPRequest *request = [[requests objectForKey:key] retain];
        [requests removeObjectForKey:key];
        if (request && !request.ready) dispatch_async(dispatch_get_main_queue(), ^{ [request cancel]; });
        [request release];
    }
    return NATIVE_OK;
}

static int Date(Thread *t, Slot *args, Slot *ret)
{
    jlong value = slot_get_long(args + 1);
    @autoreleasepool {
        NSString *input = FromJava(args[0].ref);
        if (!input) {
            slot_set_long(ret, value);
            return NATIVE_OK;
        }
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        NSLocale *locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.locale = locale;
        [locale release];
        formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        NSArray *formats = [NSArray arrayWithObjects:@"EEE, dd MMM yyyy HH:mm:ss zzz",
                           @"EEEE, dd-MMM-yy HH:mm:ss zzz", @"EEE MMM d HH:mm:ss yyyy", nil];
        for (NSString *format in formats) {
            formatter.dateFormat = format;
            NSDate *date = [formatter dateFromString:input];
            if (date) {
                value = (jlong)([date timeIntervalSince1970] * 1000);
                break;
            }
        }
        [formatter release];
    }
    slot_set_long(ret, value);
    return NATIVE_OK;
}

static const NativeEntry httpNatives[] = {
    {"nanojava/HttpTransport", "urlPart", NULL, URLPart},
    {"nanojava/HttpTransport", "begin", NULL, Begin},
    {"nanojava/HttpTransport", "ready", NULL, Ready},
    {"nanojava/HttpTransport", "status", NULL, Status},
    {"nanojava/HttpTransport", "field", NULL, HeaderField},
    {"nanojava/HttpTransport", "fieldCount", NULL, FieldCount},
    {"nanojava/HttpTransport", "body", NULL, Body},
    {"nanojava/HttpTransport", "error", NULL, Error},
    {"nanojava/HttpTransport", "cancel", NULL, Cancel},
    {"nanojava/HttpTransport", "date", NULL, Date},
    {NULL, NULL, NULL, NULL}
};

void EMRegisterHTTP(void)
{
    requests = [[NSMutableDictionary alloc] init];
    nextRequest = 0;
    native_register(httpNatives);
}

void EMShutdownHTTP(void)
{
    NSArray *pending = [requests allValues];
    [requests release];
    requests = nil;
    if ([pending count]) dispatch_async(dispatch_get_main_queue(), ^{
        for (EMHTTPRequest *request in pending) [request cancel];
    });
}
