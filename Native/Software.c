#include "Software.h"

struct image *s2_surface;

struct vertex { float x, y, u, v; };

static void triangle(struct vertex a, struct vertex b, struct vertex c,
                     struct image *source, int alpha, enum s2_blend mode, bool shared)
{
    float det = (b.y-c.y)*(a.x-c.x) + (c.x-b.x)*(a.y-c.y);
    if (!isfinite(det) || fabsf(det) < 0.00001f) return;
    int left = fmaxf(0, floorf(fminf(a.x, fminf(b.x,c.x))));
    int top = fmaxf(0, floorf(fminf(a.y, fminf(b.y,c.y))));
    int right = fminf(s2_surface->width, ceilf(fmaxf(a.x, fmaxf(b.x,c.x))));
    int bottom = fminf(s2_surface->height, ceilf(fmaxf(a.y, fmaxf(b.y,c.y))));
    for (int y=top; y<bottom; y++) for (int x=left; x<right; x++) {
        float px=x+0.5f-c.x, py=y+0.5f-c.y;
        float l=((b.y-c.y)*px+(c.x-b.x)*py)/det;
        float m=((c.y-a.y)*px+(a.x-c.x)*py)/det;
        float n=1-l-m;
        if (l<0 || m<0 || n<0 || (shared && l==0)) continue;
        int u=l*a.u+m*b.u+n*c.u, v=l*a.v+m*b.v+n*c.v;
        if (u<0 || u>=source->width || v<0 || v>=source->height) continue;
        pixel_t s=source->pixels[v*source->width+u];
        pixel_t *d=s2_surface->pixels+y*s2_surface->width+x;
        int weight=alpha*get_pixel_a(s)/255;
        int dest=mode==S2_ADD ? 255 : 255-weight;
        if (mode==S2_DIM) weight/=2;
        pixel_t result=0xff000000;
        for (int i=0;i<24;i+=8) {
            int k=(((s>>i)&255)*weight+((*d>>i)&255)*dest)/255;
            result|=(pixel_t)(k>255 ? 255 : k)<<i;
        }
        *d=result;
    }
}

void s2_quad(enum s2_blend mode, float x1,float y1,float x2,float y2,
             float x3,float y3,float x4,float y4,struct image *s,
             int sx,int sy,int sw,int sh,int alpha)
{
    if (sw < 0) sw = s->width;
    if (sh < 0) sh = s->height;
    struct vertex a={x1,y1,sx,sy}, b={x2,y2,sx+sw,sy}, c={x3,y3,sx,sy+sh}, d={x4,y4,sx+sw,sy+sh};
    triangle(a,b,c,s,alpha,mode,false);
    triangle(d,c,b,s,alpha,mode,true);
}

void s2_blit(enum s2_blend mode, int x,int y,int w,int h,struct image *s,
             int sx,int sy,int sw,int sh,int alpha)
{
    if (w < 0) w=s->width;
    if (h < 0) h=s->height;
    if (sw < 0) sw=s->width;
    if (sh < 0) sh=s->height;
    if (sw != w || sh != h) {
        s2_quad(mode,x,y,x+w,y,x,y+h,x+w,y+h,s,sx,sy,sw,sh,alpha);
        return;
    }
    if (mode==S2_NORMAL && alpha==255 && sx==0 && sy==0 && w==s->width && h==s->height &&
        w==s2_surface->width && h==s2_surface->height && x==0 && y==0 && s==get_layer_image(LAYER_BG)) {
        draw_image_copy(s2_surface,x,y,s,w,h,sx,sy);
        return;
    }
    switch (mode) {
    case S2_NORMAL: draw_image_normal(s2_surface,x,y,s,w,h,sx,sy,alpha); break;
    case S2_ADD: draw_image_add(s2_surface,x,y,s,w,h,sx,sy,alpha); break;
    case S2_DIM: draw_image_dim(s2_surface,x,y,s,w,h,sx,sy,alpha); break;
    }
}
