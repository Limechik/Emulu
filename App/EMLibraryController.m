#import "EMLibraryController.h"
#import "EMCustomResolutionController.h"
#import "EMFallingCharactersView.h"
#import "EMGameController.h"
#import "EMJournalController.h"
#import "EMLibrary.h"
#import "EMLocalization.h"
#import "EMRunLog.h"

static const CGSize Resolutions[] = {{128, 160}, {176, 208}, {240, 320}, {320, 240}, {352, 416}, {480, 800}};
enum { DefaultResolution = 2, ResolutionCount = sizeof Resolutions / sizeof Resolutions[0] };
enum { PreferenceRowHeight = 44, EmptyMessageHeight = 72 };
static NSString *const BoykisserPreference = @"Emulu.Boykisser";

static NSString *ResolutionName(CGSize size)
{
    return [NSString stringWithFormat:@"%d × %d", (int)size.width, (int)size.height];
}

static CGSize SavedResolution(id saved)
{
    if ([saved isKindOfClass:[NSNumber class]]) {
        NSUInteger index = [saved unsignedIntegerValue];
        if (index < ResolutionCount) return Resolutions[index];
    } else if ([saved isKindOfClass:[NSDictionary class]]) {
        NSNumber *width = [saved objectForKey:@"width"];
        NSNumber *height = [saved objectForKey:@"height"];
        if ([width isKindOfClass:[NSNumber class]] && [height isKindOfClass:[NSNumber class]]) {
            CGSize size = CGSizeMake([width doubleValue], [height doubleValue]);
            if (EMResolutionIsSupported(size)) return size;
        }
    }
    return Resolutions[DefaultResolution];
}

static NSString *ControlName(EMControlLayout layout)
{
    switch (layout) {
        case EMControlsNumbers: return EMLocalized(@"controls.numbers");
        case EMControlsDPad: return EMLocalized(@"controls.dpad");
        default: return EMLocalized(@"controls.both");
    }
}

static EMRowCell *Cell(UITableView *table, NSString *identifier)
{
    EMRowCell *cell = (EMRowCell *)[table dequeueReusableCellWithIdentifier:identifier];
    return cell ?: [[[EMRowCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier] autorelease];
}

@interface EMChoicesController : EMThemedTableController
- (id)initWithTitle:(NSString *)title items:(NSArray *)items selected:(NSUInteger)selected
             choose:(BOOL (^)(NSUInteger index))choose;
@end

@implementation EMChoicesController {
    NSArray *_items;
    NSUInteger _selected;
    BOOL (^_choose)(NSUInteger);
}

- (id)initWithTitle:(NSString *)title items:(NSArray *)items selected:(NSUInteger)selected
             choose:(BOOL (^)(NSUInteger index))choose
{
    self = [super init];
    if (self) {
        self.title = title;
        _items = [items copy];
        _selected = selected;
        _choose = [choose copy];
    }
    return self;
}

- (void)dealloc
{
    [_items release];
    [_choose release];
    [super dealloc];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section
{
    return [_items count];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index
{
    EMRowCell *cell = Cell(table, @"Choice");
    BOOL selected = (NSUInteger)index.row == _selected;
    [cell setTitle:[_items objectAtIndex:index.row] detail:nil
         indicator:selected ? EMRowCheckmark : EMRowNoIndicator];
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index
{
    [table deselectRowAtIndexPath:index animated:YES];
    if (_choose((NSUInteger)index.row)) [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface EMSuiteController : EMThemedTableController
- (id)initWithSuite:(EMSuite *)suite;
@end

@implementation EMSuiteController {
    EMSuite *_suite;
    CGSize _resolution;
    EMControlLayout _controls;
    EMRunLogEntry *_lastRun;
}

- (id)initWithSuite:(EMSuite *)suite
{
    self = [super init];
    if (self) {
        _suite = [suite retain];
        self.title = suite.title;
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        _resolution = SavedResolution([defaults objectForKey:suite.settingsKey]);
        NSInteger savedControls = [defaults integerForKey:suite.controlSettingsKey];
        _controls = savedControls >= 0 && savedControls < EMControlLayoutCount ? (EMControlLayout)savedControls : EMControlsBoth;
    }
    return self;
}

- (void)dealloc
{
    [_suite release];
    [_lastRun release];
    [super dealloc];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    NSArray *runs = [EMRunLogEntry entriesInDirectory:_suite.logDirectory];
    [_lastRun release];
    _lastRun = [runs count] ? [[runs objectAtIndex:0] retain] : nil;
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table
{
    return 3;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section
{
    if (section == 0) return [_suite.midlets count];
    return section == 1 ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section
{
    if (section == 0 && [_suite.midlets count] > 1) return EMLocalized(@"library.apps_in_jar");
    return section == 1 ? EMLocalized(@"suite.settings") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index
{
    EMRowCell *cell = Cell(table, @"SuiteRow");
    if (index.section == 0) {
        EMMIDlet *midlet = [_suite.midlets objectAtIndex:index.row];
        [cell setTitle:[_suite.midlets count] == 1 ? EMLocalized(@"suite.launch") : midlet.name
                detail:nil indicator:EMRowChevron];
        cell.textLabel.textColor = EMAccentText();
    } else {
        cell.textLabel.textColor = EMPrimaryText();
        if (index.section == 2) {
            NSString *detail = _lastRun ? [NSString stringWithFormat:EMLocalized(@"suite.last_run"), _lastRun.statusTitle] : nil;
            [cell setTitle:EMLocalized(@"logs.title") detail:detail indicator:EMRowChevron];
            if (_lastRun && (_lastRun.status == EMRunFailed || _lastRun.status == EMRunInterrupted)) {
                cell.detailTextLabel.textColor = EMErrorText();
            }
        } else if (index.row == 0) {
            [cell setTitle:EMLocalized(@"suite.resolution") detail:ResolutionName(_resolution) indicator:EMRowChevron];
        } else {
            [cell setTitle:EMLocalized(@"suite.controls") detail:ControlName(_controls) indicator:EMRowChevron];
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index
{
    [table deselectRowAtIndexPath:index animated:YES];
    if (index.section == 0) {
        EMMIDlet *midlet = [_suite.midlets objectAtIndex:index.row];
        EMGameController *game = [[EMGameController alloc] initWithSuite:_suite midlet:midlet
                                                                size:_resolution controls:_controls];
        [self.navigationController pushViewController:game animated:YES];
        [game release];
    } else if (index.section == 2) {
        EMJournalController *journal = [[EMJournalController alloc] initWithDirectory:_suite.logDirectory];
        [self.navigationController pushViewController:journal animated:YES];
        [journal release];
    } else if (index.row == 0) {
        [self showResolutionChoices];
    } else {
        [self showControlChoices];
    }
}

- (void)showResolutionChoices
{
    NSMutableArray *names = [NSMutableArray arrayWithCapacity:ResolutionCount + 1];
    NSUInteger selected = ResolutionCount;
    for (NSUInteger i = 0; i < ResolutionCount; i++) {
        [names addObject:ResolutionName(Resolutions[i])];
        if (CGSizeEqualToSize(_resolution, Resolutions[i])) selected = i;
    }
    [names addObject:EMLocalized(@"resolution.custom_option")];
    EMChoicesController *choices = [[EMChoicesController alloc] initWithTitle:EMLocalized(@"suite.resolution")
        items:names selected:selected choose:^BOOL(NSUInteger choice) {
            if (choice == ResolutionCount) {
                [self showCustomResolution];
                return NO;
            }
            [self saveResolution:Resolutions[choice]];
            return YES;
        }];
    [self.navigationController pushViewController:choices animated:YES];
    [choices release];
}

- (void)showCustomResolution
{
    EMCustomResolutionController *editor = [[EMCustomResolutionController alloc] initWithSize:_resolution
        save:^(CGSize size) {
            [self saveResolution:size];
            [self.navigationController popToViewController:self animated:YES];
        }];
    [self.navigationController pushViewController:editor animated:YES];
    [editor release];
}

- (void)saveResolution:(CGSize)size
{
    _resolution = size;
    NSDictionary *dimensions = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInteger:(NSInteger)size.width], @"width",
        [NSNumber numberWithInteger:(NSInteger)size.height], @"height", nil];
    [[NSUserDefaults standardUserDefaults] setObject:dimensions forKey:_suite.settingsKey];
}

- (void)showControlChoices
{
    NSMutableArray *names = [NSMutableArray arrayWithCapacity:EMControlLayoutCount];
    for (NSUInteger i = 0; i < EMControlLayoutCount; i++) [names addObject:ControlName((EMControlLayout)i)];
    EMChoicesController *choices = [[EMChoicesController alloc] initWithTitle:EMLocalized(@"suite.controls")
        items:names selected:_controls choose:^BOOL(NSUInteger choice) {
            self->_controls = (EMControlLayout)choice;
            [[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)choice forKey:self->_suite.controlSettingsKey];
            return YES;
        }];
    [self.navigationController pushViewController:choices animated:YES];
    [choices release];
}
@end

@implementation EMLibraryController {
    EMLibrary *_library;
    NSArray *_suites;
    EMSuite *_demo;
    UIView *_preferencesHeader;
    UILabel *_emptyMessage;
    EMFallingCharactersView *_fallingView;
    BOOL _libraryVisible;
}

- (id)init
{
    self = [super init];
    if (self) {
        self.title = @"Emulu";
        _library = [[EMLibrary alloc] init];
        _demo = [[_library demoSuite] retain];
        NSNotificationCenter *events = [NSNotificationCenter defaultCenter];
        [events addObserver:self selector:@selector(appDidBecomeActive:)
                       name:UIApplicationDidBecomeActiveNotification object:nil];
        [events addObserver:self selector:@selector(appWillResignActive:)
                       name:UIApplicationWillResignActiveNotification object:nil];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopFallingCharacters];
    [_library release];
    [_suites release];
    [_demo release];
    [_emptyMessage release];
    [_preferencesHeader release];
    [super dealloc];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    UIBarButtonItem *import = [[UIBarButtonItem alloc] initWithTitle:EMLocalized(@"library.import")
                        style:UIBarButtonItemStylePlain target:self action:@selector(showImport)];
    self.navigationItem.leftBarButtonItem = import;
    [import release];
    self.navigationItem.rightBarButtonItem = EMRefreshButton(self, @selector(reloadLibrary));

    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    _preferencesHeader = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 2 * PreferenceRowHeight)];
    _preferencesHeader.backgroundColor = EMSurfaceColor(EMThemePanel);
    _preferencesHeader.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    BOOL boykisser = [[NSUserDefaults standardUserDefaults] boolForKey:BoykisserPreference];
    [self addPreference:@"Boykisser" enabled:boykisser row:0 action:@selector(boykisserChanged:)];
    [self addPreference:@"English" enabled:EMUsesEnglish() row:1 action:@selector(languageChanged:)];

    CGRect messageFrame = CGRectMake(0, 2 * PreferenceRowHeight, width, EmptyMessageHeight);
    _emptyMessage = [[UILabel alloc] initWithFrame:CGRectInset(messageFrame, 25, 10)];
    _emptyMessage.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _emptyMessage.backgroundColor = [UIColor clearColor];
    _emptyMessage.textColor = EMSecondaryText();
    _emptyMessage.font = [UIFont systemFontOfSize:15];
    _emptyMessage.textAlignment = UITextAlignmentCenter;
    _emptyMessage.numberOfLines = 0;
    [_preferencesHeader addSubview:_emptyMessage];
    [self updateLocalizedText];
    [self updateLibraryHeader];
}

- (void)addPreference:(NSString *)title enabled:(BOOL)enabled row:(NSUInteger)row action:(SEL)action
{
    CGFloat width = CGRectGetWidth(_preferencesHeader.bounds);
    CGFloat y = row * PreferenceRowHeight;
    UISwitch *toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
    [toggle sizeToFit];
    CGRect switchFrame = toggle.frame;
    switchFrame.origin.x = width - CGRectGetWidth(switchFrame) - 18;
    switchFrame.origin.y = y + floor((PreferenceRowHeight - CGRectGetHeight(switchFrame)) / 2);
    toggle.frame = switchFrame;
    toggle.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    toggle.on = enabled;
    toggle.accessibilityLabel = title;
    [toggle addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [_preferencesHeader addSubview:toggle];
    [toggle release];

    CGFloat labelWidth = MAX(0, CGRectGetMinX(switchFrame) - 30);
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(18, y, labelWidth, PreferenceRowHeight)];
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    label.backgroundColor = [UIColor clearColor];
    label.textColor = EMPrimaryText();
    label.font = [UIFont boldSystemFontOfSize:16];
    label.text = title;
    label.isAccessibilityElement = NO;
    [_preferencesHeader addSubview:label];
    [label release];
}

- (void)updateLocalizedText
{
    self.navigationItem.leftBarButtonItem.title = EMLocalized(@"library.import");
    self.navigationItem.rightBarButtonItem.accessibilityLabel = EMLocalized(@"library.refresh");
    _emptyMessage.text = EMLocalized(@"library.empty");
}

- (void)updateLibraryHeader
{
    UITableView *table = self.tableView;
    BOOL empty = ![_suites count];
    _emptyMessage.hidden = !empty;
    CGRect frame = _preferencesHeader.frame;
    frame.size.width = CGRectGetWidth(table.bounds);
    frame.size.height = 2 * PreferenceRowHeight + (empty ? EmptyMessageHeight : 0);
    if (table.tableHeaderView != _preferencesHeader || !CGRectEqualToRect(frame, _preferencesHeader.frame)) {
        _preferencesHeader.frame = frame;
        table.tableHeaderView = _preferencesHeader;
    }
}

- (void)viewDidUnload
{
    [self stopFallingCharacters];
    [_emptyMessage release];
    _emptyMessage = nil;
    [_preferencesHeader release];
    _preferencesHeader = nil;
    [super viewDidUnload];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self reloadLibrary];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    _libraryVisible = YES;
    [self updateFallingCharacters];
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    _libraryVisible = NO;
    [self stopFallingCharacters];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
    _fallingView.frame = scrollView.bounds;
}

- (void)boykisserChanged:(UISwitch *)toggle
{
    [[NSUserDefaults standardUserDefaults] setBool:toggle.on forKey:BoykisserPreference];
    [self updateFallingCharacters];
}

- (void)languageChanged:(UISwitch *)toggle
{
    EMSetUsesEnglish(toggle.on);
    [self updateLocalizedText];
    [self.tableView reloadData];
}

- (void)appDidBecomeActive:(NSNotification *)notification
{
    [self updateFallingCharacters];
}

- (void)appWillResignActive:(NSNotification *)notification
{
    [self stopFallingCharacters];
}

- (void)updateFallingCharacters
{
    BOOL enabled = [[NSUserDefaults standardUserDefaults] boolForKey:BoykisserPreference];
    if (!enabled || !_libraryVisible || [UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        [self stopFallingCharacters];
        return;
    }
    if (!_fallingView) {
        _fallingView = [[EMFallingCharactersView alloc] initWithFrame:self.tableView.bounds];
        [self.tableView addSubview:_fallingView];
    }
}

- (void)stopFallingCharacters
{
    [_fallingView removeFromSuperview];
    [_fallingView release];
    _fallingView = nil;
}

- (void)reloadLibrary
{
    [_suites release];
    _suites = [[_library suites] retain];
    [self updateLibraryHeader];
    [self.tableView reloadData];
}

- (void)showMessage:(NSString *)message title:(NSString *)title
{
    EMTextController *details = [[EMTextController alloc] initWithTitle:title text:message monospaced:NO];
    [self.navigationController pushViewController:details animated:YES];
    [details release];
}

- (void)showImport
{
    NSString *message = [NSString stringWithFormat:EMLocalized(@"library.import_instructions"), _library.gameDirectory];
    [self showMessage:message title:EMLocalized(@"library.import")];
}

- (BOOL)importURL:(NSURL *)url
{
    NSError *error = nil;
    if (![_library importURL:url error:&error]) {
        [self showMessage:[error localizedDescription] title:EMLocalized(@"library.import_failed")];
        return NO;
    }
    [self reloadLibrary];
    return YES;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table
{
    return _demo ? ([_suites count] ? 2 : 1) : 1;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section
{
    if (_demo && (section == 1 || ![_suites count])) return 1;
    return [_suites count];
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section
{
    return section == 0 && [_suites count] ? EMLocalized(@"library.title") : nil;
}

- (EMSuite *)suiteAtIndex:(NSIndexPath *)index
{
    if (_demo && (index.section == 1 || ![_suites count])) return _demo;
    return [_suites objectAtIndex:index.row];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index
{
    EMRowCell *cell = Cell(table, @"LibraryRow");
    EMSuite *suite = [self suiteAtIndex:index];
    NSString *detail = suite.problem ?: (suite == _demo ? EMLocalized(@"library.demo_detail") : suite.subtitle);
    [cell setTitle:suite.title detail:detail indicator:EMRowChevron];
    if (suite.problem) cell.detailTextLabel.textColor = EMErrorText();
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index
{
    [table deselectRowAtIndexPath:index animated:YES];
    EMSuite *suite = [self suiteAtIndex:index];
    if (suite.problem) {
        [self showMessage:suite.problem title:suite.title];
        return;
    }
    EMSuiteController *details = [[EMSuiteController alloc] initWithSuite:suite];
    [self.navigationController pushViewController:details animated:YES];
    [details release];
}
@end
