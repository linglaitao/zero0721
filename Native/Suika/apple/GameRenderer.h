// -*- coding: utf-8; tab-width: 4; indent-tabs-mode: nil; -*-

/*
 * Suika2
 * Copyright (C) 2001-2023, Keiichi Tabata. All rights reserved.
 */

//
// GameRenderer: The Suika2 HAL for Apple macOS/iOS/iPadOS with Metal
//

@import MetalKit;

#import "GameViewControllerProtocol.h"

@interface GameRenderer : NSObject <MTKViewDelegate>
- (nonnull instancetype)initWithMetalKitView:(nonnull MTKView *)mtkView andController:(nonnull id<GameViewControllerProtocol>)controller;
- (void)mtkView:(nonnull MTKView *)view drawableSizeWillChange:(CGSize)size;

- (const void * _Nullable)frameBytes;
- (size_t)rowBytes;
@end

void S2ResetRenderer(id<GameViewControllerProtocol> _Nullable controller);
bool S2Finished(void);
int S2BlendedFrames(void);
