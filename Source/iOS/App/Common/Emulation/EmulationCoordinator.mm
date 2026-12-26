// Copyright 2022 DolphiniOS Project
// SPDX-License-Identifier: GPL-2.0-or-later

#import "EmulationCoordinator.h"

#import <MetalKit/MetalKit.h>

#import "Common/MemoryUtil.h"
#import "Common/WindowSystemInfo.h"

#import "Core/Boot/Boot.h"
#import "Core/BootManager.h"
#import "Core/Config/GraphicsSettings.h"
#import "Core/Config/MainSettings.h"
#import "Core/Core.h"
#import "Core/PowerPC/PowerPC.h"
#import "Core/System.h"

#import "VideoCommon/Present.h"
#import "VideoCommon/VideoConfig.h"

#import "EmulationBootParameter.h"
#import "HostNotifications.h"
#import "HostQueue.h"
#import "JitManager.h"

@implementation EmulationCoordinator {
  MTKView* _mtkView;
  CAMetalLayer* _metalLayer;
  UIView* _mainDisplayView;
}

@synthesize userRequestedPause = _userRequestedPause;

+ (EmulationCoordinator*)shared {
  static EmulationCoordinator* sharedInstance = nil;
  static dispatch_once_t onceToken;

  dispatch_once(&onceToken, ^{
    sharedInstance = [[self alloc] init];
  });

  return sharedInstance;
}

- (id)init {
  if (self = [super init]) {
    _mtkView = [[MTKView alloc] init];
    _mtkView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // The Metal backend presents directly to CAMetalLayer. MTKView's own
    // display-link draw loop is redundant; it has no draw delegate.
    _mtkView.preferredFramesPerSecond = 60;
    _mtkView.paused = YES;
    
    _metalLayer = (CAMetalLayer*)_mtkView.layer;
    
    self.isExternalDisplayConnected = false;
  }
  
  return self;
}

- (void)setIsExternalDisplayConnected:(bool)connected {
  self->_isExternalDisplayConnected = connected;
  
  if (!_isExternalDisplayConnected) {
    [self requestDisplayOnSuperview:_mainDisplayView];
  }
}

- (void)registerMainDisplayView:(UIView*)mainView {
  _mainDisplayView = mainView;
  
  if (!self.isExternalDisplayConnected) {
    [self requestDisplayOnSuperview:mainView];
  }
}

- (void)registerExternalDisplayView:(UIView*)externalView {
  [self requestDisplayOnSuperview:externalView];
}

- (void)requestDisplayOnSuperview:(UIView*)superview {
  [_mtkView removeFromSuperview];
  
  [superview addSubview:_mtkView];
  [_mtkView setFrame:superview.bounds];
  
  if (g_presenter) {
    g_presenter->ResizeSurface();
  }
}

- (void)runEmulationWithBootParameter:(EmulationBootParameter*)bootParameter {
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    [self emulationLoopWithBootParameter:bootParameter];
  });
}

- (void)emulationLoopWithBootParameter:(EmulationBootParameter*)bootParameter {
  dispatch_sync(dispatch_get_main_queue(), ^{
    Core::UndeclareAsHostThread();
  });

  DOLHostQueueRunSync(^{
    __block WindowSystemInfo wsi;
    wsi.type = WindowSystemType::iOS;
    wsi.render_surface = (__bridge void*)self->_metalLayer;
    wsi.render_surface_scale = UIScreen.mainScreen.scale;
    
    auto& system = Core::System::GetInstance();
    
    if ([JitManager shared].acquiredJit)
    {
      if (@available(iOS 26, *))
      {
        Common::SetJitType([JitManager shared].deviceHasTxm ? Common::JitType::LuckTXM : Common::JitType::LuckNoTXM);
      }
      else
      {
        Common::SetJitType(Common::JitType::Legacy);
      }
      
      Config::SetBase(Config::GFX_VERTEX_LOADER_TYPE, VertexLoaderType::Native);
      
      Common::AllocateExecutableMemoryRegion();
    }
    else
    {
      Config::SetBase(Config::GFX_VERTEX_LOADER_TYPE, VertexLoaderType::Software);
    }
    
    // Reversible per-run graphics profile. Do not modify the stored settings,
    // simulation speed, rollback behavior, controller timing or aspect ratio.
    NSNumber* economy = [[NSUserDefaults standardUserDefaults] objectForKey:@"SlippiEconomyProfile"];
    if (!economy || economy.boolValue)
    {
      Config::ConfigChangeCallbackGuard guard;
      Config::SetCurrent(Config::GFX_EFB_SCALE, 1);
      Config::SetCurrent(Config::GFX_MSAA, static_cast<u32>(1));
      Config::SetCurrent(Config::GFX_SSAA, false);
      Config::SetCurrent(Config::GFX_ENHANCE_MAX_ANISOTROPY, AnisotropicFilteringMode::Force1x);
      Config::SetCurrent(Config::GFX_SHOW_GRAPHS, false);
      Config::SetCurrent(Config::GFX_SHADER_CACHE, true);
      NSNumber* precompile = [[NSUserDefaults standardUserDefaults] objectForKey:@"SlippiPrecompileShaders"];
      if (!precompile || precompile.boolValue)
      {
        // Prewarm existing shader cache outside gameplay, with bounded startup parallelism.
        Config::SetCurrent(Config::GFX_WAIT_FOR_SHADERS_BEFORE_STARTING, true);
        Config::SetCurrent(Config::GFX_SHADER_PRECOMPILER_THREADS, 2);
      }
      if ([[NSUserDefaults standardUserDefaults] boolForKey:@"SlippiMetalPacing"])
        Config::SetCurrent(Config::GFX_MTL_USE_PRESENT_DRAWABLE, TriState::On);
    }

    std::unique_ptr<BootParameters> boot = [bootParameter generateDolphinBootParameter];
    
    if (!BootManager::BootCore(system, std::move(boot), wsi)) {
      PanicAlertFmt("Failed to init core!");
    }
  });
  
  while (Core::GetState(Core::System::GetInstance()) == Core::State::Starting) {
    [NSThread sleepForTimeInterval:0.025];
  }
  
  [[NSNotificationCenter defaultCenter] postNotificationName:DOLEmulationDidStartNotification object:self userInfo:nil];
  
  while (Core::IsRunning(Core::System::GetInstance())) {
    [NSThread sleepForTimeInterval:0.025];
  }
  
  dispatch_sync(dispatch_get_main_queue(), ^{
    Core::DeclareAsHostThread();
  });
  
  [[NSNotificationCenter defaultCenter] postNotificationName:DOLEmulationDidEndNotification object:self userInfo:nil];
  
  _mainDisplayView = nil;
}

- (bool)userRequestedPause {
  return _userRequestedPause;
}

- (void)setUserRequestedPause:(bool)userRequestedPause {
  if (userRequestedPause == _userRequestedPause) {
    return;
  }
  
  DOLHostQueueRunSync(^{
    Core::SetState(Core::System::GetInstance(), userRequestedPause ? Core::State::Paused : Core::State::Running);
  });
  
  _userRequestedPause = userRequestedPause;
}

- (void)clearMetalLayer {
  id<CAMetalDrawable> drawable = [_metalLayer nextDrawable];
  
  if (drawable == nil) {
    return;
  }
  
  MTLRenderPassDescriptor* renderPass = [MTLRenderPassDescriptor renderPassDescriptor];
  renderPass.colorAttachments[0].texture = drawable.texture;
  renderPass.colorAttachments[0].loadAction = MTLLoadActionClear;
  renderPass.colorAttachments[0].storeAction = MTLStoreActionStore;
  renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
  
  id<MTLCommandQueue> commandQueue = [_mtkView.preferredDevice newCommandQueue];
  id<MTLCommandBuffer> commandBuffer = [commandQueue commandBuffer];
  
  id<MTLRenderCommandEncoder> commandEncoder = [commandBuffer renderCommandEncoderWithDescriptor:renderPass];
  commandEncoder.label = @"Clear";
  [commandEncoder endEncoding];
 
  [commandBuffer presentDrawable:drawable];
  [commandBuffer commit];
}

@end
