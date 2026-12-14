//
//  SPAudioRouteHelper.h
//  Spotify
//
//  真实音频输出路由检测与系统 AirPlay / 蓝牙音频输出选择器封装。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SPAudioRouteHelper : NSObject

/// 返回当前真实音频输出设备名称（如 AirPods Pro、有线耳机、本机扬声器等）
+ (NSString *)currentOutputName;

/// 返回匹配当前输出设备类型的 SF Symbol 名称
+ (NSString *)currentOutputSymbolName;

/// 是否已连接外部音频设备（蓝牙耳机/有线耳机/AirPlay/车载等）
+ (BOOL)isExternalOutputConnected;

/// 触发 iOS 原生 AVRoutePickerView 弹出系统音频输出切换面板
+ (void)presentSystemRoutePickerFromView:(UIView *)anchorView;

@end

NS_ASSUME_NONNULL_END
