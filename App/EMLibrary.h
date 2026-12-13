#import <Foundation/Foundation.h>

@interface EMMIDlet : NSObject
@property(nonatomic, readonly) NSString *name;
@property(nonatomic, readonly) NSString *className;
@end

@interface EMSuite : NSObject
@property(nonatomic, readonly) NSString *path;
@property(nonatomic, readonly) NSString *title;
@property(nonatomic, readonly) NSString *subtitle;
@property(nonatomic, readonly) NSString *problem;
@property(nonatomic, readonly) NSArray *midlets;
@property(nonatomic, readonly) NSData *jad;
@property(nonatomic, readonly) NSString *storagePath;
@property(nonatomic, readonly) NSString *logDirectory;
@property(nonatomic, readonly) NSString *settingsKey;
@property(nonatomic, readonly) NSString *controlSettingsKey;
@end

@interface EMLibrary : NSObject
@property(nonatomic, readonly) NSString *gameDirectory;
- (NSArray *)suites;
- (EMSuite *)demoSuite;
- (BOOL)importURL:(NSURL *)url error:(NSError **)error;
@end
