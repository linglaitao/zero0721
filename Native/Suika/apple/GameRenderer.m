// -*- coding: utf-8; tab-width: 4; indent-tabs-mode: nil; c-basic-offset: 4; -*-

/*
 * Suika2
 * Copyright (C) 2001-2023, Keiichi Tabata. All rights reserved.
 */

//
// GameRenderer: The Suika2 HAL for Apple macOS/iOS/iPadOS with Metal
//

@import simd;
@import MetalKit;

#import "GameRenderer.h"
#import "GameShaderTypes.h"
#import "GameViewControllerProtocol.h"

// Suika2 Base
#import "../../Software.h"

// POSIX
#import <sys/time.h>

// Suika2 HAL implementation
#import "aunit.h"

//
// GameView Objects (accessed by the HAL functions)
//
static __weak id<GameViewControllerProtocol> theViewController;
static bool finished;
static int blended;
static MTKView *theMTKView;
static id<MTLDevice> theDevice;
static id<MTLRenderPipelineState> theNormalPipelineState;
static id<MTLRenderPipelineState> theAddPipelineState;
static id<MTLRenderPipelineState> theDimPipelineState;
static id<MTLRenderPipelineState> theRulePipelineState;
static id<MTLRenderPipelineState> theMeltPipelineState;
static id<MTLCommandBuffer> theCommandBuffer;
static id<MTLRenderCommandEncoder> theRenderEncoder;
static MTLRenderPassDescriptor *framePass;

//
// Forward declarations
//
static BOOL runSuika2Frame(void);
static void drawPrimitives(int dst_left, int dst_top, int dst_width, int dst_height,
                           struct image *src_image,
                           struct image *rule_image,
                           int src_left, int src_top, int src_width, int src_height,
                           int alpha,
                           id<MTLRenderPipelineState> pipeline);
static void drawPrimitives3D(float x1, float y1, float x2, float y2, float x3, float y3, float x4, float y4,
                             struct image *src_image,
                             struct image *rule_image,
                             int src_left, int src_top, int src_width, int src_height,
                             int alpha,
                             id<MTLRenderPipelineState> pipeline);

//
// GameRender
//

@interface GameRenderer ()
- (BOOL)completeFrame;
@end

@implementation GameRenderer
{
    id<MTLCommandQueue> _commandQueue;
    id<MTLTexture> _target;
    id<MTLBuffer> _output;
    size_t _pitch;
    BOOL _available;
}

- (nonnull instancetype)initWithMetalKitView:(nonnull MTKView *)mtkView andController:(nonnull id<GameViewControllerProtocol>)controller {
    NSError *error = NULL;

    self = [super init];
    if(self == nil)
        return nil;

    theMTKView = mtkView;
    theDevice = mtkView.device;
    theViewController = controller;

    // Load shaders.
    NSString *path = [NSBundle.mainBundle pathForResource:@"SuikaShaders" ofType:@"txt"];
    NSString *source = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&error];
    if (!source) return nil;
    id<MTLLibrary> defaultLibrary = [theDevice newLibraryWithSource:source options:nil error:&error];
    if (!defaultLibrary) { NSLog(@"Suika2 shader: %@", error); return nil; }

    // Construct the normal shader pipeline.
    MTLRenderPipelineDescriptor *normalPipelineStateDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
    normalPipelineStateDescriptor.label = @"Normal Texturing Pipeline";
    normalPipelineStateDescriptor.vertexFunction = [defaultLibrary newFunctionWithName:@"vertexShader"];
    normalPipelineStateDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"fragmentNormalShader"];
    normalPipelineStateDescriptor.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat;
    normalPipelineStateDescriptor.colorAttachments[0].blendingEnabled = YES;
    normalPipelineStateDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    normalPipelineStateDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    normalPipelineStateDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    normalPipelineStateDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    normalPipelineStateDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    normalPipelineStateDescriptor.colorAttachments[0].destinationAlphaBlendFactor =  MTLBlendFactorOne;
    normalPipelineStateDescriptor.depthAttachmentPixelFormat = theMTKView.depthStencilPixelFormat;
    theNormalPipelineState = [theDevice newRenderPipelineStateWithDescriptor:normalPipelineStateDescriptor error:&error];
    if (!theNormalPipelineState) { NSLog(@"Suika2 Metal: %@", error); return nil; }

    // Construct the add shader pipeline.
    MTLRenderPipelineDescriptor *addPipelineStateDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
    addPipelineStateDescriptor.label = @"Normal Texturing Pipeline";
    addPipelineStateDescriptor.vertexFunction = [defaultLibrary newFunctionWithName:@"vertexShader"];
    addPipelineStateDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"fragmentNormalShader"];
    addPipelineStateDescriptor.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat;
    addPipelineStateDescriptor.colorAttachments[0].blendingEnabled = TRUE;
    addPipelineStateDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    addPipelineStateDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    addPipelineStateDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    addPipelineStateDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    addPipelineStateDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
    addPipelineStateDescriptor.colorAttachments[0].destinationAlphaBlendFactor =  MTLBlendFactorOne;
    addPipelineStateDescriptor.depthAttachmentPixelFormat = theMTKView.depthStencilPixelFormat;
    theAddPipelineState = [theDevice newRenderPipelineStateWithDescriptor:addPipelineStateDescriptor error:&error];
    if (!theAddPipelineState) { NSLog(@"Suika2 Metal: %@", error); return nil; }

    // Construct a dim shader pipeline.
    MTLRenderPipelineDescriptor *dimPipelineStateDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
    dimPipelineStateDescriptor.label = @"Dim Texturing Pipeline";
    dimPipelineStateDescriptor.vertexFunction = [defaultLibrary newFunctionWithName:@"vertexShader"];
    dimPipelineStateDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"fragmentDimShader"];
    dimPipelineStateDescriptor.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat;
    dimPipelineStateDescriptor.colorAttachments[0].blendingEnabled = TRUE;
    dimPipelineStateDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    dimPipelineStateDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    dimPipelineStateDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    dimPipelineStateDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    dimPipelineStateDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    dimPipelineStateDescriptor.colorAttachments[0].destinationAlphaBlendFactor =  MTLBlendFactorOne;
    dimPipelineStateDescriptor.depthAttachmentPixelFormat = theMTKView.depthStencilPixelFormat;
    theDimPipelineState = [theDevice newRenderPipelineStateWithDescriptor:dimPipelineStateDescriptor error:&error];
    if (!theDimPipelineState) { NSLog(@"Suika2 Metal: %@", error); return nil; }

    // Construct a rule shader pipeline.
    MTLRenderPipelineDescriptor *rulePipelineStateDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
    rulePipelineStateDescriptor.label = @"Rule Texturing Pipeline";
    rulePipelineStateDescriptor.vertexFunction = [defaultLibrary newFunctionWithName:@"vertexShader"];
    rulePipelineStateDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"fragmentRuleShader"];
    rulePipelineStateDescriptor.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat;
    rulePipelineStateDescriptor.colorAttachments[0].blendingEnabled = TRUE;
    rulePipelineStateDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    rulePipelineStateDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    rulePipelineStateDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    rulePipelineStateDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    rulePipelineStateDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    rulePipelineStateDescriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
    rulePipelineStateDescriptor.depthAttachmentPixelFormat = theMTKView.depthStencilPixelFormat;
    theRulePipelineState = [theDevice newRenderPipelineStateWithDescriptor:rulePipelineStateDescriptor error:&error];
    if (!theRulePipelineState) { NSLog(@"Suika2 Metal: %@", error); return nil; }

    // Construct a melt shader pipeline.
    MTLRenderPipelineDescriptor *meltPipelineStateDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
    meltPipelineStateDescriptor.label = @"Melt Texturing Pipeline";
    meltPipelineStateDescriptor.vertexFunction = [defaultLibrary newFunctionWithName:@"vertexShader"];
    meltPipelineStateDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"fragmentMeltShader"];
    meltPipelineStateDescriptor.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat;
    meltPipelineStateDescriptor.colorAttachments[0].blendingEnabled = TRUE;
    meltPipelineStateDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    meltPipelineStateDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    meltPipelineStateDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    meltPipelineStateDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    meltPipelineStateDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    meltPipelineStateDescriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
    meltPipelineStateDescriptor.depthAttachmentPixelFormat = theMTKView.depthStencilPixelFormat;
    theMeltPipelineState = [theDevice newRenderPipelineStateWithDescriptor:meltPipelineStateDescriptor error:&error];
    if (!theMeltPipelineState) { NSLog(@"Suika2 Metal: %@", error); return nil; }

    // Create a command queue.
    _commandQueue = [theDevice newCommandQueue];

    // Use one owned target for the complete Suika2 frame. UIKit can snapshot this
    // same output during orientation changes without relying on a CAMetalDrawable.
    MTLTextureDescriptor *target = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:mtkView.colorPixelFormat
        width:conf_window_width height:conf_window_height mipmapped:NO];
    target.storageMode = MTLStorageModePrivate;
    target.usage = MTLTextureUsageRenderTarget;
    _target = [theDevice newTextureWithDescriptor:target];
    _pitch = ((size_t)conf_window_width * 4 + 255) & ~(size_t)255;
    _output = [theDevice newBufferWithLength:_pitch * conf_window_height options:MTLResourceStorageModeShared];
    if (!_target || !_output || !_commandQueue) return nil;
    framePass = [MTLRenderPassDescriptor renderPassDescriptor];
    framePass.colorAttachments[0].texture = _target;
    framePass.colorAttachments[0].loadAction = MTLLoadActionClear;
    framePass.colorAttachments[0].storeAction = MTLStoreActionStore;

    // Verify the actual texture upload, shader, render pass and readback once,
    // before on_event_init creates the game's textures. Never present this probe.
    struct image *probe = create_image(4, 4);
    if (!probe) return nil;
    clear_image_color(probe, make_pixel(255, 34, 113, 192));
    theCommandBuffer = [_commandQueue commandBuffer];
    drawPrimitives(0, 0, conf_window_width, conf_window_height, probe, NULL,
                   0, 0, 4, 4, 255, theNormalPipelineState);
    BOOL rendered = [self completeFrame];
    destroy_image(probe);
    const uint8_t *center = (const uint8_t *)_output.contents +
        _pitch * (conf_window_height / 2) + (conf_window_width / 2) * 4;
    if (!rendered || abs(center[2]-34) > 3 || abs(center[1]-113) > 3 || abs(center[0]-192) > 3) {
        NSLog(@"Suika2 Metal readback failed, using software rendering");
        return nil;
    }
    return self;
}

- (void)drawInMTKView:(nonnull MTKView *)view {
    _available = NO;
    if (finished) return;
    if ([theViewController isVideoPlaying]) {
        if (!runSuika2Frame()) finished = true;
        return;
    }
    theCommandBuffer = [_commandQueue commandBuffer];
    theCommandBuffer.label = @"Suika2 stage";
    theRenderEncoder = nil;
    if (!runSuika2Frame()) finished = true;
    _available = [self completeFrame];
}

- (BOOL)completeFrame {
    BOOL drawn = theRenderEncoder != nil;
    if (drawn) {
        [theRenderEncoder endEncoding];
        id<MTLBlitCommandEncoder> copy = [theCommandBuffer blitCommandEncoder];
        [copy copyFromTexture:_target sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0)
                   sourceSize:MTLSizeMake(_target.width,_target.height,1)
                     toBuffer:_output destinationOffset:0 destinationBytesPerRow:_pitch
        destinationBytesPerImage:_pitch * _target.height];
        [copy endEncoding];
    }
    [theCommandBuffer commit];
    [theCommandBuffer waitUntilCompleted];
    if (theCommandBuffer.status == MTLCommandBufferStatusError) {
        NSLog(@"Suika2 Metal command failed: %@",theCommandBuffer.error);
        drawn = NO;
        finished = true;
    }
    theCommandBuffer = nil;
    theRenderEncoder = nil;
    return drawn;
}

- (const void *)frameBytes { return _available ? _output.contents : NULL; }
- (size_t)rowBytes { return _pitch; }

- (void)mtkView:(nonnull MTKView *)view drawableSizeWillChange:(CGSize)size {
}

@end

//
// HAL
//

//
// Run a Suika2 frame.
//
static BOOL runSuika2Frame(void)
{
    if(!on_event_frame()) {
        save_global_data();
        save_seen();
        return FALSE;
    }

    return TRUE;
}

//
// テクスチャの更新を通知する
//
void notify_image_update(struct image *img)
{
    if (!theDevice || !img->pixels || !img->width || !img->height) return;
    // replaceRegion uploads synchronously, including images loaded outside drawInMTKView.
    MTLRegion region = {{ 0, 0, 0 }, {img->width, img->height, 1}};
    id<MTLTexture> texture = nil;

    if (img->texture == NULL) {
        // For the first time, create a texture.
        MTLTextureDescriptor *textureDescriptor = [[MTLTextureDescriptor alloc] init];
        textureDescriptor.pixelFormat = MTLPixelFormatBGRA8Unorm;
        textureDescriptor.width = img->width;
        textureDescriptor.height = img->height;
        texture = [theDevice newTextureWithDescriptor:textureDescriptor];
        img->texture = (__bridge_retained void *)texture;
    } else {
        // Get the existing texture.
        texture = (__bridge id<MTLTexture>)(img->texture);
    }

    // Upload the pixels.
    [texture replaceRegion:region mipmapLevel:0 withBytes:img->pixels bytesPerRow:img->width * 4];
}

//
// テクスチャの破棄を通知する
//
void notify_image_free(struct image *img)
{
    if (img->texture) {
        (void)CFBridgingRelease(img->texture);
        img->texture = NULL;
    }
}

void S2ResetRenderer(id<GameViewControllerProtocol> controller)
{
    theViewController = controller;
    theMTKView = nil;
    theDevice = nil;
    theNormalPipelineState = theAddPipelineState = theDimPipelineState = nil;
    theRulePipelineState = theMeltPipelineState = nil;
    theCommandBuffer = nil;
    theRenderEncoder = nil;
    framePass = nil;
    finished = false;
    blended = 0;
}

bool S2Finished(void) { return finished; }
int S2BlendedFrames(void) { return blended; }

//
// Render an image to the screen with the "normal" pipeline.
//
void render_image_normal(int dst_left, int dst_top, int dst_width, int dst_height, struct image *src_image, int src_left, int src_top, int src_width, int src_height, int alpha)
{
    if (alpha > 0 && alpha < 255 && src_image->width == conf_window_width) blended++;
    if (s2_surface) {
        s2_blit(S2_NORMAL, dst_left, dst_top, dst_width, dst_height, src_image, src_left, src_top, src_width, src_height, alpha);
        return;
    }
    if (dst_width == -1)
        dst_width = src_image->width;
    if (dst_height == -1)
        dst_height = src_image->height;
    if (src_width == -1)
        src_width = src_image->width;
    if (src_height == -1)
        src_height = src_image->height;

    drawPrimitives(dst_left, dst_top, dst_width, dst_height, src_image, NULL, src_left, src_top, src_width, src_height, alpha, theNormalPipelineState);
}

//
// Render an image to the screen with the "add" pipeline.
//
void render_image_add(int dst_left, int dst_top, int dst_width, int dst_height, struct image *src_image, int src_left, int src_top, int src_width, int src_height, int alpha)
{
    if (s2_surface) {
        s2_blit(S2_ADD, dst_left, dst_top, dst_width, dst_height, src_image, src_left, src_top, src_width, src_height, alpha);
        return;
    }
    if (dst_width == -1)
        dst_width = src_image->width;
    if (dst_height == -1)
        dst_height = src_image->height;
    if (src_width == -1)
        src_width = src_image->width;
    if (src_height == -1)
        src_height = src_image->height;

    drawPrimitives(dst_left, dst_top, dst_width, dst_height, src_image, NULL, src_left, src_top, src_width, src_height, alpha, theAddPipelineState);
}

//
// Render an image to the screen with the "dim" pipeline.
//
void render_image_dim(int dst_left, int dst_top, int dst_width, int dst_height, struct image *src_image, int src_left, int src_top, int src_width, int src_height, int alpha)
{
    if (s2_surface) {
        s2_blit(S2_DIM, dst_left, dst_top, dst_width, dst_height, src_image, src_left, src_top, src_width, src_height, alpha);
        return;
    }
    if (dst_width == -1)
        dst_width = src_image->width;
    if (dst_height == -1)
        dst_height = src_image->height;
    if (src_width == -1)
        src_width = src_image->width;
    if (src_height == -1)
        src_height = src_image->height;

    drawPrimitives(dst_left, dst_top, dst_width, dst_height, src_image, NULL, src_left, src_top, src_width, src_height, alpha, theDimPipelineState);
}

//
// Render an image to the screen with the "rule" pipeline.
//
void render_image_rule(struct image *src_img, struct image *rule_img, int threshold)
{
    if (s2_surface) { draw_image_rule(s2_surface, src_img, rule_img, threshold); return; }
    drawPrimitives(0, 0, src_img->width, src_img->height, src_img, rule_img, 0, 0, src_img->width, src_img->height, threshold, theRulePipelineState);
}

//
// Render an image to the screen with the "melt" pipeline.
//
void render_image_melt(struct image *src_img, struct image *rule_img, int progress)
{
    if (s2_surface) { draw_image_melt(s2_surface, src_img, rule_img, progress); return; }
    drawPrimitives(0, 0, src_img->width, src_img->height, src_img, rule_img, 0, 0, src_img->width, src_img->height, progress, theMeltPipelineState);
}

//
// Draw a rectangle with a specified pipeline.
//
static void drawPrimitives(int dst_left, int dst_top, int dst_width, int dst_height,
                           struct image *src_image,
                           struct image *rule_image,
                           int src_left, int src_top, int src_width, int src_height,
                           int alpha,
                           id<MTLRenderPipelineState> pipeline)
{
    // Calc the half size of the window.
    float hw = (float)conf_window_width / 2.0f;
    float hh = (float)conf_window_height / 2.0f;

    // Get the texture size.
    float tw = (float)src_image->width;
    float th = (float)src_image->height;

    // The vertex shader input
    float vsIn[24];

    // Set the left top vertex.
    vsIn[0] = ((float)dst_left - hw) / hw;   // X (-1.0 to 1.0, left to right)
    vsIn[1] = -((float)dst_top - hh) / hh;   // Y (-1.0 to 1.0, bottom to top)
    vsIn[2] = (float)src_left / tw;          // U (0.0 to 1.0, left to right)
    vsIn[3] = (float)src_top / th;           // V (0.0 to 1.0, top to bottom)
    vsIn[4] = (float)alpha / 255.0f;         // Alpha (0.0 to 1.0)
    vsIn[5] = 0;                             // Padding for a 64-bit boundary

    // Set the right top vertex.
    vsIn[6] = ((float)dst_left + (float)dst_width - hw) / hw;    // X (-1.0 to 1.0, left to right)
    vsIn[7] = -((float)dst_top - hh) / hh;                   // Y (-1.0 to 1.0, bottom to top)
    vsIn[8] = (float)(src_left + src_width) / tw;                // U (0.0 to 1.0, left to right)
    vsIn[9] = (float)(src_top) / th;                         // V (0.0 to 1.0, top to bottom)
    vsIn[10] = (float)alpha / 255.0f;                        // Alpha (0.0 to 1.0)
    vsIn[11] = 0;                                            // Padding for a 64-bit boundary

    // Set the left bottom vertex.
    vsIn[12] = ((float)dst_left - hw) / hw;                  // X (-1.0 to 1.0, left to right)
    vsIn[13] = -((float)dst_top + (float)dst_height - hh) / hh;  // Y (-1.0 to 1.0, bottom to top)
    vsIn[14] = (float)src_left / tw;                         // U (0.0 to 1.0, left to right)
    vsIn[15] = (float)(src_top + src_height) / th;               // V (0.0 to 1.0, top to bottom)
    vsIn[16] = (float)alpha / 255.0f;                        // Alpha (0.0 to 1.0)
    vsIn[17] = 0;                                            // Padding for a 64-bit boundary

    // Set the right bottom vertex.
    vsIn[18] = ((float)dst_left + (float)dst_width - hw) / hw;   // X (-1.0 to 1.0, left to right)
    vsIn[19] = -((float)dst_top + (float)dst_height - hh) / hh;  // Y (-1.0 to 1.0, bottom to top)
    vsIn[20] = (float)(src_left + src_width) / tw;               // U (0.0 to 1.0, left to right)
    vsIn[21] = (float)(src_top + src_height) / th;               // V (0.0 to 1.0, top to bottom)
    vsIn[22] = (float)alpha / 255.0f;                        // Alpha (0.0 to 1.0)
    vsIn[23] = 0;                                            // Padding for a 64-bit boundary

    // Draw two triangles.
    if (theRenderEncoder == nil) {
        framePass.colorAttachments[0].loadAction = MTLLoadActionClear;
        framePass.colorAttachments[0].storeAction = MTLStoreActionStore;
        framePass.colorAttachments[0].clearColor = conf_window_white ?
            MTLClearColorMake(1.0, 1.0, 1.0, 1.0) :
            MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
        theRenderEncoder = [theCommandBuffer renderCommandEncoderWithDescriptor:framePass];
        theRenderEncoder.label = @"MyRenderEncoder";

        MTLViewport viewport;
        viewport.originX = [theViewController screenOffset].x;
        viewport.originY = [theViewController screenOffset].y;
        viewport.width = conf_window_width;
        viewport.height = conf_window_height;
        viewport.zfar = 1;
        viewport.znear = 0;
        [theRenderEncoder setViewport:viewport];
    }
    [theRenderEncoder setRenderPipelineState:pipeline];
    if (!src_image->texture) notify_image_update(src_image);
    id<MTLTexture> tex1 = (__bridge id<MTLTexture> _Nullable)(src_image->texture);
    id<MTLTexture> tex2 = rule_image != NULL ? (__bridge id<MTLTexture> _Nullable)(rule_image->texture) : nil;
    [theRenderEncoder setVertexBytes:vsIn length:sizeof(vsIn) atIndex:GameVertexInputIndexVertices];
    [theRenderEncoder setFragmentTexture:tex1 atIndex:GameTextureIndexColor];
    if (tex2 != nil)
        [theRenderEncoder setFragmentTexture:tex2 atIndex:GameTextureIndexRule];
    [theRenderEncoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
}

//
// Renders an image to the screen with the "normal" shader pipeline.
//
void render_image_3d_normal(float x1, float y1, float x2, float y2, float x3, float y3, float x4, float y4, struct image *src_image, int src_left, int src_top, int src_width, int src_height, int alpha)
{
    if (s2_surface) {
        s2_quad(S2_NORMAL, x1,y1,x2,y2,x3,y3,x4,y4,src_image,src_left,src_top,src_width,src_height,alpha);
        return;
    }
    drawPrimitives3D(x1, y1, x2, y2, x3, y3, x4, y4, src_image, NULL, src_left, src_top, src_width, src_height, alpha, theNormalPipelineState);
}

//
// Renders an image to the screen with the "normal" shader pipeline.
//
void render_image_3d_add(float x1, float y1, float x2, float y2, float x3, float y3, float x4, float y4, struct image *src_image, int src_left, int src_top, int src_width, int src_height, int alpha)
{
    if (s2_surface) {
        s2_quad(S2_ADD, x1,y1,x2,y2,x3,y3,x4,y4,src_image,src_left,src_top,src_width,src_height,alpha);
        return;
    }
    drawPrimitives3D(x1, y1, x2, y2, x3, y3, x4, y4, src_image, NULL, src_left, src_top, src_width, src_height, alpha, theAddPipelineState);
}

//
// Draw a rectangle with a specified pipeline.
//
static void drawPrimitives3D(float x1, float y1,
                             float x2, float y2,
                             float x3, float y3,
                             float x4, float y4,
                             struct image *src_image,
                             struct image *rule_image,
                             int src_left, int src_top, int src_width, int src_height,
                             int alpha,
                             id<MTLRenderPipelineState> pipeline)
{
    // Calc the half size of the window.
    float hw = (float)conf_window_width / 2.0f;
    float hh = (float)conf_window_height / 2.0f;

    // Get the texture size.
    float tw = (float)src_image->width;
    float th = (float)src_image->height;

    // The vertex shader input
    float vsIn[24];

    // Set the left top vertex.
    vsIn[0] = ((float)x1 - hw) / hw;        // X (-1.0 to 1.0, left to right)
    vsIn[1] = -((float)y1 - hh) / hh;       // Y (-1.0 to 1.0, bottom to top)
    vsIn[2] = (float)src_left / tw;         // U (0.0 to 1.0, left to right)
    vsIn[3] = (float)src_top / th;          // V (0.0 to 1.0, top to bottom)
    vsIn[4] = (float)alpha / 255.0f;        // Alpha (0.0 to 1.0)
    vsIn[5] = 0;                            // Padding for a 64-bit boundary

    // Set the right top vertex.
    vsIn[6] = ((float)x2 - hw) / hw;               // X (-1.0 to 1.0, left to right)
    vsIn[7] = -((float)y2 - hh) / hh;              // Y (-1.0 to 1.0, bottom to top)
    vsIn[8] = (float)(src_left + src_width) / tw;  // U (0.0 to 1.0, left to right)
    vsIn[9] = (float)(src_top) / th;               // V (0.0 to 1.0, top to bottom)
    vsIn[10] = (float)alpha / 255.0f;              // Alpha (0.0 to 1.0)
    vsIn[11] = 0;                                  // Padding for a 64-bit boundary

    // Set the left bottom vertex.
    vsIn[12] = ((float)x3 - hw) / hw;               // X (-1.0 to 1.0, left to right)
    vsIn[13] = -((float)y3 - hh) / hh;              // Y (-1.0 to 1.0, bottom to top)
    vsIn[14] = (float)src_left / tw;                // U (0.0 to 1.0, left to right)
    vsIn[15] = (float)(src_top + src_height) / th;  // V (0.0 to 1.0, top to bottom)
    vsIn[16] = (float)alpha / 255.0f;               // Alpha (0.0 to 1.0)
    vsIn[17] = 0;                                   // Padding for a 64-bit boundary

    // Set the right bottom vertex.
    vsIn[18] = ((float)x4 - hw) / hw;               // X (-1.0 to 1.0, left to right)
    vsIn[19] = -((float)y4 - hh) / hh;              // Y (-1.0 to 1.0, bottom to top)
    vsIn[20] = (float)(src_left + src_width) / tw;  // U (0.0 to 1.0, left to right)
    vsIn[21] = (float)(src_top + src_height) / th;  // V (0.0 to 1.0, top to bottom)
    vsIn[22] = (float)alpha / 255.0f;               // Alpha (0.0 to 1.0)
    vsIn[23] = 0;                                   // Padding for a 64-bit boundary

    // Draw two triangles.
    if (theRenderEncoder == nil) {
        framePass.colorAttachments[0].loadAction = MTLLoadActionClear;
        framePass.colorAttachments[0].storeAction = MTLStoreActionStore;
        framePass.colorAttachments[0].clearColor = conf_window_white ?
            MTLClearColorMake(1.0, 1.0, 1.0, 1.0) :
            MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
        theRenderEncoder = [theCommandBuffer renderCommandEncoderWithDescriptor:framePass];
        theRenderEncoder.label = @"MyRenderEncoder";

        MTLViewport viewport;
        viewport.originX = [theViewController screenOffset].x;
        viewport.originY = [theViewController screenOffset].y;
        viewport.width = conf_window_width;
        viewport.height = conf_window_height;
        viewport.zfar = 1;
        viewport.znear = 0;
        [theRenderEncoder setViewport:viewport];
    }
    [theRenderEncoder setRenderPipelineState:pipeline];
    if (!src_image->texture) notify_image_update(src_image);
    id<MTLTexture> tex1 = (__bridge id<MTLTexture> _Nullable)(src_image->texture);
    id<MTLTexture> tex2 = rule_image != NULL ? (__bridge id<MTLTexture> _Nullable)(rule_image->texture) : nil;
    [theRenderEncoder setVertexBytes:vsIn length:sizeof(vsIn) atIndex:GameVertexInputIndexVertices];
    [theRenderEncoder setFragmentTexture:tex1 atIndex:GameTextureIndexColor];
    if (tex2 != nil)
        [theRenderEncoder setFragmentTexture:tex2 atIndex:GameTextureIndexRule];
    [theRenderEncoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
}

//
// タイマをリセットする
//
void reset_lap_timer(uint64_t *origin)
{
    struct timeval tv;

    gettimeofday(&tv, NULL);
    *origin = (uint64_t)(tv.tv_sec * 1000 + tv.tv_usec / 1000);
}

//
// タイマのラップをミリ秒単位で取得する
//
uint64_t get_lap_timer_millisec(uint64_t *origin)
{
    struct timeval tv;
    uint64_t now;

    gettimeofday(&tv, NULL);
    now = (uint64_t)(tv.tv_sec * 1000 + tv.tv_usec / 1000);
    if (now < *origin) {
        reset_lap_timer(origin);
        return 0;
    }
    return (int)(now - *origin);
}

//
// 終了ダイアログを表示する
//
bool exit_dialog(void)
{
    return true;
}

//
// タイトルに戻るダイアログを表示する
//
bool title_dialog(void)
{
    return true;
}

//
// 削除ダイアログを表示する
//
bool delete_dialog(void)
{
    return true;
}

//
// 上書きダイアログを表示する
//
bool overwrite_dialog(void)
{
    return true;
}

//
// 初期設定ダイアログを表示する
//
bool default_dialog(void)
{
    return true;
}

//
// ビデオを再生する
//
bool play_video(const char *fname, bool is_skippable)
{
    // パスを生成する
    char *cpath = make_valid_path(MOV_DIR, fname);
    if (!cpath) return false;
    NSString *path = [[NSString alloc] initWithUTF8String:cpath];
    free(cpath);
    if (!path) return false;

    // ビデオを再生する
    [theViewController playVideoWithPath:path skippable:is_skippable ? YES : NO];

    return true;
}

//
// ビデオを停止する
//
void stop_video(void)
{
    [theViewController stopVideo];
}

//
// ビデオが再生中か調べる
//
bool is_video_playing(void)
{
    return [theViewController isVideoPlaying] ? true : false;
}

//
// ウィンドウタイトルを更新する
//
void update_window_title(void)
{
    NSString *title = [NSString stringWithUTF8String:conf_window_title];
    const char *chapter = get_chapter_name();
    if (!conf_window_title_chapter_disable && strcmp(chapter, "") != 0)
        title = [NSString stringWithFormat:@"%@%@%@", title, (conf_window_title_separator ? [NSString stringWithUTF8String:conf_window_title_separator] : @" · "), [NSString stringWithUTF8String:chapter]];
    [theViewController setTitle:title];
}

//
// フルスクリーンモードがサポートされるか調べる
//
bool is_full_screen_supported(void)
{
    return true;
}

//
// フルスクリーンモードであるか調べる
//
bool is_full_screen_mode(void)
{
    return [theViewController isFullScreen];
}

//
// フルスクリーンモードを開始する
//
void enter_full_screen_mode(void)
{
    [theViewController enterFullScreen];
}

//
// フルスクリーンモードを終了する
//
void leave_full_screen_mode(void)
{
    [theViewController leaveFullScreen];
}

//
// システムのロケールを取得する
//
const char *get_system_locale(void)
{
    NSString *language = [[NSLocale preferredLanguages] objectAtIndex:0];
    if ([language hasPrefix:@"ja"])
        return "ja";
    if ([language hasPrefix:@"en"])
        return "en";
    if ([language hasPrefix:@"fr"])
        return "fr";
    if ([language hasPrefix:@"de"])
        return "de";
    if ([language hasPrefix:@"es"])
        return "es";
    if ([language hasPrefix:@"it"])
        return "it";
    if ([language hasPrefix:@"el"])
        return "el";
    if ([language hasPrefix:@"ru"])
        return "ru";
    if ([language hasPrefix:@"zh-Hans"])
        return "zh";
    if ([language hasPrefix:@"zh-Hant"])
        return "tw";
    return "other";
}

void speak_text(const char *text)
{
    // TODO: Use NSSpeechSynthesizer
}
