//
//  SPRootViewController.m
//  Spotify
//

#import "SPRootViewController.h"
#import "SPNavigationController.h"
#import "SPHomeViewController.h"
#import "SPSearchViewController.h"
#import "SPLibraryViewController.h"
#import "SPMiniPlayerView.h"
#import "SPGradientView.h"
#import "SPScaleButton.h"
#import "SPToggleSwitch.h"
#import "SPNowPlayingViewController.h"
#import "SPNowPlayingTransition.h"
#import "SPSideDrawerViewController.h"
#import "SPAuthWelcomeViewController.h"
#import "SPActivityViewController.h"
#import "SPHistoryViewController.h"
#import "SPSettingsViewController.h"
#import "SPUserProfileViewController.h"
#import "SPFriendsHubViewController.h"
#import "SPConversationsViewController.h"
#import "SPRoomsLobbyViewController.h"
#import "SPListenRoomViewController.h"
#import "SPSocialManager.h"
#import "SPAuthService.h"
#import "SPDetailViewController.h"
#import "SPLibraryStore.h"
#import "SPPlayerService.h"
#import "SPHaptics.h"
#import "SPToast.h"

#pragma mark - Private Tab Bar Controller & Dock Item

@interface SPInternalTabBarController : UITabBarController
@property (nonatomic, copy, nullable) void (^onSelectionChanged)(NSUInteger index);
@end

@implementation SPInternalTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tabBar.hidden = YES;
    self.tabBar.userInteractionEnabled = NO;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.tabBar.hidden) {
        self.tabBar.hidden = YES;
    }
}

- (void)setSelectedIndex:(NSUInteger)selectedIndex {
    [super setSelectedIndex:selectedIndex];
    if (self.onSelectionChanged) {
        self.onSelectionChanged(selectedIndex);
    }
}

@end

@interface SPTabItemButton : SPScaleButton
@property (nonatomic, copy) NSString *normalIconName;
@property (nonatomic, copy) NSString *selectedIconName;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabelView;
@property (nonatomic, assign, getter=isTabSelected) BOOL tabSelected;
@end

@implementation SPTabItemButton

- (instancetype)initWithTitle:(NSString *)title normalIcon:(NSString *)normalIcon selectedIcon:(NSString *)selectedIcon {
    if (self = [super initWithFrame:CGRectZero]) {
        _normalIconName = [normalIcon copy];
        _selectedIconName = [selectedIcon copy];

        _iconView = [UIImageView new];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.userInteractionEnabled = NO;

        _titleLabelView = [UILabel new];
        _titleLabelView.text = title;
        _titleLabelView.font = [SPTheme fontOfSize:10 weight:UIFontWeightMedium];
        _titleLabelView.textAlignment = NSTextAlignmentCenter;
        _titleLabelView.userInteractionEnabled = NO;

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_iconView, _titleLabelView]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 3;
        stack.userInteractionEnabled = NO;
        [self addSubview:stack];

        [_iconView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(26, 24));
        }];
        [stack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(self);
            make.left.greaterThanOrEqualTo(self).offset(4);
            make.right.lessThanOrEqualTo(self).offset(-4);
        }];
        [self updateAppearance];
    }
    return self;
}

- (void)setTabSelected:(BOOL)tabSelected {
    _tabSelected = tabSelected;
    [self updateAppearance];
}

- (void)updateAppearance {
    BOOL selected = self.tabSelected;
    NSString *iconName = selected ? self.selectedIconName : self.normalIconName;
    BOOL sameIcon = [self.normalIconName isEqualToString:self.selectedIconName];
    UIImageSymbolWeight weight = selected
        ? (sameIcon ? UIImageSymbolWeightBold : UIImageSymbolWeightSemibold)
        : UIImageSymbolWeightRegular;
    self.iconView.image = [SPTheme symbol:iconName size:22 weight:weight];
    UIColor *color = selected ? SPTheme.textPrimaryColor : SPTheme.textSecondaryColor;
    self.iconView.tintColor = color;
    self.titleLabelView.textColor = color;
    self.titleLabelView.font = [SPTheme fontOfSize:11 weight:selected ? UIFontWeightSemibold : UIFontWeightMedium];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self updateAppearance];
    }
}

@end

#pragma mark - SPRootViewController

static const CGFloat SPDockTabBarHeight = 52.0;
static const CGFloat SPRoomFloatingBannerHeight = 36.0;

@interface SPRootViewController () <SPPlayerObserver, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *contentContainer;
@property (nonatomic, strong) SPInternalTabBarController *tabController;
@property (nonatomic, strong) SPGradientView *dockFadeScrim;
@property (nonatomic, strong) UIView *tabBarOpaqueBackdrop;
@property (nonatomic, strong) UIView *tabBarTopHairline;
@property (nonatomic, strong) UIView *customTabBar;
@property (nonatomic, copy) NSArray<SPTabItemButton *> *tabButtons;
@property (nonatomic, strong) SPMiniPlayerView *miniPlayer;
@property (nonatomic, strong) SPScaleButton *roomFloatingBanner;
@property (nonatomic, strong) UIView *roomBannerPulseDot;
@property (nonatomic, strong) UILabel *roomBannerTitleLabel;
@property (nonatomic, strong) UILabel *roomBannerActionLabel;
@property (nonatomic, strong) MASConstraint *dockScrimTopConstraint;
@property (nonatomic, assign) BOOL roomBannerVisible;

@property (nonatomic, strong) UIView *drawerDimView;
@property (nonatomic, strong) UIView *drawerContainerView;
@property (nonatomic, strong) SPSideDrawerViewController *drawerController;
@property (nonatomic, strong) MASConstraint *drawerWidthConstraint;
@property (nonatomic, assign) CGFloat lastDrawerWidth;

@property (nonatomic, strong) SPNowPlayingTransition *nowPlayingTransition;
@property (nonatomic, strong) UIScreenEdgePanGestureRecognizer *edgePan;
@property (nonatomic, strong) UIPanGestureRecognizer *closePan;
@property (nonatomic, assign) BOOL drawerOpen;
@property (nonatomic, assign) BOOL isAnimatingDrawer;
@property (nonatomic, assign) BOOL bottomDockHidden;
@end

@implementation SPRootViewController

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    [self setupContentContainer];
    [self setupTabs];
    [self setupBottomDock];
    [self setupOverlayDrawer];
    [self setupDrawerGestures];
    [[SPPlayerService shared] addObserver:self];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange)
                                                 name:SPThemeDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(roomBannerStateDidChange)
                                                 name:SPSocialRoomDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(roomBannerStateDidChange)
                                                 name:SPSocialStateDidUpdateNotification
                                               object:nil];
    [UIView performWithoutAnimation:^{
        [self.view layoutIfNeeded];
    }];
    [self updateMiniPlayerVisibilityAnimated:NO];
    [self updateRoomFloatingBannerAnimated:NO];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateBottomDockTheme];
}

- (UIViewController *)childViewControllerForStatusBarStyle {
    return self.tabController.selectedViewController;
}

- (CGFloat)calculatedDrawerWidth {
    CGFloat w = CGRectGetWidth(self.view.bounds);
    if (w <= 0) w = CGRectGetWidth(UIScreen.mainScreen.bounds);
    return MIN(w * 0.80, 312.0);
}

#pragma mark - Hierarchy (Stationary Main + Unified Compact Bottom Dock + Top Overlay Drawer)

- (void)setupContentContainer {
    _contentContainer = [UIView new];
    _contentContainer.backgroundColor = SPTheme.backgroundColor;
    [self.view addSubview:_contentContainer];
    [_contentContainer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.view);
    }];
}

- (void)setupTabs {
    SPInternalTabBarController *tab = [SPInternalTabBarController new];
    tab.viewControllers = @[
        [self navWithRoot:[SPHomeViewController new]],
        [self navWithRoot:[SPSearchViewController new]],
        [self navWithRoot:[SPLibraryViewController new]],
    ];
    __weak typeof(self) weakSelf = self;
    tab.onSelectionChanged = ^(NSUInteger index) {
        [weakSelf syncCustomTabSelection:(NSInteger)index];
    };

    [self addChildViewController:tab];
    [self.contentContainer addSubview:tab.view];
    [tab.view mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.contentContainer);
    }];
    [tab didMoveToParentViewController:self];
    self.tabController = tab;
}

- (UINavigationController *)navWithRoot:(UIViewController *)root {
    SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:root];
    __weak typeof(self) weakSelf = self;
    nav.onVisibleViewControllerChanged = ^(UIViewController *vc, BOOL animated) {
        if (weakSelf.tabController.selectedViewController == nav) {
            [weakSelf setBottomDockHidden:vc.hidesBottomBarWhenPushed animated:animated];
        }
    };
    return nav;
}

- (void)setupBottomDock {
    _dockFadeScrim = [SPGradientView new];
    _dockFadeScrim.userInteractionEnabled = NO;
    _dockFadeScrim.locations = @[@0.0, @0.55, @1.0];
    [self.contentContainer addSubview:_dockFadeScrim];

    _tabBarOpaqueBackdrop = [UIView new];
    _tabBarOpaqueBackdrop.opaque = YES;
    [self.contentContainer addSubview:_tabBarOpaqueBackdrop];

    _tabBarTopHairline = [UIView new];
    _tabBarTopHairline.backgroundColor = SPTheme.separatorColor;
    [_tabBarOpaqueBackdrop addSubview:_tabBarTopHairline];

    _customTabBar = [UIView new];
    _customTabBar.backgroundColor = UIColor.clearColor;
    [self.contentContainer addSubview:_customTabBar];

    NSArray<NSDictionary *> *items = @[
        @{@"title": @"首页", @"icon": @"house", @"selectedIcon": @"house.fill"},
        @{@"title": @"搜索", @"icon": @"magnifyingglass", @"selectedIcon": @"magnifyingglass"},
        @{@"title": @"音乐库", @"icon": @"books.vertical", @"selectedIcon": @"books.vertical.fill"},
    ];
    NSMutableArray<SPTabItemButton *> *btns = [NSMutableArray arrayWithCapacity:items.count];
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
        NSDictionary *info = items[i];
        SPTabItemButton *btn = [[SPTabItemButton alloc] initWithTitle:info[@"title"]
                                                           normalIcon:info[@"icon"]
                                                         selectedIcon:info[@"selectedIcon"]];
        btn.tag = i;
        [btn addTarget:self action:@selector(tabButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [btns addObject:btn];
    }
    _tabButtons = [btns copy];

    UIStackView *tabStack = [[UIStackView alloc] initWithArrangedSubviews:btns];
    tabStack.axis = UILayoutConstraintAxisHorizontal;
    tabStack.distribution = UIStackViewDistributionFillEqually;
    [_customTabBar addSubview:tabStack];

    self.miniPlayer = [SPMiniPlayerView new];
    __weak typeof(self) weakSelf = self;
    self.miniPlayer.tapHandler = ^{ [weakSelf presentNowPlaying]; };
    [self.contentContainer addSubview:self.miniPlayer];

    // 一起听常驻悬浮回入口胶囊条（位于 MiniPlayer 正上方，离开房间页后仍可一眼识别并一键返回）
    _roomFloatingBanner = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _roomFloatingBanner.layer.cornerRadius = 11.0;
    _roomFloatingBanner.layer.cornerCurve = kCACornerCurveContinuous;
    _roomFloatingBanner.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _roomFloatingBanner.clipsToBounds = YES;
    _roomFloatingBanner.hidden = YES;
    _roomFloatingBanner.alpha = 0.0;
    [_roomFloatingBanner addTarget:self action:@selector(roomBannerTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentContainer addSubview:_roomFloatingBanner];

    _roomBannerPulseDot = [UIView new];
    _roomBannerPulseDot.layer.cornerRadius = 3.5;
    _roomBannerPulseDot.userInteractionEnabled = NO;
    [_roomFloatingBanner addSubview:_roomBannerPulseDot];

    _roomBannerTitleLabel = [UILabel new];
    _roomBannerTitleLabel.font = [SPTheme fontOfSize:12.5 weight:UIFontWeightSemibold];
    _roomBannerTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _roomBannerTitleLabel.userInteractionEnabled = NO;
    [_roomFloatingBanner addSubview:_roomBannerTitleLabel];

    _roomBannerActionLabel = [UILabel new];
    _roomBannerActionLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
    _roomBannerActionLabel.text = @"返回房间 ›";
    _roomBannerActionLabel.userInteractionEnabled = NO;
    [_roomBannerActionLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_roomBannerActionLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_roomFloatingBanner addSubview:_roomBannerActionLabel];

    [_customTabBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.equalTo(self.contentContainer);
        make.height.mas_equalTo(SPDockTabBarHeight);
        make.bottom.equalTo(self.contentContainer.mas_safeAreaLayoutGuideBottom);
    }];
    [_tabBarOpaqueBackdrop mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.customTabBar.mas_top);
        make.left.right.bottom.equalTo(self.contentContainer);
    }];
    [_tabBarTopHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.tabBarOpaqueBackdrop);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [tabStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.customTabBar);
    }];
    [self.miniPlayer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.contentContainer).offset(8);
        make.right.equalTo(self.contentContainer).offset(-8);
        make.height.mas_equalTo(SPMiniPlayerHeight);
        make.bottom.equalTo(self.customTabBar.mas_top).offset(-8);
    }];
    [_roomFloatingBanner mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.contentContainer).offset(8);
        make.right.equalTo(self.contentContainer).offset(-8);
        make.height.mas_equalTo(SPRoomFloatingBannerHeight);
        make.bottom.equalTo(self.miniPlayer.mas_top).offset(-6);
    }];
    [_roomBannerPulseDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.roomFloatingBanner).offset(12);
        make.centerY.equalTo(self.roomFloatingBanner);
        make.size.mas_equalTo(CGSizeMake(7, 7));
    }];
    [_roomBannerTitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.roomBannerPulseDot.mas_right).offset(8);
        make.centerY.equalTo(self.roomFloatingBanner);
        make.right.lessThanOrEqualTo(self.roomBannerActionLabel.mas_left).offset(-10);
    }];
    [_roomBannerActionLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.roomFloatingBanner).offset(-12);
        make.centerY.equalTo(self.roomFloatingBanner);
    }];
    [_dockFadeScrim mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.equalTo(self.contentContainer);
        self.dockScrimTopConstraint = make.top.equalTo(self.miniPlayer.mas_top).offset(-16);
        make.bottom.equalTo(self.customTabBar.mas_top);
    }];

    [self syncCustomTabSelection:(NSInteger)self.tabController.selectedIndex];
    [self updateBottomDockTheme];
    [self updateTabDockMetrics];
}

- (void)tabButtonTapped:(SPTabItemButton *)sender {
    [SPHaptics light];
    NSUInteger targetIndex = (NSUInteger)sender.tag;
    if (self.tabController.selectedIndex == targetIndex) {
        UINavigationController *nav = (UINavigationController *)self.tabController.selectedViewController;
        if ([nav isKindOfClass:UINavigationController.class] && nav.viewControllers.count > 1) {
            [nav popToRootViewControllerAnimated:YES];
        }
        return;
    }
    self.tabController.selectedIndex = targetIndex;
}

- (void)syncCustomTabSelection:(NSInteger)selectedIndex {
    for (SPTabItemButton *btn in self.tabButtons) {
        btn.tabSelected = (btn.tag == selectedIndex);
    }
    UIViewController *selVC = self.tabController.selectedViewController;
    BOOL shouldHideDock = NO;
    if ([selVC isKindOfClass:UINavigationController.class]) {
        shouldHideDock = ((UINavigationController *)selVC).topViewController.hidesBottomBarWhenPushed;
    } else {
        shouldHideDock = selVC.hidesBottomBarWhenPushed;
    }
    [self setBottomDockHidden:shouldHideDock animated:NO];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)setBottomDockHidden:(BOOL)hidden animated:(BOOL)animated {
    self.bottomDockHidden = hidden;
    [self updateTabDockMetrics];
    BOOL showRoomBar = (!hidden && [SPSocialManager shared].activeRoom != nil);
    self.roomBannerVisible = showRoomBar;
    void (^apply)(void) = ^{
        CGFloat a = hidden ? 0.0 : 1.0;
        self.dockFadeScrim.alpha = a;
        self.tabBarOpaqueBackdrop.alpha = a;
        self.customTabBar.alpha = a;
        self.miniPlayer.alpha = a;
        self.dockFadeScrim.hidden = hidden;
        self.tabBarOpaqueBackdrop.hidden = hidden;
        self.customTabBar.hidden = hidden;
        self.miniPlayer.hidden = hidden;
        self.customTabBar.userInteractionEnabled = !hidden;
        self.miniPlayer.userInteractionEnabled = !hidden;
        self.roomFloatingBanner.alpha = showRoomBar ? 1.0 : 0.0;
        self.roomFloatingBanner.hidden = !showRoomBar;
        self.roomFloatingBanner.userInteractionEnabled = showRoomBar;
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        if (!hidden) {
            self.dockFadeScrim.hidden = NO;
            self.tabBarOpaqueBackdrop.hidden = NO;
            self.customTabBar.hidden = NO;
            self.miniPlayer.hidden = NO;
            if (showRoomBar) self.roomFloatingBanner.hidden = NO;
        }
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            CGFloat a = hidden ? 0.0 : 1.0;
            self.dockFadeScrim.alpha = a;
            self.tabBarOpaqueBackdrop.alpha = a;
            self.customTabBar.alpha = a;
            self.miniPlayer.alpha = a;
            self.roomFloatingBanner.alpha = showRoomBar ? 1.0 : 0.0;
        } completion:^(BOOL finished) {
            apply();
        }];
    } else {
        apply();
    }
    [self updateTabDockMetrics];
}

- (void)roomBannerStateDidChange {
    [self updateRoomFloatingBannerAnimated:YES];
}

- (void)updateRoomFloatingBannerAnimated:(BOOL)animated {
    SPSocialManager *mgr = [SPSocialManager shared];
    SPSocialRoom *room = mgr.activeRoom;
    BOOL shouldShow = (room != nil && !self.bottomDockHidden);
    self.roomBannerVisible = shouldShow;

    if (room) {
        NSString *prefix = mgr.roomLocallyDetached ? @"已暂离同步" : @"同听中";
        self.roomBannerTitleLabel.text = [NSString stringWithFormat:@"%@ · %@ (%lu人)",
                                          prefix,
                                          room.name ?: @"一起听房间",
                                          (unsigned long)MAX((NSUInteger)1, room.members.count)];
        self.roomBannerActionLabel.text = mgr.roomLocallyDetached ? @"恢复同步 ›" : @"返回房间 ›";
        self.roomBannerPulseDot.backgroundColor = mgr.roomLocallyDetached
            ? SPTheme.socialAmberColor
            : (room.isPlaying ? SPTheme.brandGreenColor : SPTheme.socialBlueColor);
    }

    [self updateBottomDockTheme];
    [self updateTabDockMetrics];

    void (^apply)(void) = ^{
        self.roomFloatingBanner.alpha = shouldShow ? 1.0 : 0.0;
        self.roomFloatingBanner.hidden = !shouldShow;
        self.roomFloatingBanner.userInteractionEnabled = shouldShow;
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        if (shouldShow) self.roomFloatingBanner.hidden = NO;
        [UIView animateWithDuration:0.22 animations:^{
            self.roomFloatingBanner.alpha = shouldShow ? 1.0 : 0.0;
        } completion:^(BOOL finished) {
            apply();
        }];
    } else {
        apply();
    }
}

- (void)roomBannerTapped {
    [SPHaptics light];
    if (![SPSocialManager shared].activeRoom) return;
    UINavigationController *nav = (UINavigationController *)self.tabController.selectedViewController;
    if ([nav isKindOfClass:UINavigationController.class] && [nav.topViewController isKindOfClass:SPListenRoomViewController.class]) {
        return;
    }
    [self pushOnCurrentTab:[SPListenRoomViewController new]];
}

- (void)updateTabDockMetrics {
    CGFloat roomExtra = self.roomBannerVisible ? (SPRoomFloatingBannerHeight + 6.0) : 0.0;
    CGFloat inset = self.bottomDockHidden ? 0.0 : (SPDockTabBarHeight + SPMiniPlayerHeight + 16.0 + roomExtra);
    [self.dockScrimTopConstraint uninstall];
    [self.dockFadeScrim mas_updateConstraints:^(MASConstraintMaker *make) {
        if (self.roomBannerVisible) {
            self.dockScrimTopConstraint = make.top.equalTo(self.roomFloatingBanner.mas_top).offset(-14);
        } else {
            self.dockScrimTopConstraint = make.top.equalTo(self.miniPlayer.mas_top).offset(-16);
        }
    }];
    for (UIViewController *vc in self.tabController.viewControllers) {
        UIEdgeInsets insets = vc.additionalSafeAreaInsets;
        insets.bottom = inset;
        vc.additionalSafeAreaInsets = insets;
    }
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self updateTabDockMetrics];
}

- (void)updateBottomDockTheme {
    UIColor *solidDockColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *innerTC) {
        return (innerTC.userInterfaceStyle == UIUserInterfaceStyleLight)
            ? UIColor.whiteColor
            : [UIColor sp_colorWithHex:0x121214];
    }];
    self.tabBarOpaqueBackdrop.backgroundColor = solidDockColor;
    self.tabBarTopHairline.backgroundColor = SPTheme.separatorColor;
    UIColor *clearBg = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *innerTC) {
        return [[SPTheme.backgroundColor resolvedColorWithTraitCollection:innerTC] colorWithAlphaComponent:0.0];
    }];
    UIColor *midBg = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *innerTC) {
        return [[SPTheme.backgroundColor resolvedColorWithTraitCollection:innerTC] colorWithAlphaComponent:0.86];
    }];
    self.dockFadeScrim.colors = @[clearBg, midBg, SPTheme.backgroundColor];

    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *blue = [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc];
    self.roomFloatingBanner.backgroundColor = isLight
        ? [UIColor colorWithRed:0.93 green:0.96 blue:1.0 alpha:0.97]
        : [UIColor colorWithRed:0.10 green:0.13 blue:0.22 alpha:0.96];
    self.roomFloatingBanner.layer.borderColor = [blue colorWithAlphaComponent:(isLight ? 0.28 : 0.42)].CGColor;
    self.roomBannerTitleLabel.textColor = isLight ? [UIColor sp_colorWithHex:0x1E293B] : UIColor.whiteColor;
    self.roomBannerActionLabel.textColor = blue;
}

#pragma mark - Overlay Drawer

- (void)setupOverlayDrawer {
    _drawerDimView = [UIView new];
    _drawerDimView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.52];
    _drawerDimView.alpha = 0;
    _drawerDimView.hidden = YES;
    [_drawerDimView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dimTapped)]];
    [self.view addSubview:_drawerDimView];
    [_drawerDimView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.view);
    }];

    _drawerContainerView = [UIView new];
    _drawerContainerView.hidden = YES;
    _drawerContainerView.layer.shadowColor = UIColor.blackColor.CGColor;
    _drawerContainerView.layer.shadowOpacity = 0.28;
    _drawerContainerView.layer.shadowRadius = 18;
    _drawerContainerView.layer.shadowOffset = CGSizeMake(4, 0);
    [self.view addSubview:_drawerContainerView];

    CGFloat w = [self calculatedDrawerWidth];
    _lastDrawerWidth = w;
    [_drawerContainerView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.bottom.left.equalTo(self.view);
        self.drawerWidthConstraint = make.width.mas_equalTo(w);
    }];
    _drawerContainerView.transform = CGAffineTransformMakeTranslation(-w, 0);

    _drawerController = [SPSideDrawerViewController new];
    __weak typeof(self) weakSelf = self;
    _drawerController.menuSelectionHandler = ^(SPDrawerMenuAction action) {
        [weakSelf handleDrawerAction:action];
    };
    [self addChildViewController:_drawerController];
    [_drawerContainerView addSubview:_drawerController.view];
    [_drawerController.view mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.drawerContainerView);
    }];
    [_drawerController didMoveToParentViewController:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [UIView performWithoutAnimation:^{
        [self.contentContainer layoutIfNeeded];
        [self.miniPlayer layoutIfNeeded];
    }];
    CGFloat w = [self calculatedDrawerWidth];
    if (w > 0 && fabs(self.lastDrawerWidth - w) > 0.5) {
        self.lastDrawerWidth = w;
        self.drawerWidthConstraint.mas_equalTo(w);
        if (!self.drawerOpen && !self.isAnimatingDrawer) {
            self.drawerContainerView.transform = CGAffineTransformMakeTranslation(-w, 0);
        }
    }
    if (!CGRectIsEmpty(self.drawerContainerView.bounds)) {
        self.drawerContainerView.layer.shadowPath = [UIBezierPath bezierPathWithRect:self.drawerContainerView.bounds].CGPath;
    }
}

#pragma mark - Theme Updates

- (void)themeDidChange {
    [self updateBottomDockTheme];
    for (SPTabItemButton *btn in self.tabButtons) {
        [btn updateAppearance];
    }
    self.view.backgroundColor = SPTheme.backgroundColor;
    self.contentContainer.backgroundColor = SPTheme.backgroundColor;
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self themeDidChange];
    }
}

#pragma mark - Mini Player

- (void)updateMiniPlayerVisibilityAnimated:(BOOL)animated {
    [self updateTabDockMetrics];

    // MiniPlayer 常驻展示（沉浸式房间/私聊页主动隐藏 Dock 时除外），在无动画块中冲刷约束避免子控件漂移
    [UIView performWithoutAnimation:^{
        BOOL hidden = self.bottomDockHidden;
        self.miniPlayer.hidden = hidden;
        self.miniPlayer.alpha = hidden ? 0.0 : 1.0;
        self.miniPlayer.transform = CGAffineTransformIdentity;
        [self.view layoutIfNeeded];
        [self.contentContainer layoutIfNeeded];
        [self.miniPlayer layoutIfNeeded];
    }];
}

- (void)playerDidChangeTrack:(SPPlayerService *)player {
    [self updateMiniPlayerVisibilityAnimated:YES];
}

#pragma mark - Drawer Overlay Interactions (Zero Jitter)

- (void)setupDrawerGestures {
    self.edgePan = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:self action:@selector(handleDrawerPan:)];
    self.edgePan.edges = UIRectEdgeLeft;
    self.edgePan.delegate = self;
    [self.view addGestureRecognizer:self.edgePan];

    self.closePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleDrawerPan:)];
    self.closePan.delegate = self;
    [self.view addGestureRecognizer:self.closePan];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (gestureRecognizer == self.closePan) {
        UIView *v = touch.view;
        while (v && v != self.view) {
            if ([v isKindOfClass:SPToggleSwitch.class] || [v isKindOfClass:UISwitch.class] || [v isKindOfClass:UISlider.class]) {
                return NO;
            }
            v = v.superview;
        }
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    if (gestureRecognizer == self.edgePan && !self.drawerOpen) {
        UINavigationController *nav = (UINavigationController *)self.tabController.selectedViewController;
        if (![nav isKindOfClass:UINavigationController.class] || nav.viewControllers.count <= 1) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer == self.edgePan) {
        if (self.drawerOpen) return NO;
        UINavigationController *nav = (UINavigationController *)self.tabController.selectedViewController;
        if ([nav isKindOfClass:UINavigationController.class] && nav.viewControllers.count > 1) {
            return NO; // 二级页时让位给侧滑返回
        }
        return YES;
    }
    if (gestureRecognizer == self.closePan) {
        if (!self.drawerOpen) return NO;
        CGPoint v = [self.closePan velocityInView:self.view];
        return v.x < 0 && fabs(v.x) > fabs(v.y);
    }
    return YES;
}

- (void)handleDrawerPan:(UIPanGestureRecognizer *)pan {
    CGFloat w = [self calculatedDrawerWidth];
    CGPoint translation = [pan translationInView:self.view];
    CGPoint velocity = [pan velocityInView:self.view];

    CGFloat baseX = self.drawerOpen ? w : 0;
    CGFloat currentX = MIN(MAX(baseX + translation.x, 0), w);
    CGFloat progress = w > 0 ? (currentX / w) : 0;

    if (pan.state == UIGestureRecognizerStateBegan) {
        self.isAnimatingDrawer = YES;
        self.drawerDimView.hidden = NO;
        self.drawerContainerView.hidden = NO;
        [self.drawerController refreshContent];
        [self applyDrawerProgress:(self.drawerOpen ? 1.0 : 0.0)];
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        [self applyDrawerProgress:progress];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        BOOL shouldOpen = (velocity.x > 400) || (velocity.x >= -400 && progress > 0.45);
        if (shouldOpen) {
            [self openSideDrawer];
        } else {
            [self closeSideDrawerAnimated:YES completion:nil];
        }
    }
}

- (void)applyDrawerProgress:(CGFloat)progress {
    CGFloat clamped = MIN(MAX(progress, 0.0), 1.0);
    CGFloat w = [self calculatedDrawerWidth];
    // 主视图 contentContainer 绝对静止；仅叠加层与左侧抽屉平移滑入
    self.drawerContainerView.transform = CGAffineTransformMakeTranslation(-w * (1.0 - clamped), 0);
    self.drawerDimView.alpha = clamped;
}

- (void)openSideDrawer {
    self.drawerOpen = YES;
    self.isAnimatingDrawer = YES;
    self.drawerDimView.hidden = NO;
    self.drawerContainerView.hidden = NO;
    [self.drawerController refreshContent];
    [self.view layoutIfNeeded];

    if (UIAccessibilityIsReduceMotionEnabled()) {
        [self applyDrawerProgress:1.0];
        self.isAnimatingDrawer = NO;
        return;
    }

    [UIView animateWithDuration:0.28
                          delay:0
         usingSpringWithDamping:1.0
          initialSpringVelocity:0.35
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        [self applyDrawerProgress:1.0];
    } completion:^(BOOL finished) {
        self.isAnimatingDrawer = NO;
    }];
}

- (void)closeSideDrawerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    self.drawerOpen = NO;
    self.isAnimatingDrawer = YES;
    void (^work)(void) = ^{
        [self applyDrawerProgress:0.0];
    };
    void (^done)(BOOL) = ^(BOOL finished) {
        self.isAnimatingDrawer = NO;
        if (!self.drawerOpen) {
            self.drawerDimView.hidden = YES;
            self.drawerContainerView.hidden = YES;
        }
        if (completion) completion();
    };
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) {
        work();
        done(YES);
        return;
    }
    [UIView animateWithDuration:0.22
                          delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut
                     animations:work
                     completion:done];
}

- (void)dimTapped {
    [self closeSideDrawerAnimated:YES completion:nil];
}

#pragma mark - Unified VC Transition Choreography

- (void)handleDrawerAction:(SPDrawerMenuAction)action {
    if (action == SPDrawerMenuActionAuth || action == SPDrawerMenuActionSwitchAccount) {
        [self presentAuthFlow];
        return;
    }

    if (action == SPDrawerMenuActionLibrary) {
        self.tabController.selectedIndex = 2;
        [self closeSideDrawerAnimated:YES completion:nil];
        return;
    }

    UIViewController *targetVC = nil;
    switch (action) {
        case SPDrawerMenuActionMyProfile: {
            SPSocialManager *mgr = [SPSocialManager shared];
            if (!mgr.isCloudSessionActive) {
                [SPToast showMessage:@"请先登录云端账号以查看个人社交主页"];
                [self presentAuthFlow];
                return;
            }
            NSString *uid = mgr.meProfile.userId ?: [SPAuthService shared].currentUser.userId;
            targetVC = [[SPUserProfileViewController alloc] initWithUserId:uid];
            break;
        }
        case SPDrawerMenuActionFriends: {
            if (![SPSocialManager shared].isCloudSessionActive) {
                [SPToast showMessage:@"请先登录云端账号以使用好友与动态"];
                [self presentAuthFlow];
                return;
            }
            targetVC = [SPFriendsHubViewController new];
            break;
        }
        case SPDrawerMenuActionMessages: {
            if (![SPSocialManager shared].isCloudSessionActive) {
                [SPToast showMessage:@"请先登录云端账号以使用私聊消息"];
                [self presentAuthFlow];
                return;
            }
            targetVC = [SPConversationsViewController new];
            break;
        }
        case SPDrawerMenuActionRooms: {
            if (![SPSocialManager shared].isCloudSessionActive) {
                [SPToast showMessage:@"请先登录云端账号以使用一起听房间"];
                [self presentAuthFlow];
                return;
            }
            targetVC = [SPSocialManager shared].activeRoom
                ? [SPListenRoomViewController new]
                : [SPRoomsLobbyViewController new];
            break;
        }
        case SPDrawerMenuActionLikedSongs: {
            SPPlaylist *liked = [[SPLibraryStore shared] likedSongsPlaylist];
            targetVC = [[SPDetailViewController alloc] initWithMediaItem:liked];
            break;
        }
        case SPDrawerMenuActionActivity:
            targetVC = [SPActivityViewController new];
            break;
        case SPDrawerMenuActionHistory:
            targetVC = [SPHistoryViewController new];
            break;
        case SPDrawerMenuActionSettings:
            targetVC = [SPSettingsViewController new];
            break;
        case SPDrawerMenuActionAuth:
        case SPDrawerMenuActionSwitchAccount:
        case SPDrawerMenuActionLibrary:
            break;
    }

    if (targetVC) {
        UINavigationController *nav = (UINavigationController *)self.tabController.selectedViewController;
        if ([nav isKindOfClass:UINavigationController.class] && ![nav.topViewController isKindOfClass:targetVC.class]) {
            //先让目标页在静止的底层就位，随后抽屉单段平滑滑出并显露目标页，消除“关抽屉闪首页再推入”的两段割裂
            [nav pushViewController:targetVC animated:NO];
        }
    }
    [self closeSideDrawerAnimated:YES completion:nil];
}

- (void)pushOnCurrentTab:(UIViewController *)vc {
    UINavigationController *nav = (UINavigationController *)self.tabController.selectedViewController;
    if ([nav isKindOfClass:UINavigationController.class]) {
        [nav pushViewController:vc animated:YES];
    }
}

#pragma mark - Modal Presentations

- (void)presentNowPlaying {
    if (!self.nowPlayingTransition) {
        __weak typeof(self) weakSelf = self;
        self.nowPlayingTransition = [[SPNowPlayingTransition alloc] initWithMiniPlayerView:self.miniPlayer sourceCoverProvider:^UIView *{
            return weakSelf.miniPlayer.coverView;
        }];
    }
    SPNowPlayingViewController *vc = [SPNowPlayingViewController new];
    __weak typeof(self) weakSelf = self;
    vc.dismissDragProgressHandler = ^(CGFloat progress) {
        [weakSelf.nowPlayingTransition updateBackdropForDismissProgress:progress];
    };
    vc.emptyActionHandler = ^(NSInteger targetTabIndex) {
        if (targetTabIndex >= 0 && targetTabIndex < (NSInteger)weakSelf.tabController.viewControllers.count) {
            weakSelf.tabController.selectedIndex = (NSUInteger)targetTabIndex;
        }
    };
    vc.modalPresentationStyle = UIModalPresentationCustom;
    vc.transitioningDelegate = self.nowPlayingTransition;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)presentAuthFlow {
    SPAuthWelcomeViewController *welcome = [[SPAuthWelcomeViewController alloc] initWithContext:SPAuthPresentationContextModal];
    SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:welcome];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self) weakSelf = self;
    [self presentViewController:nav animated:YES completion:^{
        if (weakSelf.drawerOpen) {
            [weakSelf closeSideDrawerAnimated:NO completion:nil];
        }
    }];
}

@end
