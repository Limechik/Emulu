#import <UIKit/UIKit.h>
#import "EMLibraryController.h"

@interface EMAppDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, retain) UIWindow *window;
@end

@implementation EMAppDelegate {
    EMLibraryController *_libraryController;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options
{
    _libraryController = [[EMLibraryController alloc] init];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:_libraryController];
    EMStyleNavigation(navigation.navigationBar);
    _window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.rootViewController = navigation;
    [navigation release];
    [self.window makeKeyAndVisible];
    return YES;
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url
  sourceApplication:(NSString *)source annotation:(id)annotation
{
    return [_libraryController importURL:url];
}

- (void)dealloc
{
    [_window release];
    [_libraryController release];
    [super dealloc];
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([EMAppDelegate class]));
    }
}
