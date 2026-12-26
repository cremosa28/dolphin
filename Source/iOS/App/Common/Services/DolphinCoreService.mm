// Copyright 2022 DolphiniOS Project
// SPDX-License-Identifier: GPL-2.0-or-later

#import "DolphinCoreService.h"

#import "Core/Config/UISettings.h"
#import "Core/Config/MainSettings.h"
#import "Core/Config/GraphicsSettings.h"
#import "Core/Core.h"
#import "Core/DolphinAnalytics.h"
#import "Core/HW/GCPad.h"
#import "Core/HW/Wiimote.h"
#import "Core/System.h"
#import "Core/Slippi/SlippiIOSDiagnostics.h"
#import "VideoCommon/PerformanceMetrics.h"
#import "Common/Logging/LogManager.h"

#import "Common/FileUtil.h"
#import "Common/MsgHandler.h"

#import "InputCommon/ControllerInterface/ControllerInterface.h"
#import "InputCommon/InputConfig.h"

#import "UICommon/UICommon.h"

#import "DolphiniOS-Swift.h"
#import "EmulationCoordinator.h"
#import "FastmemManager.h"
#import "FoundationStringUtil.h"
#import "HostQueue.h"
#import "LocalizationUtil.h"
#import "MsgAlertManager.h"

// Sample on the UI run loop; write the CSV on a serial utility queue.
// No account details, addresses, controller inputs or game content are recorded.
// Main-thread buffer; file operations are serialized on a utility queue.
// Flush on export/background and every five samples instead of opening the file every second.
static NSMutableString* s_diagnosticRows;
static NSString* s_diagnosticPath;
static dispatch_queue_t s_diagnosticWriter;
static NSUInteger s_diagnosticRowCount;

static void FlushSlippiRows(bool wait)
{
  if (s_diagnosticWriter == nil)
    return;
  if (s_diagnosticRows.length != 0)
  {
    NSData* data = [s_diagnosticRows dataUsingEncoding:NSUTF8StringEncoding];
    NSString* path = s_diagnosticPath;
    [s_diagnosticRows setString:@""];
    s_diagnosticRowCount = 0;
    dispatch_async(s_diagnosticWriter, ^{
      NSFileHandle* handle = [NSFileHandle fileHandleForWritingAtPath:path];
      if (!handle) return;
      @try {
        [handle seekToEndOfFile];
        [handle writeData:data];
      } @catch (NSException* exception) {
        NSLog(@"Slippi diagnostic write failed: %@", exception.name);
      } @finally {
        [handle closeFile];
      }
    });
  }
  if (wait)
    dispatch_sync(s_diagnosticWriter, ^{});
}

static NSTimer* StartSlippiDiagnostics()
{
  NSString* directory = [[UserFolderUtil getUserFolder] stringByAppendingPathComponent:@"Diagnostics"];
  NSFileManager* fm = [NSFileManager defaultManager];
  if (![fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nullptr])
    return nil;

  NSString* name = [NSString stringWithFormat:@"session-%.0f-%@.csv",
                   NSDate.date.timeIntervalSince1970, [[NSUUID UUID] UUIDString]];
  NSString* path = [directory stringByAppendingPathComponent:name];
  NSData* header = [@"unix_ms,interval_s,fps,vps,emulation_speed_percent,thermal_state,online,ping_ms,online_frame,match_number,stall_polls,rollback_loads,missing_savestates,max_frame_gap_ms,frames_over_25ms,frames_over_50ms,ping_peak_ms,battery_percent,battery_state,economy_profile,startup_stall_polls,drawable_wait_max_ms,drawable_wait_over_8ms,drawable_unavailable,precompile_requested,metal_pacing_requested\n"
                    dataUsingEncoding:NSUTF8StringEncoding];
  if (![header writeToFile:path options:NSDataWritingAtomic error:nullptr])
    return nil;

  s_diagnosticWriter = dispatch_queue_create("org.slippi.ios.diagnostics",
      dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
  s_diagnosticPath = path;
  s_diagnosticRows = [NSMutableString string];
  s_diagnosticRowCount = 0;
  UIDevice.currentDevice.batteryMonitoringEnabled = YES;
  __block std::uint64_t previous_time = 0;
  __block std::uint64_t previous_frames = 0, previous_vblanks = 0;
  __block std::uint64_t previous_stalls = 0, previous_rollbacks = 0, previous_missing = 0;
  __block std::uint64_t previous_slow = 0, previous_very_slow = 0;
  __block std::uint64_t previous_startup = 0, previous_waits = 0, previous_unavailable = 0;
  NSTimer* timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer* unused) {
    using namespace SlippiIOSDiagnostics;
    const auto now = NowUs();
    const auto frames = rendered_frames.load(std::memory_order_relaxed);
    const auto blanks = vblanks.load(std::memory_order_relaxed);
    const auto stallCount = stalls.load(std::memory_order_relaxed);
    const auto rollbackCount = rollback_loads.load(std::memory_order_relaxed);
    const auto missingCount = missing_states.load(std::memory_order_relaxed);
    const auto slow = frame_gaps_over_25ms.load(std::memory_order_relaxed);
    const auto verySlow = frame_gaps_over_50ms.load(std::memory_order_relaxed);
    const auto maxGap = frame_gap_max_us.exchange(0, std::memory_order_relaxed);
    const auto peakPing = ping_peak_us.exchange(0, std::memory_order_relaxed);
    const auto startup = startup_stall_polls.load(std::memory_order_relaxed);
    const auto drawableMax = drawable_wait_max_us.exchange(0, std::memory_order_relaxed);
    const auto waits = drawable_wait_over_8ms.load(std::memory_order_relaxed);
    const auto unavailable = drawable_unavailable.load(std::memory_order_relaxed);
    const bool running = Core::GetState(Core::System::GetInstance()) == Core::State::Running;
    if (!running)
      FlushSlippiRows(false);
    if (running && previous_time != 0 && now > previous_time && now - previous_time < 5000000)
    {
      const double seconds = (now - previous_time) / 1000000.0;
      const auto lastOnline = last_online_us.load(std::memory_order_acquire);
      const bool online = lastOnline != 0 && now >= lastOnline && now - lastOnline < 2000000;
      NSString* ping = online ? [NSString stringWithFormat:@"%.2f", ping_us.load(std::memory_order_relaxed) / 1000.0] : @"";
      NSString* frame = online ? [NSString stringWithFormat:@"%d", online_frame.load(std::memory_order_relaxed)] : @"";
      NSString* match = online ? [NSString stringWithFormat:@"%llu", (unsigned long long)match_number.load(std::memory_order_relaxed)] : @"";
      const auto thermal = NSProcessInfo.processInfo.thermalState;
      NSString* peak = online && peakPing > 0 ? [NSString stringWithFormat:@"%.2f", peakPing / 1000.0] : @"";
      const auto battery = UIDevice.currentDevice.batteryLevel;
      NSString* batteryPercent = battery >= 0 ? [NSString stringWithFormat:@"%.1f", battery * 100.0] : @"";
      NSNumber* economy = [[NSUserDefaults standardUserDefaults] objectForKey:@"SlippiEconomyProfile"];
      NSNumber* precompile = [[NSUserDefaults standardUserDefaults] objectForKey:@"SlippiPrecompileShaders"];
      const bool economyEnabled = !economy || economy.boolValue;
      const bool precompileRequested = economyEnabled && (!precompile || precompile.boolValue);
      const bool pacingRequested = economyEnabled && [[NSUserDefaults standardUserDefaults] boolForKey:@"SlippiMetalPacing"];
      NSString* row = [NSString stringWithFormat:@"%.0f,%.3f,%.2f,%.2f,%.2f,%ld,%d,%@,%@,%@,%llu,%llu,%llu,%.3f,%llu,%llu,%@,%@,%ld,%d,%llu,%.3f,%llu,%llu,%d,%d\n",
                       NSDate.date.timeIntervalSince1970 * 1000.0, seconds,
                       (frames - previous_frames) / seconds, (blanks - previous_vblanks) / seconds,
                       g_perf_metrics.GetSpeed() * 100.0, (long)thermal, (int)online, ping, frame, match,
                       (unsigned long long)(stallCount - previous_stalls),
                       (unsigned long long)(rollbackCount - previous_rollbacks),
                       (unsigned long long)(missingCount - previous_missing),
                       maxGap / 1000.0,
                       (unsigned long long)(slow - previous_slow),
                       (unsigned long long)(verySlow - previous_very_slow),
                       peak, batteryPercent, (long)UIDevice.currentDevice.batteryState,
                       (int)economyEnabled,
                       (unsigned long long)(startup - previous_startup), drawableMax / 1000.0,
                       (unsigned long long)(waits - previous_waits),
                       (unsigned long long)(unavailable - previous_unavailable),
                       (int)precompileRequested, (int)pacingRequested];
      [s_diagnosticRows appendString:row];
      if (++s_diagnosticRowCount >= 5)
        FlushSlippiRows(false);
    }
    previous_time = running ? now : 0;
    previous_frames = frames;
    previous_vblanks = blanks;
    previous_stalls = stallCount;
    previous_rollbacks = rollbackCount;
    previous_missing = missingCount;
    previous_slow = slow;
    previous_very_slow = verySlow;
    previous_startup = startup;
    previous_waits = waits;
    previous_unavailable = unavailable;
  }];
  [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
  return timer;
}

@implementation DolphinCoreService {
  NSTimer* _diagnosticsTimer;
}

+ (void)flushSlippiDiagnostics {
  FlushSlippiRows(true);
}

- (BOOL)application:(UIApplication*)application didFinishLaunchingWithOptions:(NSDictionary<UIApplicationLaunchOptionsKey,id>*)launchOptions {
  Core::DeclareAsHostThread();
  
  UICommon::SetUserDirectory(FoundationToCppString([UserFolderUtil getUserFolder]));
  UICommon::CreateDirectories();
  // Slippi configuration stays in the app's local user directory.
  File::CreateFullPath(File::GetUserPath(D_SLIPPI_IDX));

#ifdef DEBUG
  NSURL* loggerIniPath = [[NSBundle mainBundle] URLForResource:@"Logger" withExtension:@"ini"];
  std::string loggerIniCppPath = FoundationToCppString([loggerIniPath path]);
  std::string destPath = File::GetUserPath(F_LOGGERCONFIG_IDX);
  
  File::Delete(File::GetUserPath(F_LOGGERCONFIG_IDX));
  File::Copy(loggerIniCppPath, File::GetUserPath(F_LOGGERCONFIG_IDX));
#endif
  
  UICommon::Init();

  // Replay path follows the current sandbox, including after app updates.
  NSString* replayFolder = [[UserFolderUtil getUserFolder] stringByAppendingPathComponent:@"Slippi/Replays"];
  if ([[NSFileManager defaultManager] createDirectoryAtPath:replayFolder withIntermediateDirectories:YES
                                                attributes:nil error:nullptr]) {
    Config::SetBase(Config::SLIPPI_REPLAY_DIR, FoundationToCppString(replayFolder));
    Config::SetBase(Config::SLIPPI_SAVE_REPLAYS, true);
  }
  // Restrict default engine logging to warnings/errors; verbose logs can affect timing.
  auto* logger = Common::Log::LogManager::GetInstance();
  if (logger) {
    logger->EnableListener(Common::Log::LogListener::FILE_LISTENER, true);
    logger->SetLogLevel(Common::Log::LogLevel::LWARNING);
    logger->SetEnable(Common::Log::LogType::CORE, true);
    logger->SetEnable(Common::Log::LogType::VIDEO, true);
    logger->SetEnable(Common::Log::LogType::SLIPPI_ONLINE, true);
  }
  _diagnosticsTimer = StartSlippiDiagnostics();
  
  [[MsgAlertManager shared] registerHandler];
  
  Common::RegisterStringTranslator([](const char* text) {
    return FoundationToCppString(DOLCoreLocalizedString(CToFoundationString(text)));
  });
  
  Config::SetBase(Config::MAIN_USE_GAME_COVERS, true);
  
  const bool fastmemAvailable = [FastmemManager shared].fastmemAvailable;
  Config::SetBase(Config::MAIN_FASTMEM, fastmemAvailable);
  Config::SetBase(Config::MAIN_FASTMEM_ARENA, fastmemAvailable);
  
  WindowSystemInfo wsi;
  wsi.type = WindowSystemType::iOS;
  
  UICommon::InitControllers(wsi);
  
  // This technically doesn't send any reports since we disabled analytics...
  // However, it initializes DolphinAnalytics, which we need to do before starting any Wii games.
  DolphinAnalytics::Instance().ReportDolphinStart("ios");

  return YES;
}

- (void)applicationDidBecomeActive:(UIApplication*)application {
  DOLHostQueueRunSync(^{
    auto& system = Core::System::GetInstance();
    
    if (Core::IsRunning(system) && ![EmulationCoordinator shared].userRequestedPause) {
      Core::SetState(system, Core::State::Running);
    }
  });
}

- (void)applicationWillResignActive:(UIApplication*)application {
  FlushSlippiRows(true);
  DOLHostQueueRunSync(^{
    auto& system = Core::System::GetInstance();
    
    if (Core::IsRunning(system) && ![EmulationCoordinator shared].userRequestedPause) {
      Core::SetState(system, Core::State::Paused);
    }
    
    // Write out the configuration in case we don't get a chance later
    Config::Save();
  });
}

- (void)applicationWillTerminate:(UIApplication*)application {
  [_diagnosticsTimer invalidate];
  FlushSlippiRows(true);
  DOLHostQueueRunSync(^{
    auto& system = Core::System::GetInstance();
    
    if (Core::IsRunning(system)) {
      Core::Stop(Core::System::GetInstance());
      
      // Spin while Core stops
      while (Core::GetState(Core::System::GetInstance()) != Core::State::Uninitialized) {}
    }
    
    Config::Save();
    
    Core::Shutdown(system);
    
    UICommon::ShutdownControllers();
    UICommon::Shutdown();
  });
}

@end
