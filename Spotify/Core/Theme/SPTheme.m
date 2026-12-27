//
//  SPTheme.m
//  Spotify
//
//  统一设计 Token 实现。
//

#import "SPTheme.h"
#import "UIColor+SPHex.h"
#import "SceneDelegate.h"

NSNotificationName const SPThemeDidChangeNotification = @"com.dyyxs.spotify.theme.didChange";
static NSString * const SPThemeInterfaceStyleDefaultsKey = @"sp_interface_style_v1";

static UIColor *SPDynamicColor(UIColor *darkColor, UIColor *lightColor) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
        return (traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight) ? lightColor : darkColor;
    }];
}

@implementation SPTheme

#pragma mark - Interface Style

+ (UIUserInterfaceStyle)interfaceStyle {
    NSInteger saved = [[NSUserDefaults standardUserDefaults] integerForKey:SPThemeInterfaceStyleDefaultsKey];
    if (saved == UIUserInterfaceStyleLight) {
        return UIUserInterfaceStyleLight;
    }
    return UIUserInterfaceStyleDark;
}

+ (BOOL)isDarkMode {
    return [self interfaceStyle] != UIUserInterfaceStyleLight;
}

+ (UIStatusBarStyle)preferredStatusBarStyle {
    return self.isDarkMode ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

+ (UITraitCollection *)resolvedTraitCollectionForView:(nullable UIView *)view {
    UIView *cursor = view;
    while (cursor && ![cursor isKindOfClass:UIWindow.class]) {
        if (cursor.overrideUserInterfaceStyle != UIUserInterfaceStyleUnspecified) {
            return [UITraitCollection traitCollectionWithUserInterfaceStyle:cursor.overrideUserInterfaceStyle];
        }
        UIResponder *responder = cursor.nextResponder;
        if ([responder isKindOfClass:UIViewController.class]) {
            UIViewController *vc = (UIViewController *)responder;
            while (vc) {
                if (vc.overrideUserInterfaceStyle != UIUserInterfaceStyleUnspecified) {
                    return [UITraitCollection traitCollectionWithUserInterfaceStyle:vc.overrideUserInterfaceStyle];
                }
                vc = vc.parentViewController;
            }
        }
        cursor = cursor.superview;
    }
    return [UITraitCollection traitCollectionWithUserInterfaceStyle:self.interfaceStyle];
}

+ (void)applyInterfaceStyle:(UIUserInterfaceStyle)style animated:(BOOL)animated {
    UIUserInterfaceStyle resolved = (style == UIUserInterfaceStyleLight) ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    [[NSUserDefaults standardUserDefaults] setInteger:resolved forKey:SPThemeInterfaceStyleDefaultsKey];

    void (^applyToWindows)(void) = ^{
        UIWindow *mainWindow = [SceneDelegate shared].window;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (!mainWindow && [window isMemberOfClass:UIWindow.class]) {
                    mainWindow = window;
                }
                if (window != mainWindow) {
                    // 切勿给系统辅助窗口设置实心背景色，否则会遮挡屏幕
                    window.overrideUserInterfaceStyle = resolved;
                    window.backgroundColor = UIColor.clearColor;
                }
            }
        }

        void (^applyThemeBlock)(void) = ^{
            [UIView performWithoutAnimation:^{
                if (mainWindow) {
                    mainWindow.overrideUserInterfaceStyle = resolved;
                    mainWindow.backgroundColor = self.backgroundColor;
                    mainWindow.tintColor = self.textPrimaryColor;
                    if (@available(iOS 17.0, *)) {
                        [mainWindow updateTraitsIfNeeded];
                    }
                    [mainWindow setNeedsLayout];
                    [mainWindow layoutIfNeeded];

                    UIViewController *vc = mainWindow.rootViewController;
                    [vc setNeedsStatusBarAppearanceUpdate];
                    while (vc.presentedViewController) {
                        vc = vc.presentedViewController;
                        [vc setNeedsStatusBarAppearanceUpdate];
                    }
                }
                [[NSNotificationCenter defaultCenter] postNotificationName:SPThemeDidChangeNotification object:self];
                [mainWindow layoutIfNeeded];
            }];
        };

        if (animated && mainWindow && !UIAccessibilityIsReduceMotionEnabled()) {
            [UIView transitionWithView:mainWindow
                              duration:SPMotionStandard
                               options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:applyThemeBlock
                            completion:nil];
        } else {
            applyThemeBlock();
        }
    };

    if (NSThread.isMainThread) {
        applyToWindows();
    } else {
        dispatch_async(dispatch_get_main_queue(), applyToWindows);
    }
}

#pragma mark - Dynamic Semantic Colors

+ (UIColor *)backgroundColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x121212], [UIColor sp_colorWithHex:0xF5F6F8]);
}

+ (UIColor *)elevatedColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x1B1B1E], UIColor.whiteColor);
}

+ (UIColor *)highlightColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x28282D], [UIColor sp_colorWithHex:0xEAECEF]);
}

+ (UIColor *)pressedColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x3A3A40], [UIColor sp_colorWithHex:0xDCE0E6]);
}

+ (UIColor *)accentColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x1ED760], [UIColor sp_colorWithHex:0x15803D]);
}

+ (UIColor *)brandGreenColor {
    return [UIColor sp_colorWithHex:0x1ED760];
}

+ (UIColor *)selectedChipBackgroundColor {
    return SPDynamicColor(UIColor.whiteColor, [UIColor sp_colorWithHex:0x111214]);
}

+ (UIColor *)selectedChipTextColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x0B0B0C], UIColor.whiteColor);
}

+ (UIColor *)onAccentColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x0B0B0C], UIColor.whiteColor);
}

+ (UIColor *)socialVioletColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0xA78BFA], [UIColor sp_colorWithHex:0x6D28D9]);
}

+ (UIColor *)socialVioletFillColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x7C6CF6], [UIColor sp_colorWithHex:0x6D5CE7]);
}

+ (UIColor *)socialBlueColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x42CF94], [UIColor sp_colorWithHex:0x117A54]);
}

+ (UIColor *)socialAmberColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0xF59E0B], [UIColor sp_colorWithHex:0xB45309]);
}

+ (UIColor *)dangerColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0xEF4444], [UIColor sp_colorWithHex:0xDC2626]);
}

+ (UIColor *)dangerSoftColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0xF87171], [UIColor sp_colorWithHex:0xDC2626]);
}

+ (UIColor *)successColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x34D399], [UIColor sp_colorWithHex:0x15803D]);
}

+ (UIColor *)twilightTopColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x1E1D24], [UIColor sp_colorWithHex:0xEFF0F4]);
}

+ (UIColor *)oceanTopColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x112A22], [UIColor sp_colorWithHex:0xE4F3EC]);
}

+ (UIColor *)chatBubbleSelfColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x4C3D99], [UIColor sp_colorWithHex:0x6D5CE7]);
}

+ (UIColor *)chatBubbleSelfBorderColor {
    return SPDynamicColor([[UIColor sp_colorWithHex:0xA78BFA] colorWithAlphaComponent:0.30],
                          [[UIColor sp_colorWithHex:0x6D28D9] colorWithAlphaComponent:0.18]);
}

+ (UIColor *)textPrimaryColor {
    return SPDynamicColor(UIColor.whiteColor, [UIColor sp_colorWithHex:0x111214]);
}

+ (UIColor *)textSecondaryColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0xB3B3B8], [UIColor sp_colorWithHex:0x5F636E]);
}

+ (UIColor *)textTertiaryColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x75757C], [UIColor sp_colorWithHex:0x8E939E]);
}

+ (UIColor *)separatorColor {
    return SPDynamicColor([UIColor colorWithWhite:1.0 alpha:0.09], [UIColor colorWithWhite:0.0 alpha:0.08]);
}

+ (UIColor *)coverBorderColor {
    return SPDynamicColor([UIColor colorWithWhite:1.0 alpha:0.10], [UIColor colorWithWhite:0.0 alpha:0.10]);
}

+ (UIColor *)toastBackgroundColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x242429], [UIColor sp_colorWithHex:0x18181B]);
}

+ (UIColor *)toastTextColor {
    return UIColor.whiteColor;
}

#pragma mark - Immersive & Surface Tokens

+ (UIColor *)canvasDarkColor             { return [UIColor sp_colorWithHex:0x0E0E10]; }
+ (UIColor *)surfaceDarkColor            { return [UIColor sp_colorWithHex:0x121214]; }
+ (UIColor *)surfaceVoidDarkColor        { return [UIColor sp_colorWithHex:0x09090B]; }
+ (UIColor *)surfaceCardDarkColor        { return [UIColor sp_colorWithHex:0x222226]; }
+ (UIColor *)surfaceCardFocusedDarkColor { return [UIColor sp_colorWithHex:0x2A2A32]; }
+ (UIColor *)surfaceMediaDarkColor       { return [UIColor sp_colorWithHex:0x23262E]; }
+ (UIColor *)onLightSurfaceColor         { return [UIColor sp_colorWithHex:0x121212]; }
+ (UIColor *)mutedOnLightSurfaceColor    { return [UIColor sp_colorWithHex:0x535353]; }
+ (UIColor *)playerDefaultThemeColor     { return [UIColor sp_colorWithHex:0x28282D]; }
+ (UIColor *)playerIdleTopColor          { return [UIColor sp_colorWithHex:0x1E222B]; }
+ (UIColor *)playerIdleMidColor          { return [UIColor sp_colorWithHex:0x15171C]; }
+ (UIColor *)detailDefaultThemeColor     { return [UIColor sp_colorWithHex:0x2A2A2E]; }
+ (UIColor *)homeAmbientVioletColor      { return [UIColor sp_colorWithHex:0x1B2420]; }
+ (UIColor *)homeAmbientGreenColor       { return [UIColor sp_colorWithHex:0x19231D]; }
+ (UIColor *)onboardingForestTopColor    { return [UIColor sp_colorWithHex:0x143828]; }
+ (UIColor *)onboardingWarmTopColor      { return [UIColor sp_colorWithHex:0x2F2217]; }

+ (UIColor *)roomTabTrackColor {
    return SPDynamicColor([UIColor colorWithRed:0.09 green:0.096 blue:0.125 alpha:0.90],
                          [UIColor sp_colorWithHex:0xE9ECF2]);
}

+ (UIColor *)roomTabIndicatorColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x2B2D3B], UIColor.whiteColor);
}

+ (UIColor *)roomCardSurfaceColor {
    return SPDynamicColor([UIColor colorWithRed:0.105 green:0.112 blue:0.138 alpha:0.90],
                          [UIColor colorWithWhite:1.0 alpha:0.95]);
}

+ (UIColor *)skeletonBaseColor {
    return SPDynamicColor([UIColor sp_colorWithHex:0x222222], [UIColor sp_colorWithHex:0xE5E7EB]);
}

#pragma mark - Typography Scale (8 Discrete Tiers)

+ (UIFont *)fontOfSize:(CGFloat)size weight:(UIFontWeight)weight {
    return [UIFont systemFontOfSize:size weight:weight];
}

+ (UIFont *)monospacedDigitFontOfSize:(CGFloat)size weight:(UIFontWeight)weight {
    return [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
}

+ (UIFont *)displayFont      { return [self fontOfSize:28 weight:UIFontWeightBold]; }
+ (UIFont *)title1Font       { return [self fontOfSize:22 weight:UIFontWeightBold]; }
+ (UIFont *)title2Font       { return [self fontOfSize:18 weight:UIFontWeightBold]; }
+ (UIFont *)headlineFont     { return [self fontOfSize:16 weight:UIFontWeightSemibold]; }
+ (UIFont *)bodyFont         { return [self fontOfSize:15 weight:UIFontWeightRegular]; }
+ (UIFont *)subheadFont      { return [self fontOfSize:13 weight:UIFontWeightRegular]; }
+ (UIFont *)captionFont      { return [self fontOfSize:12 weight:UIFontWeightMedium]; }
+ (UIFont *)microFont        { return [self fontOfSize:11 weight:UIFontWeightSemibold]; }

+ (UIFont *)largeTitleFont   { return self.title1Font; }
+ (UIFont *)sectionTitleFont { return self.title2Font; }

#pragma mark - Motion Helpers

+ (void)animateQuick:(void (^)(void))animations completion:(void (^ _Nullable)(BOOL))completion {
    if (!animations) return;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        animations();
        if (completion) completion(YES);
        return;
    }
    [UIView animateWithDuration:SPMotionQuick
                          delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                     animations:animations
                     completion:completion];
}

+ (void)animateStandard:(void (^)(void))animations completion:(void (^ _Nullable)(BOOL))completion {
    if (!animations) return;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        animations();
        if (completion) completion(YES);
        return;
    }
    [UIView animateWithDuration:SPMotionStandard
                          delay:0
         usingSpringWithDamping:0.90
          initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                     animations:animations
                     completion:completion];
}

+ (void)animateEmphasis:(void (^)(void))animations completion:(void (^ _Nullable)(BOOL))completion {
    if (!animations) return;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        animations();
        if (completion) completion(YES);
        return;
    }
    [UIView animateWithDuration:SPMotionEmphasis
                          delay:0
         usingSpringWithDamping:0.85
          initialSpringVelocity:0.15
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                     animations:animations
                     completion:completion];
}

#pragma mark - Helpers

+ (UIColor *)avatarColorForSeed:(nullable NSString *)seed {
    // 低饱和中性编辑色系（灰蓝/灰绿/暖陶/石墨/橄榄/岩青），避免紫色泛滥与刺眼亮绿
    static NSArray<NSNumber *> *hexPalette = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        hexPalette = @[@0x526478, @0x4A7265, @0x8B6452, @0x585A66, @0x6B7558, @0x5D6E7E];
    });
    NSUInteger h = 0;
    for (NSUInteger i = 0; i < seed.length; i++) {
        h = h * 31 + [seed characterAtIndex:i];
    }
    uint32_t hex = hexPalette[h % hexPalette.count].unsignedIntValue;
    return [UIColor sp_colorWithHex:hex];
}

+ (UIColor *)moodStationColorForIndex:(NSUInteger)index lightText:(BOOL)lightText {
    static NSArray<NSNumber *> *darkHexes = nil;
    static NSArray<NSNumber *> *lightHexes = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        darkHexes  = @[@0x6B75B5, @0x42CF94, @0xF59E0B, @0xD96B8C, @0x1ED760, @0x5D6E7E];
        lightHexes = @[@0x48518F, @0x117A54, @0xB45309, @0xB53563, @0x15803D, @0x475569];
    });
    NSArray<NSNumber *> *arr = lightText ? lightHexes : darkHexes;
    return [UIColor sp_colorWithHex:arr[index % arr.count].unsignedIntValue];
}

+ (UIImage *)symbol:(NSString *)name size:(CGFloat)size weight:(UIImageSymbolWeight)weight {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight];
    return [UIImage systemImageNamed:name withConfiguration:config];
}

+ (void)configurePopoverForViewController:(UIViewController *)presentedVC
                               sourceView:(nullable UIView *)sourceView
                             presentingVC:(nullable UIViewController *)presentingVC {
    UIPopoverPresentationController *popover = presentedVC.popoverPresentationController;
    if (!popover) return;
    UIView *anchor = sourceView ?: presentingVC.view;
    if (!anchor) return;
    popover.sourceView = anchor;
    if (sourceView) {
        popover.sourceRect = sourceView.bounds;
    } else {
        popover.sourceRect = CGRectMake(CGRectGetMidX(anchor.bounds), CGRectGetMidY(anchor.bounds), 1, 1);
        popover.permittedArrowDirections = 0;
    }
}

@end
