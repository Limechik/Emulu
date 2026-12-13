#import "EMTheme.h"
#import "EMLocalization.h"
#include <dlfcn.h>

// Keep the flat navigation artwork on iOS 5 and later when building with the 4.3 SDK.
#if __IPHONE_OS_VERSION_MAX_ALLOWED < 50000
typedef NSInteger UIBarMetrics;
enum { UIBarMetricsDefault, UIBarMetricsLandscapePhone };

@interface UIBarButtonItem (EMNavigationAppearance)
+ (id)appearanceWhenContainedIn:(Class)containerClass, ...;
- (void)setTitleTextAttributes:(NSDictionary *)attributes forState:(UIControlState)state;
- (void)setBackgroundImage:(UIImage *)image forState:(UIControlState)state barMetrics:(UIBarMetrics)metrics;
@end

@interface UINavigationBar (EMNavigationAppearance)
- (void)setTitleTextAttributes:(NSDictionary *)attributes;
- (void)setBackgroundImage:(UIImage *)image forBarMetrics:(UIBarMetrics)metrics;
@end
#endif

@interface UINavigationBar (EMOptionalShadow)
- (void)setShadowImage:(UIImage *)image;
@end

static UIColor *Color(unsigned hex)
{
    return [UIColor colorWithRed:((hex >> 16) & 255) / 255.0f
                           green:((hex >> 8) & 255) / 255.0f blue:(hex & 255) / 255.0f alpha:1];
}

UIColor *EMPrimaryText(void)   { return Color(0xf8f2ff); }
UIColor *EMSecondaryText(void) { return Color(0xc5afd8); }
UIColor *EMAccentText(void)    { return Color(0xd0a6ff); }
UIColor *EMErrorText(void)     { return Color(0xff9ec7); }
UIColor *EMSurfaceColor(EMThemeStyle style)
{
    switch (style) {
        case EMThemePanel: return Color(0x1a1223);
        case EMThemeSelected: return Color(0x352248);
        case EMThemeKey: return Color(0x2a1c3a);
        case EMThemeAccent: return Color(0x58367d);
        case EMThemeNavigation: return Color(0x21162c);
        default: return Color(0x110c18);
    }
}

UIImage *EMSolidImage(UIColor *color)
{
    CGSize size = CGSizeMake(2, 2);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    [color setFill];
    UIRectFill(CGRectMake(0, 0, size.width, size.height));
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [image stretchableImageWithLeftCapWidth:0 topCapHeight:0];
}

static NSDictionary *BarTextAttributes(UIColor *color, UIFont *font)
{
    NSString * const *colorKey = dlsym(RTLD_DEFAULT, "UITextAttributeTextColor");
    NSString * const *shadowKey = dlsym(RTLD_DEFAULT, "UITextAttributeTextShadowColor");
    NSString * const *fontKey = dlsym(RTLD_DEFAULT, "UITextAttributeFont");
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    if (colorKey) [attributes setObject:color forKey:*colorKey];
    if (shadowKey) [attributes setObject:[UIColor clearColor] forKey:*shadowKey];
    if (fontKey && font) [attributes setObject:font forKey:*fontKey];
    return attributes;
}

UIBarButtonItem *EMRefreshButton(id target, SEL action)
{
    UIBarButtonItem *button = [[[UIBarButtonItem alloc] initWithTitle:@"↻" style:UIBarButtonItemStylePlain
                                                               target:target action:action] autorelease];
    button.accessibilityLabel = EMLocalized(@"library.refresh");
    button.width = 44;
    if ([button respondsToSelector:@selector(setTitleTextAttributes:forState:)]) {
        [button setTitleTextAttributes:BarTextAttributes(EMAccentText(), [UIFont systemFontOfSize:24])
                             forState:UIControlStateNormal];
    }
    return button;
}

void EMStyleNavigation(UINavigationBar *bar)
{
    UIColor *surface = EMSurfaceColor(EMThemeNavigation);
    bar.barStyle = UIBarStyleBlackOpaque;
    bar.translucent = NO;
    bar.tintColor = surface;
    bar.backgroundColor = surface;
    [[UIApplication sharedApplication] setStatusBarStyle:UIStatusBarStyleBlackOpaque];
    if (![bar respondsToSelector:@selector(setBackgroundImage:forBarMetrics:)] ||
        ![UIBarButtonItem respondsToSelector:@selector(appearanceWhenContainedIn:)]) return;

    UIImage *background = EMSolidImage(surface);
    UIImage *clear = EMSolidImage([UIColor clearColor]);
    UIBarButtonItem *buttons = [UIBarButtonItem appearanceWhenContainedIn:[UINavigationBar class], nil];
    UIFont *buttonFont = [UIFont boldSystemFontOfSize:15];
    [buttons setTitleTextAttributes:BarTextAttributes(EMAccentText(), buttonFont) forState:UIControlStateNormal];
    [buttons setTitleTextAttributes:BarTextAttributes(EMPrimaryText(), buttonFont) forState:UIControlStateHighlighted];

    bar.tintColor = EMAccentText();
    [bar setTitleTextAttributes:BarTextAttributes(EMPrimaryText(), nil)];
    for (NSInteger mode = 0; mode < 2; mode++) {
        UIBarMetrics metrics = mode ? UIBarMetricsLandscapePhone : UIBarMetricsDefault;
        [buttons setBackgroundImage:clear forState:UIControlStateNormal barMetrics:metrics];
        [buttons setBackgroundImage:clear forState:UIControlStateHighlighted barMetrics:metrics];
        [bar setBackgroundImage:background forBarMetrics:metrics];
    }
    if ([bar respondsToSelector:@selector(setShadowImage:)]) [bar setShadowImage:clear];
}

@implementation EMRowCell {
    UILabel *_indicator;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier
{
    self = [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    if (self) {
        self.backgroundColor = EMSurfaceColor(EMThemeBackdrop);
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleGray;
        UIView *selection = [[UIView alloc] initWithFrame:CGRectZero];
        selection.backgroundColor = EMSurfaceColor(EMThemeSelected);
        self.selectedBackgroundView = selection;
        [selection release];
        self.textLabel.backgroundColor = [UIColor clearColor];
        self.textLabel.font = [UIFont boldSystemFontOfSize:17];
        self.textLabel.textColor = EMPrimaryText();
        self.textLabel.highlightedTextColor = EMPrimaryText();
        self.detailTextLabel.backgroundColor = [UIColor clearColor];
        self.detailTextLabel.font = [UIFont systemFontOfSize:13];
        self.detailTextLabel.textColor = EMSecondaryText();
        self.detailTextLabel.highlightedTextColor = EMPrimaryText();

        _indicator = [[UILabel alloc] initWithFrame:CGRectZero];
        _indicator.font = [UIFont boldSystemFontOfSize:22];
        _indicator.textColor = EMAccentText();
        _indicator.textAlignment = UITextAlignmentCenter;
        _indicator.backgroundColor = [UIColor clearColor];
        _indicator.isAccessibilityElement = NO;
        [self.contentView addSubview:_indicator];
    }
    return self;
}

- (void)dealloc
{
    [_indicator release];
    [super dealloc];
}

- (void)setTitle:(NSString *)title detail:(NSString *)detail indicator:(EMRowIndicator)indicator
{
    self.textLabel.text = title;
    self.detailTextLabel.text = detail;
    self.detailTextLabel.textColor = EMSecondaryText();
    _indicator.text = indicator == EMRowChevron ? @"›" : (indicator == EMRowCheckmark ? @"✓" : nil);
    self.accessibilityTraits = indicator == EMRowNoIndicator ? UIAccessibilityTraitNone : UIAccessibilityTraitButton;
    if (indicator == EMRowCheckmark) self.accessibilityTraits |= UIAccessibilityTraitSelected;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.contentView.bounds);
    CGFloat height = CGRectGetHeight(self.contentView.bounds);
    BOOL details = [self.detailTextLabel.text length] > 0;
    CGFloat textWidth = MAX(0, width - ([_indicator.text length] ? 56 : 36));
    self.textLabel.frame = CGRectMake(18, floor((height - (details ? 41 : 23)) / 2), textWidth, 23);
    self.detailTextLabel.frame = CGRectMake(18, floor(height / 2) + 2, textWidth, details ? 18 : 0);
    _indicator.frame = CGRectMake(width - 37, 0, 23, height);
}
@end

@implementation EMThemedTableController

- (id)init
{
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.tableView.backgroundColor = EMSurfaceColor(EMThemeBackdrop);
    self.tableView.backgroundView = nil;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.showsVerticalScrollIndicator = NO;
    self.tableView.sectionHeaderHeight = 0;
    self.tableView.sectionFooterHeight = 0;
    self.tableView.rowHeight = 59;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section
{
    return nil;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section
{
    return [[self tableView:table titleForHeaderInSection:section] length] ? 34 : 0;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section
{
    NSString *title = [self tableView:table titleForHeaderInSection:section];
    // Older UIKit supplies a metallic header when the delegate returns nil.
    CGFloat width = CGRectGetWidth(table.bounds);
    UIView *header = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, [title length] ? 34 : 0)] autorelease];
    header.backgroundColor = EMSurfaceColor(EMThemeBackdrop);
    if ([title length]) {
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(18, 9, MAX(0, width - 36), 20)];
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        label.text = title;
        label.textColor = EMAccentText();
        label.backgroundColor = [UIColor clearColor];
        label.font = [UIFont boldSystemFontOfSize:14];
        [header addSubview:label];
        [label release];
    }
    return header;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section
{
    return 0;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section
{
    UIView *footer = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
    footer.backgroundColor = EMSurfaceColor(EMThemeBackdrop);
    return footer;
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation
{
    return UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad ||
           orientation != UIInterfaceOrientationPortraitUpsideDown;
}
@end

@implementation EMTextController {
    NSString *_content;
    BOOL _monospaced;
}

- (id)initWithTitle:(NSString *)title text:(NSString *)text monospaced:(BOOL)monospaced
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        self.title = title;
        _content = [text copy];
        _monospaced = monospaced;
    }
    return self;
}

- (void)dealloc
{
    [_content release];
    [super dealloc];
}

- (void)loadView
{
    UIView *view = [[UIView alloc] initWithFrame:[[UIScreen mainScreen] applicationFrame]];
    view.backgroundColor = EMSurfaceColor(EMThemeBackdrop);
    self.view = view;
    [view release];

    UITextView *text = [[UITextView alloc] initWithFrame:CGRectInset(view.bounds, 14, 12)];
    text.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    text.backgroundColor = EMSurfaceColor(EMThemePanel);
    text.textColor = EMPrimaryText();
    text.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    text.editable = NO;
    text.font = _monospaced ? ([UIFont fontWithName:@"CourierNewPSMT" size:13] ?: [UIFont systemFontOfSize:13])
                            : [UIFont systemFontOfSize:16];
    text.text = _content;
    [view addSubview:text];
    [text release];
    UIBarButtonItem *copy = [[UIBarButtonItem alloc] initWithTitle:EMLocalized(@"text.copy")
        style:UIBarButtonItemStylePlain target:self action:@selector(copyText)];
    self.navigationItem.rightBarButtonItem = copy;
    [copy release];
}

- (void)copyText
{
    [UIPasteboard generalPasteboard].string = _content;
    self.navigationItem.rightBarButtonItem.title = EMLocalized(@"text.copied");
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation
{
    return UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad ||
           orientation != UIInterfaceOrientationPortraitUpsideDown;
}
@end
