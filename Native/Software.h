#pragma once
#include "Suika/suika.h"

// Suika2 CPU image blitters for systems without an MTLDevice (e.g. CI VMs).
extern struct image *s2_surface;
enum s2_blend { S2_NORMAL, S2_ADD, S2_DIM };
void s2_blit(enum s2_blend mode, int x, int y, int w, int h, struct image *image,
             int sx, int sy, int sw, int sh, int alpha);
void s2_quad(enum s2_blend mode, float x1, float y1, float x2, float y2,
             float x3, float y3, float x4, float y4, struct image *image,
             int sx, int sy, int sw, int sh, int alpha);
