#import "EMFallingCharactersView.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

typedef struct {
    CGFloat startX;
    CGFloat endX;
    CGFloat width;
    CGFloat angle;
    CFTimeInterval duration;
    CFTimeInterval phase;
} FallingSprite;

static const FallingSprite Sprites[] = {
    {0.09, 0.21, 37,  0.23, 8.0, 0.16},
    {0.28, 0.18, 30, -0.29, 9.7, 0.63},
    {0.44, 0.55, 45,  0.19, 7.3, 0.42},
    {0.64, 0.53, 33, -0.25, 8.9, 0.84},
    {0.79, 0.89, 39,  0.31, 9.4, 0.29},
    {0.91, 0.78, 28, -0.21, 7.8, 0.69},
};

@implementation EMFallingCharactersView {
    CGSize _animatedSize;
}

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.layer.zPosition = 1;
    }
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(_animatedSize, size) || CGRectIsEmpty(self.bounds)) return;
    _animatedSize = size;

    UIImage *image = [UIImage imageNamed:@"Boykisser.png"] ?: [UIImage imageNamed:@"FallingCat.png"];
    if (!image) return;
    CGFloat scale = UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad ? 1.4f : 1;
    CGFloat aspect = image.size.height / image.size.width;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.sublayers = nil;
    for (NSUInteger i = 0; i < sizeof Sprites / sizeof Sprites[0]; i++) {
        FallingSprite spec = Sprites[i];
        CGFloat width = spec.width * scale;
        CGFloat height = width * aspect;
        CGPoint start = CGPointMake(size.width * spec.startX, -height);
        CGPoint end = CGPointMake(size.width * spec.endX, size.height + height);
        CALayer *sprite = [CALayer layer];
        sprite.bounds = CGRectMake(0, 0, width, height);
        sprite.position = start;
        sprite.contents = (id)image.CGImage;
        sprite.opacity = 0.82f;
        [self.layer addSublayer:sprite];

        CABasicAnimation *fall = [CABasicAnimation animationWithKeyPath:@"position"];
        fall.fromValue = [NSValue valueWithCGPoint:start];
        fall.toValue = [NSValue valueWithCGPoint:end];
        fall.duration = spec.duration;
        CABasicAnimation *tilt = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        tilt.fromValue = [NSNumber numberWithFloat:-spec.angle];
        tilt.toValue = [NSNumber numberWithFloat:spec.angle];
        tilt.duration = spec.duration;

        CAAnimationGroup *animation = [CAAnimationGroup animation];
        animation.animations = [NSArray arrayWithObjects:fall, tilt, nil];
        animation.duration = spec.duration;
        animation.repeatCount = INFINITY;
        animation.beginTime = [sprite convertTime:CACurrentMediaTime() fromLayer:nil] - spec.phase * spec.duration;
        [sprite addAnimation:animation forKey:@"fall"];
    }
    [CATransaction commit];
}
@end
