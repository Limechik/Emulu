#import "EMGameController.h"
#import "EMJournalController.h"
#import "EMLibrary.h"
#import "EMLocalization.h"
#import "EMRuntime.h"
#import <QuartzCore/QuartzCore.h>

static CGRect Frame(EMRect rect)
{
    return CGRectMake(rect.x, rect.y, rect.width, rect.height);
}

@interface EMPhoneScreen : UIView
@property(nonatomic, retain) EMRuntime *runtime;
@property(nonatomic) CGSize logicalSize;
- (void)releasePointer;
@end

@implementation EMPhoneScreen {
    UITouch *_pointer;
    CGPoint _point;
}

- (CGPoint)pixels:(UITouch *)touch
{
    CGPoint p = [touch locationInView:self];
    CGFloat width = CGRectGetWidth(self.bounds), height = CGRectGetHeight(self.bounds);
    if (width <= 0 || height <= 0) return CGPointZero;
    p.x = MIN(MAX(0, p.x * self.logicalSize.width / width), self.logicalSize.width - 1);
    p.y = MIN(MAX(0, p.y * self.logicalSize.height / height), self.logicalSize.height - 1);
    return p;
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event
{
    if (_pointer) return;
    _pointer = [[touches anyObject] retain];
    _point = [self pixels:_pointer];
    [self.runtime sendEvent:(NjEvent){EV_POINTER_DOWN, (int)_point.x, (int)_point.y}];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event
{
    UITouch *pointer = _pointer;
    if (!pointer || ![touches containsObject:pointer]) return;
    _point = [self pixels:pointer];
    [self.runtime sendEvent:(NjEvent){EV_POINTER_DRAG, (int)_point.x, (int)_point.y}];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
    UITouch *pointer = _pointer;
    if (!pointer || ![touches containsObject:pointer]) return;
    _point = [self pixels:pointer];
    [self releasePointer];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event
{
    [self touchesEnded:touches withEvent:event];
}

- (void)releasePointer
{
    if (!_pointer) return;
    [_pointer release];
    _pointer = nil;
    [self.runtime sendEvent:(NjEvent){EV_POINTER_UP, (int)_point.x, (int)_point.y}];
}

- (void)dealloc
{
    [_pointer release];
    [_runtime release];
    [super dealloc];
}
@end

@interface EMGameController ()
- (void)layoutGameInBounds:(CGRect)bounds;
@end

@interface EMGameView : UIView
@property(nonatomic, assign) EMGameController *controller;
@end

@implementation EMGameView
- (void)layoutSubviews
{
    [super layoutSubviews];
    [_controller layoutGameInBounds:self.bounds];
}
@end

@implementation EMGameController {
    EMRuntime *_runtime;
    CGSize _size;
    EMControlLayout _controls;
    EMGameView *_gameView;
    EMPhoneScreen *_screen;
    UIView *_keypad;
    NSArray *_buttons;
    NSArray *_labels;
    NSMutableSet *_heldKeys;
    UILabel *_pauseLabel;
    CADisplayLink *_displayLink;
    NSUInteger _generation;
    BOOL _started;
    BOOL _inactive;
    BOOL _paused;
    BOOL _leaving;
}

- (id)initWithSuite:(EMSuite *)suite midlet:(EMMIDlet *)midlet size:(CGSize)size
          controls:(EMControlLayout)controls
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        self.title = midlet.name;
        _size = size;
        _controls = controls;
        _runtime = [[EMRuntime alloc] initWithArchive:suite.path className:midlet.className name:midlet.name
            jad:suite.jad storage:suite.storagePath logs:suite.logDirectory size:size];
        _heldKeys = [[NSMutableSet alloc] init];
        NSNotificationCenter *events = [NSNotificationCenter defaultCenter];
        [events addObserver:self selector:@selector(willBecomeInactive:) name:UIApplicationWillResignActiveNotification object:nil];
        [events addObserver:self selector:@selector(didBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_displayLink invalidate];
    [_displayLink release];
    [self discardGameView];
    [_heldKeys release];
    [_runtime release];
    [super dealloc];
}

- (void)discardGameView
{
    _gameView.controller = nil;
    [_gameView release];
    _gameView = nil;
    [_screen release];
    _screen = nil;
    [_keypad release];
    _keypad = nil;
    [_pauseLabel release];
    _pauseLabel = nil;
    [_buttons release];
    _buttons = nil;
    [_labels release];
    _labels = nil;
    _generation = 0;
}

- (void)viewDidUnload
{
    [self releaseInput];
    [self discardGameView];
    [super viewDidUnload];
}

- (UIButton *)buttonWithTitle:(NSString *)title code:(NSInteger)code
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.tag = code;
    static UIImage *normal, *pressed, *confirm;
    if (!normal) {
        normal = [EMSolidImage(EMSurfaceColor(EMThemeKey)) retain];
        pressed = [EMSolidImage(EMSurfaceColor(EMThemeSelected)) retain];
        confirm = [EMSolidImage(EMSurfaceColor(EMThemeAccent)) retain];
    }
    [button setBackgroundImage:code == -5 ? confirm : normal forState:UIControlStateNormal];
    [button setBackgroundImage:pressed forState:UIControlStateHighlighted];
    button.layer.cornerRadius = 5;
    button.layer.masksToBounds = YES;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad ? 23 : 17];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumFontSize = 9;
    button.contentEdgeInsets = UIEdgeInsetsMake(2, 4, 2, 4);
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:EMPrimaryText() forState:UIControlStateNormal];
    [button setTitleColor:EMAccentText() forState:UIControlStateHighlighted];
    [button addTarget:self action:@selector(keyDown:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [button addTarget:self action:@selector(keyUp:) forControlEvents:UIControlEventTouchUpInside |
       UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    return button;
}

- (void)loadView
{
    _gameView = [[EMGameView alloc] initWithFrame:[[UIScreen mainScreen] applicationFrame]];
    _gameView.backgroundColor = EMSurfaceColor(EMThemeBackdrop);
    _gameView.multipleTouchEnabled = YES;

    _screen = [[EMPhoneScreen alloc] initWithFrame:CGRectZero];
    _screen.runtime = _runtime;
    _screen.logicalSize = _size;
    _screen.backgroundColor = [UIColor blackColor];
    _screen.layer.magnificationFilter = kCAFilterNearest;
    _screen.layer.minificationFilter = kCAFilterNearest;
    _screen.userInteractionEnabled = !_paused && !_inactive;
    [_gameView addSubview:_screen];

    _pauseLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _pauseLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _pauseLabel.backgroundColor = [EMSurfaceColor(EMThemeBackdrop) colorWithAlphaComponent:0.87f];
    _pauseLabel.text = EMLocalized(@"game.pause");
    _pauseLabel.font = [UIFont boldSystemFontOfSize:18];
    _pauseLabel.textAlignment = UITextAlignmentCenter;
    _pauseLabel.textColor = EMPrimaryText();
    _pauseLabel.hidden = !_paused;
    [_screen addSubview:_pauseLabel];

    _keypad = [[UIView alloc] initWithFrame:CGRectZero];
    _keypad.multipleTouchEnabled = YES;
    [_gameView insertSubview:_keypad belowSubview:_screen];

    NSArray *titles = [NSArray arrayWithObjects:@"—", @"—", @"↑", @"←", @"OK", @"→", @"↓",
                       @"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9", @"*", @"0", @"#", nil];
    const NSInteger codes[] = {-6, -7, -1, -3, -5, -4, -2, '1', '2', '3', '4', '5', '6',
                               '7', '8', '9', '*', '0', '#'};
    NSMutableArray *keys = [NSMutableArray arrayWithCapacity:[titles count]];
    for (NSUInteger i = 0; i < [titles count]; i++) {
        UIButton *key = [self buttonWithTitle:[titles objectAtIndex:i] code:codes[i]];
        [_keypad addSubview:key];
        [keys addObject:key];
    }
    _buttons = [keys copy];
    UIBarButtonItem *pause = [[UIBarButtonItem alloc] initWithTitle:_paused ? EMLocalized(@"game.resume") : EMLocalized(@"game.pause")
        style:UIBarButtonItemStylePlain target:self action:@selector(togglePause)];
    self.navigationItem.rightBarButtonItem = pause;
    [pause release];

    _gameView.controller = self;
    self.view = _gameView;
    [_gameView setNeedsLayout];
}

- (void)layoutGameInBounds:(CGRect)bounds
{
    BOOL tablet = UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad;
    EMGameLayout layout = EMLayoutGame(bounds.size.width, bounds.size.height,
                                       _size.width, _size.height, tablet, _controls);
    _keypad.frame = bounds;
    _screen.frame = Frame(layout.screen);
    _pauseLabel.frame = _screen.bounds;
    for (NSUInteger i = 0; i < EMGameKeyCount; i++) {
        UIButton *key = [_buttons objectAtIndex:i];
        key.frame = Frame(layout.keys[i]);
        key.hidden = CGRectIsEmpty(key.frame);
    }
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    if (_started) return;
    _started = YES;
    _displayLink = [[CADisplayLink displayLinkWithTarget:self selector:@selector(displayFrame:)] retain];
    _displayLink.frameInterval = 2;
    _displayLink.paused = _paused || _inactive;
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [_runtime startWithCompletion:^(NSString *error, EMRunLogEntry *entry) {
        [self didFinish:error log:entry];
    }];
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    if (![self.navigationController.viewControllers containsObject:self]) [self leave];
}

- (void)leave
{
    if (_leaving) return;
    _leaving = YES;
    [self releaseInput];
    [_displayLink invalidate];
    [_displayLink release];
    _displayLink = nil;
    [_runtime stop];
}

- (void)didFinish:(NSString *)error log:(EMRunLogEntry *)entry
{
    if (_leaving) return;
    [self leave];
    UINavigationController *nav = self.navigationController;
    if ([nav topViewController] != self) return;
    if ([error length]) {
        NSMutableArray *stack = [nav.viewControllers mutableCopy];
        [stack removeLastObject];
        [stack addObject:EMLogDetails(entry, error)];
        [nav setViewControllers:stack animated:YES];
        [stack release];
    } else {
        [nav popViewControllerAnimated:YES];
    }
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation
{
    return UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad ||
           orientation != UIInterfaceOrientationPortraitUpsideDown;
}

- (void)displayFrame:(CADisplayLink *)link
{
    if (!_screen) return;
    @autoreleasepool {
        CGImageRef image = [_runtime copyFrameAfter:&_generation];
        if (image) {
            _screen.layer.contents = (id)image;
            CGImageRelease(image);
        }
        NSArray *labels = [_runtime softLabels];
        if (labels != _labels) {
            [_labels release];
            _labels = [labels retain];
            for (NSUInteger i = 0; i < 2; i++) {
                NSString *label = [labels objectAtIndex:i];
                UIButton *key = [_buttons objectAtIndex:i];
                [key setTitle:[label length] ? label : @"—" forState:UIControlStateNormal];
                key.accessibilityLabel = [label length] ? label : (i == 0 ? EMLocalized(@"game.left_soft_key") : EMLocalized(@"game.right_soft_key"));
            }
        }
    }
}

- (void)keyDown:(UIButton *)key
{
    NSNumber *code = [NSNumber numberWithInteger:key.tag];
    if (_paused || _inactive || _leaving || [_heldKeys containsObject:code]) return;
    [_heldKeys addObject:code];
    [_runtime sendEvent:(NjEvent){EV_KEY_DOWN, (int)key.tag, 0}];
}

- (void)keyUp:(UIButton *)key
{
    NSNumber *code = [NSNumber numberWithInteger:key.tag];
    if (![_heldKeys containsObject:code]) return;
    [_heldKeys removeObject:code];
    [_runtime sendEvent:(NjEvent){EV_KEY_UP, (int)key.tag, 0}];
}

- (void)releaseInput
{
    for (NSNumber *code in _heldKeys) {
        [_runtime sendEvent:(NjEvent){EV_KEY_UP, [code intValue], 0}];
    }
    [_heldKeys removeAllObjects];
    [_screen releasePointer];
}

- (void)applyPause
{
    BOOL suspended = _paused || _inactive;
    if (suspended) [self releaseInput];
    [_runtime setSuspended:suspended];
    _pauseLabel.hidden = !_paused;
    _screen.userInteractionEnabled = !suspended;
    _displayLink.paused = suspended;
}

- (void)togglePause
{
    _paused = !_paused;
    self.navigationItem.rightBarButtonItem.title = _paused ? EMLocalized(@"game.resume") : EMLocalized(@"game.pause");
    [self applyPause];
}

- (void)willBecomeInactive:(NSNotification *)note
{
    _inactive = YES;
    [self applyPause];
}

- (void)didBecomeActive:(NSNotification *)note
{
    _inactive = NO;
    [self applyPause];
}
@end
