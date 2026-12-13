#include "EMLayout.h"
#include <math.h>

static void LayoutKeys(EMGameLayout *layout, EMRect left, EMRect right, double gap, EMControlLayout controls)
{
    bool both = controls == EMControlsBoth;
    bool dpad = controls != EMControlsNumbers;
    bool numbers = controls != EMControlsDPad;
    int rows = numbers ? 5 : 4;
    double row = floor(fmax(0, left.height - (rows - 1) * gap) / rows);
    double column = floor(fmax(0, left.width - 2 * gap) / 3);
    double softWidth = both ? left.width : floor(fmax(0, left.width - gap) / 2);
    layout->keys[0] = (EMRect){left.x, left.y, softWidth, row};
    layout->keys[1] = (EMRect){right.x + right.width - softWidth, right.y, softWidth, row};

    if (dpad) {
        const int dpadX[] = {1, 0, 1, 2, 1};
        const int dpadY[] = {0, 1, 1, 1, 2};
        double inset = both ? floor(row / 2) : 0;
        for (unsigned i = 0; i < 5; i++) {
            layout->keys[i + 2] = (EMRect){
                left.x + dpadX[i] * (column + gap), left.y + (dpadY[i] + 1) * (row + gap) + inset, column, row
            };
        }
    }
    if (numbers) {
        for (unsigned i = 0; i < 12; i++) {
            layout->keys[i + 7] = (EMRect){
                right.x + (i % 3) * (column + gap), right.y + (1 + i / 3) * (row + gap), column, row
            };
        }
    }
}

EMGameLayout EMLayoutGame(double width, double height, double gameWidth, double gameHeight, bool tablet,
                          EMControlLayout controls)
{
    EMGameLayout result = {0};
    if (width <= 0 || height <= 0 || gameWidth <= 0 || gameHeight <= 0) return result;

    bool landscape = width > height * 1.18;
    bool both = controls == EMControlsBoth;
    bool onlyDpad = controls == EMControlsDPad;
    double margin = tablet ? 24 : 10;
    double gap = tablet ? 9 : 5;
    EMRect screenArea, left, right;
    if (tablet && landscape) {
        double side = fmin(218, floor(width * 0.21));
        double padHeight = fmin(onlyDpad ? 235 : 294, fmax(0, height - 2 * margin));
        double y = floor((height - padHeight) / 2);
        left = (EMRect){margin, y, side, padHeight};
        right = (EMRect){width - margin - side, y, side, padHeight};
        double leftSpace = controls == EMControlsNumbers ? margin : 2 * margin + side;
        double rightSpace = onlyDpad ? margin : 2 * margin + side;
        screenArea = (EMRect){leftSpace, margin, width - leftSpace - rightSpace, height - 2 * margin};
        if (!both) left = right = onlyDpad ? left : right;
    } else {
        EMRect panel;
        if (landscape) {
            double padWidth = both ? fmin(270, floor(width * 0.47)) : fmin(195, floor(width * 0.36));
            double padHeight = fmin(onlyDpad ? 176 : 215, fmax(0, height - 2 * margin));
            double x = onlyDpad ? margin : width - padWidth - margin;
            panel = (EMRect){x, floor((height - padHeight) / 2), padWidth, padHeight};
            screenArea = (EMRect){onlyDpad ? x + padWidth + margin : margin,
                                  margin, width - padWidth - 3 * margin, height - 2 * margin};
        } else {
            double limit = tablet ? (both ? 614 : 336) : (both ? 344 : 230);
            double padWidth = fmin(limit, fmax(0, width - 2 * margin));
            double padHeight = fmin(tablet ? 285 : 206, floor(height * (tablet ? 0.34 : 0.46)));
            if (onlyDpad) padHeight -= floor((padHeight + gap) / 5);
            panel = (EMRect){floor((width - padWidth) / 2), height - padHeight - margin, padWidth, padHeight};
            screenArea = (EMRect){margin, margin, width - 2 * margin, panel.y - 2 * margin};
        }
        left = right = panel;
        if (both) {
            double separation = tablet ? 2 * margin : 10;
            double half = floor(fmax(0, panel.width - separation) / 2);
            left.width = right.width = half;
            right.x += half + separation;
        }
    }

    double scale = fmax(0, fmin(screenArea.width / gameWidth, screenArea.height / gameHeight));
    double screenWidth = floor(gameWidth * scale), screenHeight = floor(gameHeight * scale);
    result.screen = (EMRect){
        floor(screenArea.x + (screenArea.width - screenWidth) / 2),
        floor(screenArea.y + (screenArea.height - screenHeight) / 2),
        screenWidth, screenHeight
    };
    LayoutKeys(&result, left, right, gap, controls);
    return result;
}
