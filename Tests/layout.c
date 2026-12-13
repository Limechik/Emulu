#include "EMLayout.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static bool Overlap(EMRect a, EMRect b)
{
    return a.x < b.x + b.width && b.x < a.x + a.width &&
           a.y < b.y + b.height && b.y < a.y + a.height;
}

static void CheckLayout(double width, double height, double gameWidth, double gameHeight, bool tablet,
                        EMControlLayout controls)
{
    EMGameLayout layout = EMLayoutGame(width, height, gameWidth, gameHeight, tablet, controls);
    EMRect screen = layout.screen;
    assert(screen.width > 0 && screen.height > 0);
    assert(screen.x >= 0 && screen.y >= 0);
    assert(screen.x + screen.width <= width && screen.y + screen.height <= height);
    assert(fabs(screen.width * gameHeight - screen.height * gameWidth) <= fmax(gameWidth, gameHeight));

    for (unsigned i = 0; i < EMGameKeyCount; i++) {
        EMRect key = layout.keys[i];
        bool visible = i < 2 || (i < 7 ? controls != EMControlsNumbers : controls != EMControlsDPad);
        if (!visible) {
            assert(key.width == 0 && key.height == 0);
            continue;
        }
        assert(key.width >= (tablet ? 44 : 24) && key.height >= (tablet ? 44 : 24));
        assert(key.x >= 0 && key.y >= 0);
        assert(key.x + key.width <= width && key.y + key.height <= height);
        assert(!Overlap(screen, key));
        for (unsigned j = 0; j < i; j++) {
            if (layout.keys[j].width > 0) assert(!Overlap(key, layout.keys[j]));
        }
    }

    if (tablet && width > height) {
        if (controls != EMControlsNumbers) assert(layout.keys[0].x + layout.keys[0].width <= screen.x);
        if (controls != EMControlsDPad) assert(layout.keys[1].x >= screen.x + screen.width);
    }
}

int main(void)
{
    for (int mode = EMControlsBoth; mode < EMControlLayoutCount; mode++) {
        CheckLayout(320, 416, 240, 320, false, (EMControlLayout)mode);
        CheckLayout(568, 268, 320, 240, false, (EMControlLayout)mode);
        CheckLayout(768, 960, 240, 320, true, (EMControlLayout)mode);
        CheckLayout(1024, 704, 240, 320, true, (EMControlLayout)mode);
        CheckLayout(1024, 704, 320, 240, true, (EMControlLayout)mode);
        CheckLayout(320, 416, 64, 1024, false, (EMControlLayout)mode);
        CheckLayout(568, 268, 1024, 64, false, (EMControlLayout)mode);
        CheckLayout(1024, 704, 333, 217, true, (EMControlLayout)mode);
    }
    puts("PASS all keypad modes and viewport geometry on iPad and iPhone");
    return 0;
}
