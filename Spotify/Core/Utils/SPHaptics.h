//
//  SPHaptics.h
//  Spotify
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SPHaptics : NSObject

@property (class, nonatomic, assign, getter=isEnabled) BOOL enabled;

+ (void)light;
+ (void)medium;
+ (void)selection;

/// 预热线性马达引擎（开始拨动调频拨盘时调用，消除首次触发延迟）
+ (void)prepareDialHaptics;

/// 调频标尺瞬态刻度反馈：支持按滑动速度与刻度等级控制强度 (0.05~1.0) 与锐度 (0.0~1.0)
+ (void)dialTickWithIntensity:(CGFloat)intensity sharpness:(CGFloat)sharpness;

/// 指针滑过电台频点时的磁性卡槽触感（温润顿挫，盲操也能感知电台位置）
+ (void)dialStationPass;

/// 拨盘惯性减速并自动吸附停靠到目标频段时的双段锁定共振触感
+ (void)dialStationLock;

/// 拨盘滑到频段两端的柔缓冲碰壁反馈
+ (void)dialBoundaryBump;

@end

NS_ASSUME_NONNULL_END
