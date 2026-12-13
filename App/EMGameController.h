#import <UIKit/UIKit.h>
#include "EMLayout.h"
@class EMSuite, EMMIDlet;

@interface EMGameController : UIViewController
- (id)initWithSuite:(EMSuite *)suite midlet:(EMMIDlet *)midlet size:(CGSize)size
          controls:(EMControlLayout)controls;
@end
