//
//  SPHaptics.m
//  Spotify
//

#import "SPHaptics.h"
#import <CoreHaptics/CoreHaptics.h>

static NSString * const SPHapticsEnabledDefaultsKey = @"sp_haptics_enabled_v1";
static BOOL sHapticsInitialized = NO;
static BOOL sHapticsEnabled = YES;

@interface SPCoreHapticsDriver : NSObject
@property (nonatomic, assign) BOOL supportsHardwareHaptics;
@property (nonatomic, strong, nullable) CHHapticEngine *engine;
@property (nonatomic, assign) BOOL engineRunning;
@property (nonatomic, assign) CFAbsoluteTime lastTickTimestamp;
@property (nonatomic, assign) CFAbsoluteTime lastStationPassTimestamp;
@property (nonatomic, assign) CFAbsoluteTime lastBoundaryTimestamp;

@property (nonatomic, strong) UIImpactFeedbackGenerator *lightGen;
@property (nonatomic, strong) UIImpactFeedbackGenerator *mediumGen;
@property (nonatomic, strong) UIImpactFeedbackGenerator *rigidGen;
@property (nonatomic, strong) UIImpactFeedbackGenerator *softGen;
@property (nonatomic, strong) UISelectionFeedbackGenerator *selectionGen;
@end

@implementation SPCoreHapticsDriver

+ (instancetype)shared {
    static SPCoreHapticsDriver *driver;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        driver = [SPCoreHapticsDriver new];
    });
    return driver;
}

- (instancetype)init {
    if (self = [super init]) {
        _supportsHardwareHaptics = [CHHapticEngine capabilitiesForHardware].supportsHaptics;
        _lightGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        _mediumGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        _rigidGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
        _softGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft];
        _selectionGen = [UISelectionFeedbackGenerator new];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleDidEnterBackground)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)handleDidEnterBackground {
    self.engineRunning = NO;
}

- (BOOL)ensureEngineReady {
    if (!self.supportsHardwareHaptics) return NO;
    if (!self.engine) {
        NSError *err = nil;
        CHHapticEngine *engine = [[CHHapticEngine alloc] initAndReturnError:&err];
        if (err || !engine) return NO;
        // playsHapticsOnly = YES 保证线性马达绝不抢占或打断 AVPlayer 音乐播放会话
        engine.playsHapticsOnly = YES;
        engine.autoShutdownEnabled = YES;

        __weak typeof(self) weakSelf = self;
        engine.resetHandler = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.engineRunning = NO;
                NSError *restartErr = nil;
                [strongSelf.engine startAndReturnError:&restartErr];
                strongSelf.engineRunning = (restartErr == nil);
            });
        };
        engine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) {
            (void)reason;
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.engineRunning = NO;
            });
        };
        self.engine = engine;
    }

    if (!self.engineRunning) {
        NSError *startErr = nil;
        [self.engine startAndReturnError:&startErr];
        if (startErr) {
            self.engineRunning = NO;
            return NO;
        }
        self.engineRunning = YES;
    }
    return YES;
}

- (void)prepareDial {
    [self.rigidGen prepare];
    [self.softGen prepare];
    [self.selectionGen prepare];
    [self ensureEngineReady];
}

- (void)playTransientIntensity:(float)intensity sharpness:(float)sharpness fallback:(UIImpactFeedbackGenerator *)fallbackGen {
    float clampedI = MIN(MAX(intensity, 0.05f), 1.0f);
    float clampedS = MIN(MAX(sharpness, 0.0f), 1.0f);
    if ([self ensureEngineReady]) {
        CHHapticEventParameter *iParam = [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:clampedI];
        CHHapticEventParameter *sParam = [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness value:clampedS];
        CHHapticEvent *event = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
                                                             parameters:@[iParam, sParam]
                                                           relativeTime:0];
        NSError *err = nil;
        CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[event] parameters:@[] error:&err];
        if (!err && pattern) {
            id<CHHapticPatternPlayer> player = [self.engine createPlayerWithPattern:pattern error:&err];
            if (!err && player) {
                [player startAtTime:CHHapticTimeImmediate error:&err];
                if (!err) return;
            }
        }
        self.engineRunning = NO;
    }
    [fallbackGen impactOccurredWithIntensity:clampedI];
}

- (void)playStationLockPattern {
    if ([self ensureEngineReady]) {
        // 双段机械锁入反馈（参考 Mada 机械棘轮 + 阻尼回弹曲线）：
        // 0ms 清脆卡入 + 48ms 柔润余震落位
        CHHapticEvent *clickIn = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
                                                               parameters:@[
            [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:0.82f],
            [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness value:0.86f],
        ] relativeTime:0.0];
        CHHapticEvent *settle = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
                                                              parameters:@[
            [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:0.34f],
            [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness value:0.26f],
        ] relativeTime:0.048];
        NSError *err = nil;
        CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[clickIn, settle] parameters:@[] error:&err];
        if (!err && pattern) {
            id<CHHapticPatternPlayer> player = [self.engine createPlayerWithPattern:pattern error:&err];
            if (!err && player) {
                [player startAtTime:CHHapticTimeImmediate error:&err];
                if (!err) return;
            }
        }
        self.engineRunning = NO;
    }
    [self.rigidGen impactOccurredWithIntensity:0.80];
}

@end

@implementation SPHaptics

+ (void)ensureInitializedLocked {
    if (sHapticsInitialized) return;
    NSNumber *saved = [[NSUserDefaults standardUserDefaults] objectForKey:SPHapticsEnabledDefaultsKey];
    sHapticsEnabled = saved ? saved.boolValue : YES;
    sHapticsInitialized = YES;
}

+ (BOOL)isEnabled {
    @synchronized (self) {
        [self ensureInitializedLocked];
        return sHapticsEnabled;
    }
}

+ (void)setEnabled:(BOOL)enabled {
    @synchronized (self) {
        sHapticsEnabled = enabled;
        sHapticsInitialized = YES;
    }
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:SPHapticsEnabledDefaultsKey];
}

+ (void)runOnMain:(void (^)(SPCoreHapticsDriver *driver))block {
    if (!self.isEnabled || !block) return;
    if (NSThread.isMainThread) {
        block([SPCoreHapticsDriver shared]);
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.isEnabled) block([SPCoreHapticsDriver shared]);
        });
    }
}

+ (void)light {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        [d.lightGen impactOccurred];
    }];
}

+ (void)medium {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        [d.mediumGen impactOccurred];
    }];
}

+ (void)selection {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        [d.selectionGen selectionChanged];
    }];
}

+ (void)prepareDialHaptics {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        [d prepareDial];
    }];
}

+ (void)dialTickWithIntensity:(CGFloat)intensity sharpness:(CGFloat)sharpness {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        // 最小间隔 18ms，避免高速甩盘时马达过载发糊，保持每格清晰颗感
        if (now - d.lastTickTimestamp < 0.018) return;
        d.lastTickTimestamp = now;
        [d playTransientIntensity:(float)intensity sharpness:(float)sharpness fallback:d.rigidGen];
    }];
}

+ (void)dialStationPass {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (now - d.lastStationPassTimestamp < 0.055) return;
        d.lastStationPassTimestamp = now;
        d.lastTickTimestamp = now;
        // 略低锐度 + 中高强度：模拟指针滑过电台强信号磁吸卡槽的温润顿挫
        [d playTransientIntensity:0.70f sharpness:0.48f fallback:d.mediumGen];
    }];
}

+ (void)dialStationLock {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        d.lastTickTimestamp = CFAbsoluteTimeGetCurrent();
        [d playStationLockPattern];
    }];
}

+ (void)dialBoundaryBump {
    [self runOnMain:^(SPCoreHapticsDriver *d) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (now - d.lastBoundaryTimestamp < 0.14) return;
        d.lastBoundaryTimestamp = now;
        [d playTransientIntensity:0.55f sharpness:0.20f fallback:d.softGen];
    }];
}

@end
