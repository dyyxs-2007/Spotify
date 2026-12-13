//
//  SPTheme.h
//  Spotify
//
//  设计 Token：颜色 / 字体 / 间距 / 动态深浅模式管理。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 深浅主题变化通知
extern NSNotificationName const SPThemeDidChangeNotification;

/// 页面左右边距
static const CGFloat SPMarginHorizontal = 16.0;
/// 迷你播放条高度
static const CGFloat SPMiniPlayerHeight = 56.0;

@interface SPTheme : NSObject

#pragma mark - Interface Style
@property (class, nonatomic, assign, readonly) UIUserInterfaceStyle interfaceStyle;
@property (class, nonatomic, assign, readonly) BOOL isDarkMode;
+ (void)applyInterfaceStyle:(UIUserInterfaceStyle)style animated:(BOOL)animated;
+ (UIStatusBarStyle)preferredStatusBarStyle;
+ (UITraitCollection *)resolvedTraitCollectionForView:(nullable UIView *)view;

#pragma mark - Dynamic Semantic Colors
@property (class, nonatomic, readonly) UIColor *backgroundColor;     ///< 主背景（Dark #121212 / Light #F5F6F8）
@property (class, nonatomic, readonly) UIColor *elevatedColor;       ///< 次级卡片（Dark #1B1B1E / Light #FFFFFF）
@property (class, nonatomic, readonly) UIColor *highlightColor;      ///< 高亮填充（Dark #28282D / Light #EAECEF）
@property (class, nonatomic, readonly) UIColor *pressedColor;        ///< 按压态（Dark #3A3A40 / Light #DCE0E6）
@property (class, nonatomic, readonly) UIColor *accentColor;         ///< 主题强调绿（克制用于音乐播放态：Dark #1ED760 / Light #15803D）
@property (class, nonatomic, readonly) UIColor *brandGreenColor;     ///< 恒定品牌绿 #1ED760（用于深色沉浸页）
@property (class, nonatomic, readonly) UIColor *socialVioletColor;   ///< 暮紫文本/徽标（与启动页一致：Dark #A78BFA / Light #7C3AED）
@property (class, nonatomic, readonly) UIColor *socialVioletFillColor; ///< 暮紫填充（按钮/气泡/控件：Dark #7C6CF6 / Light #6D5CE7）
@property (class, nonatomic, readonly) UIColor *socialBlueColor;     ///< 星海蓝（房间/在线/链接：Dark #38BDF8 / Light #0284C7）
@property (class, nonatomic, readonly) UIColor *socialAmberColor;    ///< 暖琥珀（忙碌/房主皇冠：Dark #F59E0B / Light #D97706）
@property (class, nonatomic, readonly) UIColor *twilightTopColor;    ///< 暮夜紫氛围顶色（Dark #271D46 / Light #ECE8FA）
@property (class, nonatomic, readonly) UIColor *oceanTopColor;       ///< 星海蓝氛围顶色（Dark #132B42 / Light #E4F2FC）
@property (class, nonatomic, readonly) UIColor *textPrimaryColor;    ///< 主文字
@property (class, nonatomic, readonly) UIColor *textSecondaryColor;  ///< 次级文字
@property (class, nonatomic, readonly) UIColor *textTertiaryColor;   ///< 弱提示文字
@property (class, nonatomic, readonly) UIColor *separatorColor;      ///< 分割线与描边
@property (class, nonatomic, readonly) UIColor *coverBorderColor;    ///< 封面 1px 中性描边
@property (class, nonatomic, readonly) UIColor *toastBackgroundColor;
@property (class, nonatomic, readonly) UIColor *toastTextColor;

#pragma mark - Fonts
+ (UIFont *)fontOfSize:(CGFloat)size weight:(UIFontWeight)weight;
/// 等宽数字（时间、进度、统计）
+ (UIFont *)monospacedDigitFontOfSize:(CGFloat)size weight:(UIFontWeight)weight;
@property (class, nonatomic, readonly) UIFont *largeTitleFont;   ///< 24 bold 页面大标题
@property (class, nonatomic, readonly) UIFont *sectionTitleFont; ///< 22 bold 分区标题
@property (class, nonatomic, readonly) UIFont *bodyFont;         ///< 16 regular
@property (class, nonatomic, readonly) UIFont *captionFont;      ///< 13 regular

#pragma mark - Helpers
/// 根据用户 ID / 用户名映射雅致的暮紫/靛蓝/星青头像底色（告别刺眼荧光绿）
+ (UIColor *)avatarColorForSeed:(nullable NSString *)seed;
/// 统一的 SF Symbol 图标
+ (UIImage *)symbol:(NSString *)name size:(CGFloat)size weight:(UIImageSymbolWeight)weight;

/// 安全配置 ActionSheet / ShareSheet 的 popoverPresentationController（防止 iPad / Catalyst 崩溃）
+ (void)configurePopoverForViewController:(UIViewController *)presentedVC
                               sourceView:(nullable UIView *)sourceView
                             presentingVC:(nullable UIViewController *)presentingVC;

@end

NS_ASSUME_NONNULL_END
