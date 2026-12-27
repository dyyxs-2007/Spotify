//
//  SPTheme.h
//  Spotify
//
//  设计 Token：颜色角色 / 8 级字号阶梯 / 5 级圆角 / 4pt 间距网格 / 3 档动效 / 动态深浅模式管理。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 深浅主题变化通知
extern NSNotificationName const SPThemeDidChangeNotification;

#pragma mark - Spacing Grid (4pt)
static const CGFloat SPSpaceXS  = 4.0;
static const CGFloat SPSpaceSM  = 8.0;
static const CGFloat SPSpaceMD  = 12.0;
static const CGFloat SPSpaceLG  = 16.0;
static const CGFloat SPSpaceXL  = 20.0;
static const CGFloat SPSpace2XL = 24.0;
static const CGFloat SPSpace3XL = 32.0;

/// 页面左右边距（统一 16pt）
static const CGFloat SPMarginHorizontal = 16.0;
/// 迷你播放条高度
static const CGFloat SPMiniPlayerHeight = 56.0;

#pragma mark - Corner Radius Scale (5 Tiers: XS / SM / MD / LG / Pill)
static const CGFloat SPRadiusXS = 6.0;   ///< 封面小图、小徽标
static const CGFloat SPRadiusSM = 10.0;  ///< 输入框、Tag、小卡片
static const CGFloat SPRadiusMD = 14.0;  ///< 主卡片、气泡、迷你播放器
static const CGFloat SPRadiusLG = 22.0;  ///< 弹窗、Bottom Sheet

#pragma mark - Motion Durations (3 Tiers)
static const NSTimeInterval SPMotionQuick    = 0.15; ///< 按压 / 高亮 / 微交互
static const NSTimeInterval SPMotionStandard = 0.25; ///< 展开 / 切换 / 状态过渡
static const NSTimeInterval SPMotionEmphasis = 0.40; ///< Sheet / 抽屉 / 封面氛围渐变

@interface SPTheme : NSObject

#pragma mark - Interface Style
@property (class, nonatomic, assign, readonly) UIUserInterfaceStyle interfaceStyle;
@property (class, nonatomic, assign, readonly) BOOL isDarkMode;
+ (void)applyInterfaceStyle:(UIUserInterfaceStyle)style animated:(BOOL)animated;
+ (UIStatusBarStyle)preferredStatusBarStyle;
+ (UITraitCollection *)resolvedTraitCollectionForView:(nullable UIView *)view;

#pragma mark - Dynamic Semantic Colors
@property (class, nonatomic, readonly) UIColor *backgroundColor;            ///< 主背景（Dark #121212 / Light #F5F6F8）
@property (class, nonatomic, readonly) UIColor *elevatedColor;              ///< 次级卡片（Dark #1B1B1E / Light #FFFFFF）
@property (class, nonatomic, readonly) UIColor *highlightColor;             ///< 高亮填充（Dark #28282D / Light #EAECEF）
@property (class, nonatomic, readonly) UIColor *pressedColor;               ///< 按压态（Dark #3A3A40 / Light #DCE0E6）
@property (class, nonatomic, readonly) UIColor *accentColor;                ///< 品牌强调绿（仅限播放/主CTA/播放态）
@property (class, nonatomic, readonly) UIColor *brandGreenColor;            ///< 恒定品牌绿 #1ED760（深色沉浸页）
@property (class, nonatomic, readonly) UIColor *selectedChipBackgroundColor;///< 选中态填充（Dark 白 / Light 曜石黑）
@property (class, nonatomic, readonly) UIColor *selectedChipTextColor;      ///< 选中态文字（Dark 黑 / Light 白）
@property (class, nonatomic, readonly) UIColor *onAccentColor;              ///< 强调色上的前景文字（Dark #0B0B0C / Light 白）
@property (class, nonatomic, readonly) UIColor *socialVioletColor;          ///< 暮紫文本/徽标（社交·人）
@property (class, nonatomic, readonly) UIColor *socialVioletFillColor;      ///< 暮紫填充（按钮/气泡/控件）
@property (class, nonatomic, readonly) UIColor *socialBlueColor;            ///< 松雾翡翠绿（房间/实时/在线/同听，与播放主绿同系区隔）
@property (class, nonatomic, readonly) UIColor *socialAmberColor;           ///< 暖琥珀（忙碌/暂离同步/房主皇冠）
@property (class, nonatomic, readonly) UIColor *dangerColor;                ///< 危险红（仅限破坏性操作）
@property (class, nonatomic, readonly) UIColor *dangerSoftColor;            ///< 错误提示红
@property (class, nonatomic, readonly) UIColor *successColor;               ///< 成功提示绿
@property (class, nonatomic, readonly) UIColor *twilightTopColor;           ///< 暮夜紫氛围顶色
@property (class, nonatomic, readonly) UIColor *oceanTopColor;              ///< 深松翡翠氛围顶色
@property (class, nonatomic, readonly) UIColor *chatBubbleSelfColor;        ///< 我方聊天气泡（私聊与房间统一暮紫）
@property (class, nonatomic, readonly) UIColor *chatBubbleSelfBorderColor;  ///< 我方聊天气泡微光描边
@property (class, nonatomic, readonly) UIColor *textPrimaryColor;           ///< 主文字
@property (class, nonatomic, readonly) UIColor *textSecondaryColor;         ///< 次级文字
@property (class, nonatomic, readonly) UIColor *textTertiaryColor;          ///< 弱提示文字
@property (class, nonatomic, readonly) UIColor *separatorColor;             ///< 分割线与描边
@property (class, nonatomic, readonly) UIColor *coverBorderColor;           ///< 封面 1px 纯白/纯黑中性描边
@property (class, nonatomic, readonly) UIColor *toastBackgroundColor;
@property (class, nonatomic, readonly) UIColor *toastTextColor;

#pragma mark - Immersive & Surface Tokens (Eliminating Hardcoded Hexes)
@property (class, nonatomic, readonly) UIColor *canvasDarkColor;            ///< 沉浸深色底 #0E0E10
@property (class, nonatomic, readonly) UIColor *surfaceDarkColor;           ///< 播放器深色底 #121214
@property (class, nonatomic, readonly) UIColor *surfaceVoidDarkColor;       ///< 预览极黑底 #09090B
@property (class, nonatomic, readonly) UIColor *surfaceCardDarkColor;       ///< 深色输入/卡片底 #222226
@property (class, nonatomic, readonly) UIColor *surfaceCardFocusedDarkColor;///< 深色聚焦态 #2A2A32
@property (class, nonatomic, readonly) UIColor *surfaceMediaDarkColor;      ///< 歌词/封面暗卡片 #23262E
@property (class, nonatomic, readonly) UIColor *onLightSurfaceColor;        ///< 白色搜索栏主文 #121212
@property (class, nonatomic, readonly) UIColor *mutedOnLightSurfaceColor;   ///< 白色搜索栏弱文 #535353
@property (class, nonatomic, readonly) UIColor *playerDefaultThemeColor;    ///< 播放器默认主色 #28282D
@property (class, nonatomic, readonly) UIColor *playerIdleTopColor;         ///< 空白播放页顶色 #1E222B
@property (class, nonatomic, readonly) UIColor *playerIdleMidColor;         ///< 空白播放页中色 #15171C
@property (class, nonatomic, readonly) UIColor *detailDefaultThemeColor;    ///< 详情页默认主色 #2A2A2E
@property (class, nonatomic, readonly) UIColor *homeAmbientVioletColor;     ///< 首页深苔氛围色 #1B2420
@property (class, nonatomic, readonly) UIColor *homeAmbientGreenColor;      ///< 统计深绿底色 #19231D
@property (class, nonatomic, readonly) UIColor *onboardingForestTopColor;   ///< 引导页森绿顶色 #143828
@property (class, nonatomic, readonly) UIColor *onboardingWarmTopColor;     ///< 引导页暖琥珀顶色 #2F2217
@property (class, nonatomic, readonly) UIColor *roomTabTrackColor;          ///< 房间 Tab 槽底色
@property (class, nonatomic, readonly) UIColor *roomTabIndicatorColor;      ///< 房间 Tab 滑块色
@property (class, nonatomic, readonly) UIColor *roomCardSurfaceColor;       ///< 房间/大厅卡片磨砂表面色
@property (class, nonatomic, readonly) UIColor *skeletonBaseColor;          ///< 骨架屏占位块底色

#pragma mark - Typography Scale (8 Discrete Tiers)
+ (UIFont *)fontOfSize:(CGFloat)size weight:(UIFontWeight)weight;
/// 等宽数字（时间、进度、统计）
+ (UIFont *)monospacedDigitFontOfSize:(CGFloat)size weight:(UIFontWeight)weight;

@property (class, nonatomic, readonly) UIFont *displayFont;      ///< 28 Bold   启动页 / 播放页歌名
@property (class, nonatomic, readonly) UIFont *title1Font;       ///< 22 Bold   页面大标题
@property (class, nonatomic, readonly) UIFont *title2Font;       ///< 18 Bold   分区标题 / 弹窗标题
@property (class, nonatomic, readonly) UIFont *headlineFont;     ///< 16 Semibold 列表主标题 / 按钮
@property (class, nonatomic, readonly) UIFont *bodyFont;         ///< 15 Regular 正文 / 聊天气泡
@property (class, nonatomic, readonly) UIFont *subheadFont;      ///< 13 Regular 列表副标题 / 歌手名
@property (class, nonatomic, readonly) UIFont *captionFont;      ///< 12 Medium  徽标 / 时间 / 说明
@property (class, nonatomic, readonly) UIFont *microFont;        ///< 11 Semibold 角标数字 / Tag

/// 兼容别名
@property (class, nonatomic, readonly) UIFont *largeTitleFont;   ///< = title1Font (22 Bold)
@property (class, nonatomic, readonly) UIFont *sectionTitleFont; ///< = title2Font (18 Bold)

#pragma mark - Motion Helpers (Respecting Reduce Motion)
+ (void)animateQuick:(void (^)(void))animations completion:(void (^ _Nullable)(BOOL finished))completion;
+ (void)animateStandard:(void (^)(void))animations completion:(void (^ _Nullable)(BOOL finished))completion;
+ (void)animateEmphasis:(void (^)(void))animations completion:(void (^ _Nullable)(BOOL finished))completion;

#pragma mark - Helpers
/// 根据用户 ID / 用户名映射低饱和雅致底色（告别刺眼荧光绿）
+ (UIColor *)avatarColorForSeed:(nullable NSString *)seed;
/// 氛围漫游主题调色板
+ (UIColor *)moodStationColorForIndex:(NSUInteger)index lightText:(BOOL)lightText;
/// 统一的 SF Symbol 图标
+ (UIImage *)symbol:(NSString *)name size:(CGFloat)size weight:(UIImageSymbolWeight)weight;

/// 安全配置 ActionSheet / ShareSheet 的 popoverPresentationController（防止 iPad / Catalyst 崩溃）
+ (void)configurePopoverForViewController:(UIViewController *)presentedVC
                               sourceView:(nullable UIView *)sourceView
                             presentingVC:(nullable UIViewController *)presentingVC;

@end

NS_ASSUME_NONNULL_END
