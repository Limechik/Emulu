#import "EMCustomResolutionController.h"
#import "EMLocalization.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

enum { MinimumDimension = 64, MaximumDimension = 1024 };

static BOOL SupportedDimension(CGFloat value)
{
    return value >= MinimumDimension && value <= MaximumDimension && value == floor(value);
}

BOOL EMResolutionIsSupported(CGSize size)
{
    return SupportedDimension(size.width) && SupportedDimension(size.height);
}

static NSInteger ReadDimension(NSString *text)
{
    NSString *digits = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSInteger value = 0;
    for (NSUInteger i = 0; i < [digits length]; i++) {
        unichar digit = [digits characterAtIndex:i];
        if (digit < '0' || digit > '9') return 0;
        value = value * 10 + (digit - '0');
        if (value > MaximumDimension) return 0;
    }
    return value;
}

static UITextField *DimensionField(NSString *label, NSInteger value)
{
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 92, 36)];
    field.keyboardType = UIKeyboardTypeNumberPad;
    field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    field.textAlignment = UITextAlignmentCenter;
    field.textColor = EMPrimaryText();
    field.backgroundColor = EMSurfaceColor(EMThemePanel);
    field.layer.cornerRadius = 4;
    field.font = [UIFont systemFontOfSize:17];
    field.text = [NSString stringWithFormat:@"%ld", (long)value];
    field.accessibilityLabel = label;
    return field;
}

@implementation EMCustomResolutionController {
    UITextField *_widthField;
    UITextField *_heightField;
    void (^_save)(CGSize);
}

- (id)initWithSize:(CGSize)size save:(void (^)(CGSize size))save
{
    self = [super init];
    if (self) {
        self.title = EMLocalized(@"resolution.custom_title");
        _widthField = DimensionField(EMLocalized(@"resolution.width"), (NSInteger)size.width);
        _heightField = DimensionField(EMLocalized(@"resolution.height"), (NSInteger)size.height);
        _save = [save copy];
    }
    return self;
}

- (void)dealloc
{
    [_widthField release];
    [_heightField release];
    [_save release];
    [super dealloc];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.tableView.rowHeight = 44;
    UIBarButtonItem *save = [[UIBarButtonItem alloc] initWithTitle:EMLocalized(@"resolution.save")
        style:UIBarButtonItemStylePlain target:self action:@selector(saveResolution)];
    self.navigationItem.rightBarButtonItem = save;
    [save release];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section
{
    return 2;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index
{
    static NSString *const identifier = @"ResolutionDimension";
    EMRowCell *cell = (EMRowCell *)[table dequeueReusableCellWithIdentifier:identifier];
    if (!cell) cell = [[[EMRowCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier] autorelease];
    UITextField *field = index.row == 0 ? _widthField : _heightField;
    [cell setTitle:field.accessibilityLabel detail:nil indicator:EMRowNoIndicator];
    cell.accessoryView = field;
    cell.isAccessibilityElement = NO;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index
{
    [table deselectRowAtIndexPath:index animated:NO];
    UITextField *field = index.row == 0 ? _widthField : _heightField;
    [field becomeFirstResponder];
}

- (void)saveResolution
{
    CGSize size = CGSizeMake(ReadDimension(_widthField.text), ReadDimension(_heightField.text));
    if (EMResolutionIsSupported(size)) {
        [self.view endEditing:YES];
        _save(size);
        return;
    }

    NSString *message = [NSString stringWithFormat:EMLocalized(@"resolution.validation"),
                         MinimumDimension, MaximumDimension];
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:self.title message:message delegate:nil
                                          cancelButtonTitle:@"OK" otherButtonTitles:nil];
    [alert show];
    [alert release];
}
@end
