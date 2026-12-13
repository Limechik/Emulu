#ifndef EM_LAYOUT_H
#define EM_LAYOUT_H

#include <stdbool.h>

typedef struct {
    double x, y, width, height;
} EMRect;

typedef enum {
    EMControlsBoth,
    EMControlsNumbers,
    EMControlsDPad,
    EMControlLayoutCount
} EMControlLayout;

enum { EMGameKeyCount = 19 };

typedef struct {
    EMRect screen;
    EMRect keys[EMGameKeyCount];
} EMGameLayout;

EMGameLayout EMLayoutGame(double width, double height, double gameWidth, double gameHeight, bool tablet, EMControlLayout controls);

#endif
