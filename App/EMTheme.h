#import <UIKit/UIKit.h>

typedef enum {
    EMThemeBackdrop,
    EMThemePanel,
    EMThemeSelected,
    EMThemeKey,
    EMThemeAccent,
    EMThemeNavigation
} EMThemeStyle;

UIColor *EMSurfaceColor(EMThemeStyle style);
UIColor *EMPrimaryText(void);
UIColor *EMSecondaryText(void);
UIColor *EMAccentText(void);
UIColor *EMErrorText(void);

UIImage *EMSolidImage(UIColor *color);
void EMStyleNavigation(UINavigationBar *bar);
UIBarButtonItem *EMRefreshButton(id target, SEL action);

typedef enum {
    EMRowNoIndicator,
    EMRowChevron,
    EMRowCheckmark
} EMRowIndicator;

@interface EMRowCell : UITableViewCell
- (void)setTitle:(NSString *)title detail:(NSString *)detail indicator:(EMRowIndicator)indicator;
@end

@interface EMThemedTableController : UITableViewController
@end

@interface EMTextController : UIViewController
- (id)initWithTitle:(NSString *)title text:(NSString *)text monospaced:(BOOL)monospaced;
@end
