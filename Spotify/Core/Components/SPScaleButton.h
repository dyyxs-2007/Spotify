//
//  SPScaleButton.h
//  Spotify
//
//  具备 44×44 最小触控区、按下 0.96 缩放、光学居中微调与上下文图标切换动画的通用按钮。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 全局统一的 4 种按钮语义样式
typedef NS_ENUM(NSInteger, SPButtonStyle) {
    SPButtonStylePrimary = 0,   ///< 品牌绿实心（仅限主播放 / 关键主 CTA）
    SPButtonStyleSecondary,     ///< 主文字实心（深色白底黑字 / 浅色黑底白字）
    SPButtonStyleOutline,       ///< 透明底 + 1px 描边
    SPButtonStyleText,          ///< 纯文字无边框
};

@interface SPScaleButton : UIButton

/// 按全局 4 级按钮规范快速创建按钮
+ (instancetype)buttonWithStyle:(SPButtonStyle)style title:(nullable NSString *)title;
- (void)applyButtonStyle:(SPButtonStyle)style;

/// 禁用按下缩放动画（默认 NO）
@property (nonatomic, assign) BOOL isStatic;
/// 水平光学偏移（如播放三角形设为 +2.0 使其视觉居中）
@property (nonatomic, assign) CGFloat opticalHorizontalOffset;

/// 设置 SF Symbol；当 animated == YES 且图标名称变化时执行无回弹缩放渐显过渡
- (void)sp_setSymbol:(NSString *)symbolName
                size:(CGFloat)size
              weight:(UIImageSymbolWeight)weight
            animated:(BOOL)animated;

@end

/// 将垂直触控热区扩展至至少 44pt 的播放器进度条
@interface SPProgressSlider : UISlider
@end

NS_ASSUME_NONNULL_END
