//
//  SPUserProfileViewController.m
//  Spotify
//
//  个人与好友主页：自定义头像上传、GitHub 风格头像右下角状态徽标、互关统计、正在播放卡片与播放隐私设置。
//

#import "SPUserProfileViewController.h"
#import "SPSocialAPIClient.h"
#import "SPSocialManager.h"
#import "SPStatusEditorSheet.h"
#import "SPBottomSheetController.h"
#import "SPImageCropViewController.h"
#import "SPChatViewController.h"
#import "SPFriendsHubViewController.h"
#import "SPListenRoomViewController.h"
#import "SPAuthService.h"
#import "SPPlayerService.h"
#import "SPLibraryStore.h"
#import "SPHistoryStore.h"
#import "SPDetailViewController.h"
#import "SPGradientView.h"
#import "SPScaleButton.h"
#import "SPToggleSwitch.h"
#import "SPHaptics.h"
#import "SPToast.h"
#import <PhotosUI/PhotosUI.h>
#import <SDWebImage/UIImageView+WebCache.h>

typedef NS_ENUM(NSInteger, SPProfilePickMode) {
    SPProfilePickModeAvatar = 0,
    SPProfilePickModeBanner = 1,
};

#pragma mark - SPProfilePrivacySheet (Redesigned Visibility & Hide-Status Sheet)

@interface SPProfilePrivacySheet : UIViewController
@property (nonatomic, copy) NSString *selectedVisibility;
@property (nonatomic, assign) BOOL incognitoOn;
@property (nonatomic, assign) BOOL statusHiddenOn;
@property (nonatomic, copy, nullable) void (^onVisibilityChanged)(NSString *visibility, BOOL incognito);
@property (nonatomic, copy, nullable) void (^onStatusHiddenChanged)(BOOL hidden);

@property (nonatomic, strong) UIView *backdropView;
@property (nonatomic, strong) UIView *sheetView;
@property (nonatomic, copy) NSArray<SPScaleButton *> *visButtons;
@property (nonatomic, copy) NSArray<UIImageView *> *visChecks;
@property (nonatomic, strong) SPToggleSwitch *incogSwitch;
@property (nonatomic, strong) SPToggleSwitch *hideStatusSwitch;
@property (nonatomic, assign) BOOL hasAnimatedIn;
@property (nonatomic, assign) BOOL isDismissing;
@end

@implementation SPProfilePrivacySheet

- (instancetype)initWithVisibility:(NSString *)visibility incognito:(BOOL)incognito statusHidden:(BOOL)statusHidden {
    if (self = [super initWithNibName:nil bundle:nil]) {
        _selectedVisibility = visibility.length > 0 ? [visibility copy] : @"friends";
        _incognitoOn = incognito;
        _statusHiddenOn = statusHidden;
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.overrideUserInterfaceStyle = SPTheme.interfaceStyle;

    _backdropView = [UIView new];
    _backdropView.alpha = 0;
    [_backdropView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissSheet)]];
    [self.view addSubview:_backdropView];
    [_backdropView mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(self.view); }];

    _sheetView = [UIView new];
    _sheetView.backgroundColor = SPTheme.elevatedColor;
    _sheetView.layer.cornerRadius = SPRadiusLG;
    _sheetView.layer.cornerCurve = kCACornerCurveContinuous;
    _sheetView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _sheetView.layer.shadowColor = UIColor.blackColor.CGColor;
    _sheetView.layer.shadowOffset = CGSizeMake(0, 10);
    _sheetView.layer.shadowRadius = 28.0;
    _sheetView.alpha = 0;
    [_sheetView addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)]];
    [self.view addSubview:_sheetView];

    UIView *grabber = [UIView new];
    grabber.backgroundColor = SPTheme.separatorColor;
    grabber.layer.cornerRadius = 2.0;
    [_sheetView addSubview:grabber];

    UILabel *titleLbl = [UILabel new];
    titleLbl.text = NSLocalizedString(@"主页展示与隐私", nil);
    titleLbl.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
    titleLbl.textColor = SPTheme.textPrimaryColor;

    UILabel *subLbl = [UILabel new];
    subLbl.text = NSLocalizedString(@"随时控制好友能否看到你的实时听歌动态与个人状态", nil);
    subLbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
    subLbl.textColor = SPTheme.textSecondaryColor;

    UILabel *sec1Lbl = [UILabel new];
    sec1Lbl.text = NSLocalizedString(@"正在播放可见范围", nil);
    sec1Lbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
    sec1Lbl.textColor = SPTheme.textSecondaryColor;

    NSArray<NSDictionary *> *visOpts = @[
        @{@"key": @"public", @"title": NSLocalizedString(@"所有人可见", nil), @"sub": NSLocalizedString(@"关注你的人及个人主页访客均可看到", nil)},
        @{@"key": @"friends", @"title": NSLocalizedString(@"仅互关好友", nil), @"sub": NSLocalizedString(@"只对互相关注的好友展示当前播放", nil)},
        @{@"key": @"private", @"title": NSLocalizedString(@"仅自己可见", nil), @"sub": NSLocalizedString(@"对其他人完全隐藏播放记录", nil)},
    ];
    NSMutableArray<SPScaleButton *> *btns = [NSMutableArray array];
    NSMutableArray<UIImageView *> *checks = [NSMutableArray array];
    UIStackView *visGroup = [UIStackView new];
    visGroup.axis = UILayoutConstraintAxisVertical;
    visGroup.spacing = 8;

    for (NSInteger i = 0; i < (NSInteger)visOpts.count; i++) {
        NSDictionary *info = visOpts[i];
        SPScaleButton *row = [SPScaleButton buttonWithType:UIButtonTypeCustom];
        row.tag = i;
        row.layer.cornerRadius = SPRadiusMD;
        row.layer.cornerCurve = kCACornerCurveContinuous;
        row.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        [row addTarget:self action:@selector(visOptionTapped:) forControlEvents:UIControlEventTouchUpInside];

        UILabel *t = [UILabel new];
        t.text = info[@"title"];
        t.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
        t.textColor = SPTheme.textPrimaryColor;
        t.userInteractionEnabled = NO;

        UILabel *s = [UILabel new];
        s.text = info[@"sub"];
        s.font = [SPTheme fontOfSize:11 weight:UIFontWeightRegular];
        s.textColor = SPTheme.textSecondaryColor;
        s.userInteractionEnabled = NO;

        UIImageView *chk = [UIImageView new];
        chk.contentMode = UIViewContentModeScaleAspectFit;
        chk.userInteractionEnabled = NO;

        [row addSubview:t];
        [row addSubview:s];
        [row addSubview:chk];

        [chk mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(row).offset(-14);
            make.centerY.equalTo(row);
            make.size.mas_equalTo(CGSizeMake(20, 20));
        }];
        [t mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(row).offset(10);
            make.left.equalTo(row).offset(14);
            make.right.equalTo(chk.mas_left).offset(-10);
        }];
        [s mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(t.mas_bottom).offset(2);
            make.left.right.equalTo(t);
            make.bottom.equalTo(row).offset(-10);
        }];

        [btns addObject:row];
        [checks addObject:chk];
        [visGroup addArrangedSubview:row];
    }
    _visButtons = btns;
    _visChecks = checks;

    UILabel *sec2Lbl = [UILabel new];
    sec2Lbl.text = NSLocalizedString(@"状态与隐身", nil);
    sec2Lbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
    sec2Lbl.textColor = SPTheme.textSecondaryColor;

    UIView *togglesCard = [UIView new];
    togglesCard.backgroundColor = SPTheme.highlightColor;
    togglesCard.layer.cornerRadius = SPRadiusMD;
    togglesCard.layer.cornerCurve = kCACornerCurveContinuous;

    _incogSwitch = [SPToggleSwitch new];
    [_incogSwitch setOn:self.incognitoOn animated:NO];
    [_incogSwitch addTarget:self action:@selector(incogSwitchChanged) forControlEvents:UIControlEventValueChanged];

    _hideStatusSwitch = [SPToggleSwitch new];
    [_hideStatusSwitch setOn:self.statusHiddenOn animated:NO];
    [_hideStatusSwitch addTarget:self action:@selector(hideStatusSwitchChanged) forControlEvents:UIControlEventValueChanged];

    UIView *rowIncog = [self toggleRowWithTitle:NSLocalizedString(@"隐身听歌", nil) subtitle:NSLocalizedString(@"暂时停止向好友共享当前播放歌曲", nil) toggle:_incogSwitch];
    UIView *divider = [UIView new];
    divider.backgroundColor = SPTheme.separatorColor;
    UIView *rowHideSt = [self toggleRowWithTitle:NSLocalizedString(@"隐藏个人状态", nil) subtitle:NSLocalizedString(@"开启后他人无法看到你的状态表情与文案", nil) toggle:_hideStatusSwitch];

    [togglesCard addSubview:rowIncog];
    [togglesCard addSubview:divider];
    [togglesCard addSubview:rowHideSt];
    [rowIncog mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(togglesCard);
    }];
    [divider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(rowIncog.mas_bottom);
        make.left.equalTo(togglesCard).offset(14);
        make.right.equalTo(togglesCard).offset(-14);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [rowHideSt mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(divider.mas_bottom);
        make.left.right.bottom.equalTo(togglesCard);
    }];

    SPScaleButton *doneBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    doneBtn.backgroundColor = SPTheme.selectedChipBackgroundColor;
    doneBtn.layer.cornerRadius = 22.0;
    doneBtn.layer.cornerCurve = kCACornerCurveContinuous;
    [doneBtn setTitle:NSLocalizedString(@"完成", nil) forState:UIControlStateNormal];
    [doneBtn setTitleColor:SPTheme.selectedChipTextColor forState:UIControlStateNormal];
    doneBtn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    [doneBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];
    [doneBtn mas_makeConstraints:^(MASConstraintMaker *make) { make.height.mas_equalTo(44); }];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLbl, subLbl, sec1Lbl, visGroup, sec2Lbl, togglesCard, doneBtn]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    [stack setCustomSpacing:3 afterView:titleLbl];
    [stack setCustomSpacing:16 afterView:subLbl];
    [stack setCustomSpacing:16 afterView:visGroup];
    [stack setCustomSpacing:16 afterView:togglesCard];
    [_sheetView addSubview:stack];

    [_sheetView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.view).offset(12);
        make.right.equalTo(self.view).offset(-12);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideBottom).offset(-8);
    }];
    [grabber mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.sheetView).offset(10);
        make.centerX.equalTo(self.sheetView);
        make.size.mas_equalTo(CGSizeMake(38, 4));
    }];
    [stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(grabber.mas_bottom).offset(16);
        make.left.equalTo(self.sheetView).offset(18);
        make.right.equalTo(self.sheetView).offset(-18);
        make.bottom.equalTo(self.sheetView).offset(-18);
    }];

    [self refreshSelectionVisuals];
}

- (UIView *)toggleRowWithTitle:(NSString *)title subtitle:(NSString *)sub toggle:(SPToggleSwitch *)toggle {
    UIView *row = [UIView new];
    UILabel *t = [UILabel new];
    t.text = title;
    t.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
    t.textColor = SPTheme.textPrimaryColor;
    UILabel *s = [UILabel new];
    s.text = sub;
    s.font = [SPTheme fontOfSize:11 weight:UIFontWeightRegular];
    s.textColor = SPTheme.textSecondaryColor;

    [row addSubview:t];
    [row addSubview:s];
    [row addSubview:toggle];

    [toggle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(row).offset(-14);
        make.centerY.equalTo(row);
        make.size.mas_equalTo(CGSizeMake(51, 31));
    }];
    [t mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(row).offset(12);
        make.left.equalTo(row).offset(14);
        make.right.equalTo(toggle.mas_left).offset(-10);
    }];
    [s mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(t.mas_bottom).offset(2);
        make.left.right.equalTo(t);
        make.bottom.equalTo(row).offset(-12);
    }];
    return row;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshSelectionVisuals];
    }
}

- (void)refreshSelectionVisuals {
    NSArray<NSString *> *keys = @[@"public", @"friends", @"private"];
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.backdropView.backgroundColor = [UIColor colorWithWhite:0 alpha:(isLight ? 0.34 : 0.54)];
    self.sheetView.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.sheetView.layer.shadowOpacity = isLight ? 0.16f : 0.42f;
    UIColor *accent = [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc];
    for (NSInteger i = 0; i < (NSInteger)self.visButtons.count; i++) {
        BOOL sel = [keys[i] isEqualToString:self.selectedVisibility];
        SPScaleButton *btn = self.visButtons[i];
        UIImageView *chk = self.visChecks[i];
        btn.backgroundColor = sel ? [accent colorWithAlphaComponent:(isLight ? 0.10 : 0.15)] : SPTheme.highlightColor;
        btn.layer.borderColor = sel ? [accent colorWithAlphaComponent:0.55].CGColor : [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
        chk.image = [SPTheme symbol:(sel ? @"checkmark.circle.fill" : @"circle") size:20 weight:(sel ? UIImageSymbolWeightSemibold : UIImageSymbolWeightRegular)];
        chk.tintColor = sel ? accent : SPTheme.textTertiaryColor;
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.view];
    CGPoint v = [pan velocityInView:self.view];
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.sheetView.transform = CGAffineTransformMakeTranslation(0, t.y >= 0 ? t.y : t.y * 0.14);
        self.backdropView.alpha = 1.0 - MIN(MAX(t.y / 180.0, 0.0), 1.0) * 0.45;
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (t.y > 68 || v.y > 650) {
            [self dismissSheet];
        } else {
            [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
                self.sheetView.transform = CGAffineTransformIdentity;
                self.backdropView.alpha = 1.0;
            } completion:nil];
        }
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.hasAnimatedIn) return;
    self.hasAnimatedIn = YES;
    self.sheetView.transform = CGAffineTransformMakeTranslation(0, 260);
    [UIView animateWithDuration:0.30 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0.2 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.backdropView.alpha = 1.0;
        self.sheetView.alpha = 1.0;
        self.sheetView.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)visOptionTapped:(UIButton *)sender {
    NSArray<NSString *> *keys = @[@"public", @"friends", @"private"];
    if (sender.tag < 0 || sender.tag >= (NSInteger)keys.count) return;
    [SPHaptics selection];
    self.selectedVisibility = keys[sender.tag];
    [self refreshSelectionVisuals];
    if (self.onVisibilityChanged) self.onVisibilityChanged(self.selectedVisibility, self.incogSwitch.isOn);
}

- (void)incogSwitchChanged {
    [SPHaptics selection];
    self.incognitoOn = self.incogSwitch.isOn;
    if (self.onVisibilityChanged) self.onVisibilityChanged(self.selectedVisibility, self.incognitoOn);
}

- (void)hideStatusSwitchChanged {
    [SPHaptics selection];
    self.statusHiddenOn = self.hideStatusSwitch.isOn;
    if (self.onStatusHiddenChanged) self.onStatusHiddenChanged(self.statusHiddenOn);
}

- (void)dismissSheet {
    if (self.isDismissing) return;
    self.isDismissing = YES;
    [SPHaptics light];
    [UIView animateWithDuration:0.20 animations:^{
        self.backdropView.alpha = 0;
        self.sheetView.alpha = 0;
        self.sheetView.transform = CGAffineTransformMakeTranslation(0, 180);
    } completion:^(BOOL finished) {
        [self dismissViewControllerAnimated:NO completion:nil];
    }];
}

@end

#pragma mark - SPUserProfileViewController

@interface SPUserProfileViewController () <PHPickerViewControllerDelegate, UIScrollViewDelegate>
@property (nonatomic, copy, nullable) NSString *targetUserId;
@property (nonatomic, strong, nullable) SPSocialUser *user;
@property (nonatomic, assign) SPProfilePickMode activePickMode;
@property (nonatomic, assign) BOOL hasCustomBannerImage;
@property (nonatomic, assign) CGFloat bannerTopLuminance;

@property (nonatomic, strong) SPGradientView *ambientView;
@property (nonatomic, strong) UIView *navBannerAuraWrap;
@property (nonatomic, strong) UIImageView *navBannerAuraView;
@property (nonatomic, strong) SPGradientView *navBannerScrim;
@property (nonatomic, strong) CAGradientLayer *navBannerAuraMask;
@property (nonatomic, strong) UIView *navBar;
@property (nonatomic, strong) UIView *navSolidOverlay;
@property (nonatomic, strong) UIView *navBarSeparator;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *scrollContentView;
@property (nonatomic, strong) UIView *bannerContainerView;
@property (nonatomic, strong) UIImageView *bannerImageView;
@property (nonatomic, strong) MASConstraint *bannerTopConstraint;
@property (nonatomic, strong) SPGradientView *bannerBottomScrim;
@property (nonatomic, strong) UILabel *navTitleLabel;
@property (nonatomic, strong) SPScaleButton *backNavButton;

@property (nonatomic, strong) UIView *avatarWrap;
@property (nonatomic, strong) UIControl *avatarButton;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UIView *avatarStatusBadge;
@property (nonatomic, strong) UILabel *avatarStatusEmojiLabel;
@property (nonatomic, strong) UIView *onlineDot;

@property (nonatomic, strong) UILabel *nicknameLabel;
@property (nonatomic, strong) UILabel *usernameLabel;
@property (nonatomic, strong) UIButton *inlineStatsButton;
@property (nonatomic, strong) UILabel *bioLabel;
@property (nonatomic, strong) UILabel *statusCaptionLabel;

@property (nonatomic, strong) UIStackView *mainStack;
@property (nonatomic, strong) UIStackView *actionRow;
@property (nonatomic, strong) SPScaleButton *primaryActionBtn;
@property (nonatomic, strong) SPScaleButton *secondaryActionBtn;

@property (nonatomic, strong) UIView *nowPlayingCard;
@property (nonatomic, strong) UIImageView *npCoverView;
@property (nonatomic, strong) UILabel *npBadgeLabel;
@property (nonatomic, strong) UILabel *npTrackLabel;
@property (nonatomic, strong) UILabel *npArtistLabel;
@property (nonatomic, strong) SPScaleButton *npPlayBtn;

@property (nonatomic, strong) UIView *roomBannerCard;
@property (nonatomic, strong) UILabel *roomBannerLabel;

@property (nonatomic, strong) UIView *compatibilityCard;
@property (nonatomic, strong) UILabel *compatScoreLabel;
@property (nonatomic, strong) UILabel *compatSummaryLabel;
@property (nonatomic, strong) UIView *compatBarTrack;
@property (nonatomic, strong) UIView *compatBarFill;
@property (nonatomic, strong) MASConstraint *compatBarWidthRatio;
@property (nonatomic, strong) SPScaleButton *blendBtn;
@property (nonatomic, assign) BOOL didRequestCompatibility;

@property (nonatomic, strong) SPScaleButton *privacyEntryRow;
@property (nonatomic, strong) UILabel *privacySummaryLabel;
@property (nonatomic, strong) UIView *tasteSectionWrap;
@property (nonatomic, strong) UIStackView *tasteItemsStack;
@property (nonatomic, strong) SPScaleButton *statusNavButton;
@property (nonatomic, strong) SPScaleButton *moreButton;
@end

@implementation SPUserProfileViewController

- (instancetype)initWithUserId:(nullable NSString *)userId {
    if (self = [super initWithNibName:nil bundle:nil]) {
        _targetUserId = [userId copy];
    }
    return self;
}

- (instancetype)initWithUser:(SPSocialUser *)user {
    if (self = [super initWithNibName:nil bundle:nil]) {
        _user = user;
        _targetUserId = [user.userId copy];
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (BOOL)isSelfProfile {
    NSString *meId = [SPAuthService shared].currentUser.userId;
    return self.targetUserId.length == 0 || [self.targetUserId isEqualToString:meId];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    [self setupViews];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(socialStateUpdated)
                                                 name:SPSocialStateDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refreshDynamicBorders)
                                                 name:SPThemeDidChangeNotification
                                               object:nil];
    if (self.isSelfProfile && !self.user) {
        self.user = [SPSocialManager shared].meProfile;
    }
    [self renderUser];
    [self fetchLatestProfile];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshDynamicBorders];
    }
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self syncScrollViewBottomInset];
}

- (void)syncScrollViewBottomInset {
    if (!self.scrollView) return;
    // 顶部由 navBar 接管保持 0 inset（保证下拉拉伸数学精确），底部同步 safeAreaInsets.bottom（含 MiniPlayer + TabBar），防止底部内容被遮挡拉不下去
    CGFloat bottomInset = self.view.safeAreaInsets.bottom + 12.0;
    if (fabs(self.scrollView.contentInset.bottom - bottomInset) > 0.5) {
        self.scrollView.contentInset = UIEdgeInsetsMake(0, 0, bottomInset, 0);
        self.scrollView.verticalScrollIndicatorInsets = UIEdgeInsetsMake(0, 0, bottomInset, 0);
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self syncScrollViewBottomInset];
    if (self.navBannerAuraMask && !CGRectIsEmpty(self.navBannerAuraWrap.bounds)) {
        CGFloat totalH = CGRectGetHeight(self.navBannerAuraWrap.bounds);
        CGFloat navH = CGRectGetHeight(self.navBar.bounds);
        CGFloat solidStop = (totalH > 1.0) ? MIN(0.96, MAX(0.70, (navH - 2.0) / totalH)) : 0.85;
        self.navBannerAuraMask.frame = self.navBannerAuraWrap.bounds;
        self.navBannerAuraMask.locations = @[@0.0, @(solidStop), @1.0];
    }
}

+ (nullable UIImage *)blurredTopAuraImageFromBanner:(UIImage *)image outLuminance:(CGFloat *)outLuma {
    if (!image || image.size.width < 2.0 || image.size.height < 2.0) return nil;
    const NSInteger w = 120;
    const NSInteger h = 56;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *prep = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h) format:fmt];
    UIImage *topStrip = [prep imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        // 沿顶边纵向镜像，使导航栏底部像素与下方背景图顶边色彩连续衔接
        CGContextTranslateCTM(c, 0, h);
        CGContextScaleCTM(c, 1.0, -1.0);
        CGFloat fullDrawH = (CGFloat)w * (image.size.height / image.size.width);
        [image drawInRect:CGRectMake(0, 0, w, MAX((CGFloat)h, fullDrawH))];
    }];
    if (!topStrip.CGImage) return topStrip;

    const size_t bytesPerRow = (size_t)w * 4;
    const size_t totalBytes = bytesPerRow * (size_t)h;
    uint8_t *buf = (uint8_t *)calloc(totalBytes, 1);
    uint8_t *tmp = (uint8_t *)calloc(totalBytes, 1);
    if (!buf || !tmp) {
        free(buf);
        free(tmp);
        return topStrip;
    }

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo bitmapInfo = (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big;
    CGContextRef ctx = CGBitmapContextCreate(buf, (size_t)w, (size_t)h, 8, bytesPerRow, cs, bitmapInfo);
    if (!ctx) {
        CGColorSpaceRelease(cs);
        free(buf);
        free(tmp);
        return topStrip;
    }
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), topStrip.CGImage);

    // 3-pass 可分离边缘钳位盒式模糊（数学近似高斯模糊，~0.2ms 同步完成，零闪烁且无暗边）
    const NSInteger rX = 12;
    const NSInteger rY = 10;
    const NSInteger winX = rX * 2 + 1;
    const NSInteger winY = rY * 2 + 1;
    for (int pass = 0; pass < 3; pass++) {
        // Horizontal pass: buf -> tmp
        for (NSInteger y = 0; y < h; y++) {
            uint8_t *rowIn = buf + y * (NSInteger)bytesPerRow;
            uint8_t *rowOut = tmp + y * (NSInteger)bytesPerRow;
            NSInteger sR = 0, sG = 0, sB = 0;
            for (NSInteger k = -rX; k <= rX; k++) {
                NSInteger cx = MIN(w - 1, MAX(0, k));
                sR += rowIn[cx * 4];
                sG += rowIn[cx * 4 + 1];
                sB += rowIn[cx * 4 + 2];
            }
            for (NSInteger x = 0; x < w; x++) {
                rowOut[x * 4] = (uint8_t)(sR / winX);
                rowOut[x * 4 + 1] = (uint8_t)(sG / winX);
                rowOut[x * 4 + 2] = (uint8_t)(sB / winX);
                rowOut[x * 4 + 3] = 255;
                NSInteger remX = MIN(w - 1, MAX(0, x - rX));
                NSInteger addX = MIN(w - 1, MAX(0, x + rX + 1));
                sR += (NSInteger)rowIn[addX * 4] - (NSInteger)rowIn[remX * 4];
                sG += (NSInteger)rowIn[addX * 4 + 1] - (NSInteger)rowIn[remX * 4 + 1];
                sB += (NSInteger)rowIn[addX * 4 + 2] - (NSInteger)rowIn[remX * 4 + 2];
            }
        }
        // Vertical pass: tmp -> buf
        for (NSInteger x = 0; x < w; x++) {
            NSInteger sR = 0, sG = 0, sB = 0;
            for (NSInteger k = -rY; k <= rY; k++) {
                NSInteger cy = MIN(h - 1, MAX(0, k));
                uint8_t *p = tmp + cy * (NSInteger)bytesPerRow + x * 4;
                sR += p[0];
                sG += p[1];
                sB += p[2];
            }
            for (NSInteger y = 0; y < h; y++) {
                uint8_t *outP = buf + y * (NSInteger)bytesPerRow + x * 4;
                outP[0] = (uint8_t)(sR / winY);
                outP[1] = (uint8_t)(sG / winY);
                outP[2] = (uint8_t)(sB / winY);
                outP[3] = 255;
                NSInteger remY = MIN(h - 1, MAX(0, y - rY));
                NSInteger addY = MIN(h - 1, MAX(0, y + rY + 1));
                uint8_t *pRem = tmp + remY * (NSInteger)bytesPerRow + x * 4;
                uint8_t *pAdd = tmp + addY * (NSInteger)bytesPerRow + x * 4;
                sR += (NSInteger)pAdd[0] - (NSInteger)pRem[0];
                sG += (NSInteger)pAdd[1] - (NSInteger)pRem[1];
                sB += (NSInteger)pAdd[2] - (NSInteger)pRem[2];
            }
        }
    }

    if (outLuma) {
        double lumaSum = 0.0;
        NSInteger count = w * h;
        for (NSInteger i = 0; i < count; i++) {
            double r = buf[i * 4] / 255.0;
            double g = buf[i * 4 + 1] / 255.0;
            double b = buf[i * 4 + 2] / 255.0;
            lumaSum += (0.2126 * r + 0.7152 * g + 0.0722 * b);
        }
        *outLuma = (CGFloat)(lumaSum / (double)count);
    }

    CGImageRef outCG = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    free(buf);
    free(tmp);

    if (!outCG) return topStrip;
    UIImage *result = [UIImage imageWithCGImage:outCG];
    CGImageRelease(outCG);
    return result;
}

- (void)refreshDynamicBorders {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    UIColor *bg = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.avatarButton.layer.borderColor = bg.CGColor;
    self.avatarStatusBadge.layer.borderColor = bg.CGColor;
    self.onlineDot.layer.borderColor = bg.CGColor;
    self.secondaryActionBtn.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.privacyEntryRow.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.compatibilityCard.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.roomBannerCard.layer.borderColor = [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.38].CGColor;
    self.bannerBottomScrim.colors = @[[bg colorWithAlphaComponent:0.0], [bg colorWithAlphaComponent:0.55], bg];
    self.navSolidOverlay.backgroundColor = SPTheme.backgroundColor;

    if (isLight) {
        CGFloat topA = (self.bannerTopLuminance < 0.42) ? 0.66 : 0.46;
        CGFloat midA = (self.bannerTopLuminance < 0.42) ? 0.48 : 0.28;
        self.navBannerScrim.colors = @[[UIColor colorWithWhite:1 alpha:topA],
                                       [UIColor colorWithWhite:1 alpha:midA],
                                       [UIColor colorWithWhite:1 alpha:0.0]];
    } else {
        CGFloat topA = (self.bannerTopLuminance > 0.60) ? 0.48 : 0.26;
        CGFloat midA = (self.bannerTopLuminance > 0.60) ? 0.30 : 0.14;
        self.navBannerScrim.colors = @[[UIColor colorWithWhite:0 alpha:topA],
                                       [UIColor colorWithWhite:0 alpha:midA],
                                       [UIColor colorWithWhite:0 alpha:0.0]];
    }
    [self updateNavBarContrastForBanner];
}

- (void)updateNavBarContrastForBanner {
    BOOL hasBanner = self.hasCustomBannerImage;
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    UIColor *bg = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc];

    self.ambientView.hidden = hasBanner;
    self.navBannerAuraWrap.hidden = !hasBanner;
    self.navBar.backgroundColor = UIColor.clearColor;
    if (!hasBanner) {
        self.navSolidOverlay.alpha = 0.0;
        self.navBarSeparator.alpha = 0.0;
        self.navBannerAuraWrap.alpha = 0.0;
    } else {
        [self updateBannerStretchAndNavForOffsetY:self.scrollView.contentOffset.y];
    }

    self.navTitleLabel.textColor = SPTheme.textPrimaryColor;
    self.backNavButton.tintColor = SPTheme.textPrimaryColor;
    self.backNavButton.backgroundColor = UIColor.clearColor;
    self.moreButton.tintColor = SPTheme.textPrimaryColor;
    self.moreButton.backgroundColor = UIColor.clearColor;
    self.statusNavButton.tintColor = SPTheme.textPrimaryColor;
    self.statusNavButton.backgroundColor = UIColor.clearColor;

    self.avatarButton.layer.borderWidth = hasBanner ? 3.0 : 0.0;
    self.avatarButton.layer.borderColor = bg.CGColor;

    [self applyBannerHeaderLayout];
}

- (void)updateBannerStretchAndNavForOffsetY:(CGFloat)offsetY {
    if (!self.hasCustomBannerImage) return;
    // 下拉 (offsetY < 0) 时将背景图顶边锁死在导航栏下沿并随下拉放大拉伸，绝不露出黑色底色
    if (self.bannerTopConstraint) {
        self.bannerTopConstraint.offset = MIN(0.0, offsetY);
    }
    CGFloat baseH = CGRectGetHeight(self.bannerContainerView.bounds);
    if (baseH < 120.0) baseH = 210.0;
    CGFloat solidProgress = MIN(1.0, MAX(0.0, (offsetY - (baseH - 72.0)) / 56.0));
    self.navSolidOverlay.alpha = solidProgress;
    self.navBarSeparator.alpha = solidProgress;
    self.navBannerAuraWrap.alpha = 1.0 - solidProgress;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (self.hasCustomBannerImage) {
        [self updateBannerStretchAndNavForOffsetY:scrollView.contentOffset.y];
    } else {
        CGFloat offsetY = scrollView.contentOffset.y + scrollView.adjustedContentInset.top;
        self.navBarSeparator.alpha = MIN(MAX(offsetY / 24.0, 0.0), 1.0);
    }
}

- (void)applyBannerHeaderLayout {
    if (!self.avatarWrap || !self.scrollContentView || !self.bannerContainerView) return;
    UIView *content = self.scrollContentView;
    if (self.hasCustomBannerImage) {
        [self.avatarWrap mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.centerY.equalTo(self.bannerContainerView.mas_bottom);
            make.left.equalTo(content).offset(SPMarginHorizontal);
            make.size.mas_equalTo(CGSizeMake(88, 88));
        }];
        [self.nicknameLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarWrap.mas_bottom).offset(12);
            make.left.equalTo(content).offset(SPMarginHorizontal);
            make.right.equalTo(content).offset(-SPMarginHorizontal);
        }];
    } else {
        [self.avatarWrap mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(content).offset(14);
            make.left.equalTo(content).offset(SPMarginHorizontal);
            make.size.mas_equalTo(CGSizeMake(88, 88));
        }];
        [self.nicknameLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarWrap).offset(4);
            make.left.equalTo(self.avatarWrap.mas_right).offset(16);
            make.right.equalTo(content).offset(-SPMarginHorizontal);
        }];
    }
    [self.view setNeedsLayout];
}

- (void)socialStateUpdated {
    if (self.isSelfProfile && [SPSocialManager shared].meProfile) {
        self.user = [SPSocialManager shared].meProfile;
        [self renderUser];
    }
}

- (void)fetchLatestProfile {
    if (![SPSocialManager shared].isCloudSessionActive) return;
    __weak typeof(self) weakSelf = self;
    if (self.isSelfProfile) {
        [[SPSocialManager shared] refreshProfileAndCounts:^(SPSocialUser *me) {
            if (me) {
                weakSelf.user = me;
                [weakSelf renderUser];
            }
        }];
    } else if (self.targetUserId.length > 0) {
        [[SPSocialAPIClient shared] fetchUserProfileWithId:self.targetUserId completion:^(SPSocialUser *user, NSError *error) {
            if (user && !error) {
                weakSelf.user = user;
                [weakSelf renderUser];
            } else if (error && !weakSelf.user) {
                [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"无法访问该用户主页", nil)];
            }
        }];
    }
}

- (void)setupViews {
    _ambientView = [SPGradientView new];
    _ambientView.colors = @[SPTheme.twilightTopColor, [SPTheme.twilightTopColor colorWithAlphaComponent:0.35], SPTheme.backgroundColor];
    _ambientView.locations = @[@0.0, @0.45, @1.0];
    [self.view addSubview:_ambientView];

    _scrollView = [UIScrollView new];
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.clipsToBounds = YES;
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scrollView.delegate = self;
    [self.view addSubview:_scrollView];

    UIView *content = [UIView new];
    _scrollContentView = content;
    [_scrollView addSubview:content];

    // 背景图容器置于滚动区顶部（16:9），clipsToBounds = NO 允许下拉时背景图向上锚定并流畅缩放拉伸
    _bannerContainerView = [UIView new];
    _bannerContainerView.clipsToBounds = NO;
    [content addSubview:_bannerContainerView];

    _bannerImageView = [UIImageView new];
    _bannerImageView.contentMode = UIViewContentModeScaleAspectFill;
    _bannerImageView.clipsToBounds = YES;
    _bannerImageView.hidden = YES;
    _bannerImageView.userInteractionEnabled = self.isSelfProfile;
    if (self.isSelfProfile) {
        [_bannerImageView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bannerEditTapped)]];
    }
    [_bannerContainerView addSubview:_bannerImageView];

    _bannerBottomScrim = [SPGradientView new];
    _bannerBottomScrim.locations = @[@0.0, @0.6, @1.0];
    _bannerBottomScrim.userInteractionEnabled = NO;
    _bannerBottomScrim.hidden = YES;
    [_bannerContainerView addSubview:_bannerBottomScrim];

    // 灵动岛与导航栏色彩虚化氛围层：提取背景图顶边纵向镜像高斯虚化，并向下羽化 20pt 无缝衔接清晰背景图
    _navBannerAuraWrap = [UIView new];
    _navBannerAuraWrap.userInteractionEnabled = NO;
    _navBannerAuraWrap.hidden = YES;
    [self.view addSubview:_navBannerAuraWrap];

    _navBannerAuraView = [UIImageView new];
    _navBannerAuraView.contentMode = UIViewContentModeScaleToFill;
    _navBannerAuraView.clipsToBounds = YES;
    [_navBannerAuraWrap addSubview:_navBannerAuraView];

    _navBannerScrim = [SPGradientView new];
    _navBannerScrim.locations = @[@0.0, @0.62, @1.0];
    _navBannerScrim.userInteractionEnabled = NO;
    [_navBannerAuraWrap addSubview:_navBannerScrim];

    _navBannerAuraMask = [CAGradientLayer layer];
    _navBannerAuraMask.colors = @[(id)UIColor.whiteColor.CGColor,
                                  (id)UIColor.whiteColor.CGColor,
                                  (id)UIColor.clearColor.CGColor];
    _navBannerAuraMask.locations = @[@0.0, @0.84, @1.0];
    _navBannerAuraWrap.layer.mask = _navBannerAuraMask;

    _navBar = [UIView new];
    [self.view addSubview:_navBar];

    _navSolidOverlay = [UIView new];
    _navSolidOverlay.backgroundColor = SPTheme.backgroundColor;
    _navSolidOverlay.alpha = 0.0;
    _navSolidOverlay.userInteractionEnabled = NO;
    [_navBar addSubview:_navSolidOverlay];

    _navBarSeparator = [UIView new];
    _navBarSeparator.backgroundColor = SPTheme.separatorColor;
    _navBarSeparator.alpha = 0.0;
    [_navBar addSubview:_navBarSeparator];

    _backNavButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_backNavButton sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    _backNavButton.tintColor = SPTheme.textPrimaryColor;
    _backNavButton.layer.cornerRadius = 18.0;
    [_backNavButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [_navBar addSubview:_backNavButton];

    _navTitleLabel = [UILabel new];
    _navTitleLabel.text = self.isSelfProfile ? NSLocalizedString(@"我的主页", nil) : NSLocalizedString(@"个人主页", nil);
    _navTitleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    _navTitleLabel.textColor = SPTheme.textPrimaryColor;
    [_navBar addSubview:_navTitleLabel];

    _moreButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_moreButton sp_setSymbol:@"ellipsis" size:18 weight:UIImageSymbolWeightMedium animated:NO];
    _moreButton.tintColor = SPTheme.textPrimaryColor;
    _moreButton.layer.cornerRadius = 18.0;
    [_moreButton addTarget:self action:@selector(moreTapped) forControlEvents:UIControlEventTouchUpInside];
    [_navBar addSubview:_moreButton];

    _statusNavButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_statusNavButton sp_setSymbol:@"face.smiling" size:18 weight:UIImageSymbolWeightRegular animated:NO];
    _statusNavButton.tintColor = SPTheme.textPrimaryColor;
    _statusNavButton.layer.cornerRadius = 18.0;
    _statusNavButton.hidden = YES;
    _statusNavButton.accessibilityLabel = NSLocalizedString(@"设置个人状态", nil);
    [_statusNavButton addTarget:self action:@selector(statusBadgeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_navBar addSubview:_statusNavButton];

    // Spotify 杂志风左对齐头部：88pt 种子色头像 + 30pt 状态徽标 + 28pt Bold 大标题昵称 + 内联一行统计
    UIView *avatarWrap = [UIView new];
    _avatarWrap = avatarWrap;
    [content addSubview:avatarWrap];

    _avatarButton = [UIControl new];
    _avatarButton.backgroundColor = [SPTheme avatarColorForSeed:@"profile"];
    _avatarButton.layer.cornerRadius = 44.0;
    _avatarButton.layer.cornerCurve = kCACornerCurveCircular;
    _avatarButton.clipsToBounds = YES;
    if (self.isSelfProfile) {
        [_avatarButton addTarget:self action:@selector(avatarTapped) forControlEvents:UIControlEventTouchUpInside];
    }
    [avatarWrap addSubview:_avatarButton];

    _avatarLabel = [UILabel new];
    _avatarLabel.font = [SPTheme fontOfSize:28 weight:UIFontWeightBold];
    _avatarLabel.textAlignment = NSTextAlignmentCenter;
    _avatarLabel.textColor = UIColor.whiteColor;
    _avatarLabel.userInteractionEnabled = NO;
    [_avatarButton addSubview:_avatarLabel];

    _avatarImageView = [UIImageView new];
    _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
    _avatarImageView.clipsToBounds = YES;
    _avatarImageView.userInteractionEnabled = NO;
    _avatarImageView.hidden = YES;
    [_avatarButton addSubview:_avatarImageView];

    // 30pt 头像右下角状态徽标（2pt 描边 + 16pt 表情，本人主页可直接点击修改状态）
    _avatarStatusBadge = [UIView new];
    _avatarStatusBadge.backgroundColor = SPTheme.elevatedColor;
    _avatarStatusBadge.layer.cornerRadius = 15.0;
    _avatarStatusBadge.layer.cornerCurve = kCACornerCurveCircular;
    _avatarStatusBadge.layer.borderWidth = 2.0;
    _avatarStatusBadge.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _avatarStatusBadge.userInteractionEnabled = self.isSelfProfile;
    _avatarStatusBadge.hidden = YES;
    if (self.isSelfProfile) {
        [_avatarStatusBadge addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(statusBadgeTapped)]];
    }
    [avatarWrap addSubview:_avatarStatusBadge];

    _avatarStatusEmojiLabel = [UILabel new];
    _avatarStatusEmojiLabel.font = [UIFont systemFontOfSize:16];
    _avatarStatusEmojiLabel.textAlignment = NSTextAlignmentCenter;
    _avatarStatusEmojiLabel.userInteractionEnabled = NO;
    [_avatarStatusBadge addSubview:_avatarStatusEmojiLabel];

    _onlineDot = [UIView new];
    _onlineDot.layer.cornerRadius = 6.0;
    _onlineDot.layer.borderWidth = 2.0;
    _onlineDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _onlineDot.hidden = self.isSelfProfile;
    [avatarWrap addSubview:_onlineDot];

    _nicknameLabel = [UILabel new];
    _nicknameLabel.font = SPTheme.displayFont;
    _nicknameLabel.textColor = SPTheme.textPrimaryColor;
    _nicknameLabel.textAlignment = NSTextAlignmentNatural;
    _nicknameLabel.numberOfLines = 2;
    [content addSubview:_nicknameLabel];

    _usernameLabel = [UILabel new];
    _usernameLabel.font = [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightMedium];
    _usernameLabel.textColor = SPTheme.textSecondaryColor;
    _usernameLabel.textAlignment = NSTextAlignmentNatural;
    [content addSubview:_usernameLabel];

    _inlineStatsButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _inlineStatsButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    _inlineStatsButton.titleLabel.font = [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightMedium];
    if (self.isSelfProfile) {
        [_inlineStatsButton addTarget:self action:@selector(inlineStatsTapped) forControlEvents:UIControlEventTouchUpInside];
    } else {
        _inlineStatsButton.userInteractionEnabled = NO;
    }
    [content addSubview:_inlineStatsButton];

    _bioLabel = [UILabel new];
    _bioLabel.font = SPTheme.subheadFont;
    _bioLabel.textColor = SPTheme.textSecondaryColor;
    _bioLabel.textAlignment = NSTextAlignmentNatural;
    _bioLabel.numberOfLines = 3;
    _bioLabel.userInteractionEnabled = self.isSelfProfile;
    if (self.isSelfProfile) {
        [_bioLabel addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(promptEditProfile)]];
    }
    [content addSubview:_bioLabel];

    _statusCaptionLabel = [UILabel new];
    _statusCaptionLabel.font = SPTheme.captionFont;
    _statusCaptionLabel.textColor = SPTheme.socialBlueColor;
    _statusCaptionLabel.textAlignment = NSTextAlignmentNatural;
    _statusCaptionLabel.numberOfLines = 1;
    _statusCaptionLabel.userInteractionEnabled = self.isSelfProfile;
    if (self.isSelfProfile) {
        [_statusCaptionLabel addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(statusBadgeTapped)]];
    }

    // Action row (ONLY for viewing other users)
    _primaryActionBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _primaryActionBtn.layer.cornerRadius = SPRadiusLG;
    _primaryActionBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _primaryActionBtn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    [_primaryActionBtn addTarget:self action:@selector(primaryActionTapped) forControlEvents:UIControlEventTouchUpInside];

    _secondaryActionBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _secondaryActionBtn.backgroundColor = SPTheme.elevatedColor;
    _secondaryActionBtn.layer.cornerRadius = SPRadiusLG;
    _secondaryActionBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _secondaryActionBtn.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _secondaryActionBtn.layer.borderColor = SPTheme.separatorColor.CGColor;
    [_secondaryActionBtn setTitleColor:SPTheme.textPrimaryColor forState:UIControlStateNormal];
    _secondaryActionBtn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
    [_secondaryActionBtn addTarget:self action:@selector(secondaryActionTapped) forControlEvents:UIControlEventTouchUpInside];

    _actionRow = [[UIStackView alloc] initWithArrangedSubviews:@[_primaryActionBtn, _secondaryActionBtn]];
    _actionRow.axis = UILayoutConstraintAxisHorizontal;
    _actionRow.distribution = UIStackViewDistributionFillEqually;
    _actionRow.spacing = 10;
    _actionRow.hidden = self.isSelfProfile;
    [_actionRow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(44);
    }];

    // Now Playing Card
    _nowPlayingCard = [UIView new];
    _nowPlayingCard.backgroundColor = SPTheme.elevatedColor;
    _nowPlayingCard.layer.cornerRadius = SPRadiusMD;
    _nowPlayingCard.layer.cornerCurve = kCACornerCurveContinuous;
    _nowPlayingCard.hidden = YES;

    _npCoverView = [UIImageView new];
    _npCoverView.contentMode = UIViewContentModeScaleAspectFill;
    _npCoverView.clipsToBounds = YES;
    _npCoverView.layer.cornerRadius = SPRadiusXS;
    [_nowPlayingCard addSubview:_npCoverView];

    _npBadgeLabel = [UILabel new];
    _npBadgeLabel.font = SPTheme.microFont;
    _npBadgeLabel.textColor = SPTheme.accentColor;
    [_nowPlayingCard addSubview:_npBadgeLabel];

    _npTrackLabel = [UILabel new];
    _npTrackLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    _npTrackLabel.textColor = SPTheme.textPrimaryColor;
    [_nowPlayingCard addSubview:_npTrackLabel];

    _npArtistLabel = [UILabel new];
    _npArtistLabel.font = SPTheme.captionFont;
    _npArtistLabel.textColor = SPTheme.textSecondaryColor;
    [_nowPlayingCard addSubview:_npArtistLabel];

    _npPlayBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_npPlayBtn sp_setSymbol:@"play.circle.fill" size:32 weight:UIImageSymbolWeightRegular animated:NO];
    _npPlayBtn.tintColor = SPTheme.accentColor;
    [_npPlayBtn addTarget:self action:@selector(playSameTrackTapped) forControlEvents:UIControlEventTouchUpInside];
    [_nowPlayingCard addSubview:_npPlayBtn];

    [_npCoverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.equalTo(self.nowPlayingCard).offset(12);
        make.bottom.equalTo(self.nowPlayingCard).offset(-12);
        make.size.mas_equalTo(CGSizeMake(54, 54));
    }];
    [_npPlayBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.nowPlayingCard).offset(-12);
        make.centerY.equalTo(self.nowPlayingCard);
        make.size.mas_equalTo(CGSizeMake(40, 40));
    }];
    [_npBadgeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.npCoverView);
        make.left.equalTo(self.npCoverView.mas_right).offset(12);
        make.right.equalTo(self.npPlayBtn.mas_left).offset(-8);
    }];
    [_npTrackLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.npBadgeLabel.mas_bottom).offset(2);
        make.left.right.equalTo(self.npBadgeLabel);
    }];
    [_npArtistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.npTrackLabel.mas_bottom).offset(2);
        make.left.right.equalTo(self.npBadgeLabel);
    }];

    // Active Listen Together Room Banner
    _roomBannerCard = [UIView new];
    _roomBannerCard.backgroundColor = [SPTheme.socialBlueColor colorWithAlphaComponent:0.14];
    _roomBannerCard.layer.cornerRadius = SPRadiusMD;
    _roomBannerCard.layer.cornerCurve = kCACornerCurveContinuous;
    _roomBannerCard.layer.borderWidth = 1.0;
    _roomBannerCard.layer.borderColor = [SPTheme.socialBlueColor colorWithAlphaComponent:0.38].CGColor;
    _roomBannerCard.hidden = YES;
    [_roomBannerCard addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(joinUserRoomTapped)]];

    _roomBannerLabel = [UILabel new];
    _roomBannerLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
    _roomBannerLabel.textColor = SPTheme.socialBlueColor;
    [_roomBannerCard addSubview:_roomBannerLabel];
    [_roomBannerLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.roomBannerCard).insets(UIEdgeInsetsMake(12, 14, 12, 14));
    }];

    // F3 & F4: 音乐契合度卡片 + 每日 Blend 共享歌单入口（仅他人主页展示）
    _compatibilityCard = [UIView new];
    _compatibilityCard.backgroundColor = SPTheme.elevatedColor;
    _compatibilityCard.layer.cornerRadius = SPRadiusMD;
    _compatibilityCard.layer.cornerCurve = kCACornerCurveContinuous;
    _compatibilityCard.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _compatibilityCard.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _compatibilityCard.hidden = YES;

    UILabel *compatTitle = [UILabel new];
    compatTitle.text = NSLocalizedString(@"音乐品味契合度", nil);
    compatTitle.font = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
    compatTitle.textColor = SPTheme.textSecondaryColor;
    [_compatibilityCard addSubview:compatTitle];

    _compatScoreLabel = [UILabel new];
    _compatScoreLabel.font = [SPTheme monospacedDigitFontOfSize:22 weight:UIFontWeightBold];
    _compatScoreLabel.textColor = SPTheme.socialBlueColor;
    _compatScoreLabel.text = @"--%";
    [_compatibilityCard addSubview:_compatScoreLabel];

    _compatBarTrack = [UIView new];
    _compatBarTrack.backgroundColor = SPTheme.highlightColor;
    _compatBarTrack.layer.cornerRadius = 3.0;
    _compatBarTrack.clipsToBounds = YES;
    [_compatibilityCard addSubview:_compatBarTrack];

    _compatBarFill = [UIView new];
    _compatBarFill.backgroundColor = SPTheme.socialBlueColor;
    _compatBarFill.layer.cornerRadius = 3.0;
    [_compatBarTrack addSubview:_compatBarFill];

    _compatSummaryLabel = [UILabel new];
    _compatSummaryLabel.font = SPTheme.subheadFont;
    _compatSummaryLabel.textColor = SPTheme.textPrimaryColor;
    _compatSummaryLabel.numberOfLines = 2;
    [_compatibilityCard addSubview:_compatSummaryLabel];

    UIButtonConfiguration *blendCfg = [UIButtonConfiguration filledButtonConfiguration];
    blendCfg.title = NSLocalizedString(@"打开今日 Blend 共享歌单", nil);
    blendCfg.image = [SPTheme symbol:@"sparkles" size:13 weight:UIImageSymbolWeightSemibold];
    blendCfg.imagePadding = 6;
    blendCfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    blendCfg.baseBackgroundColor = SPTheme.highlightColor;
    blendCfg.baseForegroundColor = SPTheme.textPrimaryColor;
    blendCfg.contentInsets = NSDirectionalEdgeInsetsMake(9, 14, 9, 14);
    blendCfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *d = [incoming mutableCopy];
        d[NSFontAttributeName] = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
        return d;
    };
    _blendBtn = [SPScaleButton buttonWithConfiguration:blendCfg primaryAction:nil];
    [_blendBtn addTarget:self action:@selector(openBlendPlaylistTapped) forControlEvents:UIControlEventTouchUpInside];
    [_compatibilityCard addSubview:_blendBtn];

    [compatTitle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.equalTo(self.compatibilityCard).offset(14);
    }];
    [_compatScoreLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.compatibilityCard).offset(-14);
        make.centerY.equalTo(compatTitle);
    }];
    [_compatBarTrack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(compatTitle.mas_bottom).offset(10);
        make.left.equalTo(self.compatibilityCard).offset(14);
        make.right.equalTo(self.compatibilityCard).offset(-14);
        make.height.mas_equalTo(6);
    }];
    [_compatBarFill mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.bottom.equalTo(self.compatBarTrack);
        self.compatBarWidthRatio = make.width.equalTo(self.compatBarTrack).multipliedBy(0.5);
    }];
    [_compatSummaryLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.compatBarTrack.mas_bottom).offset(10);
        make.left.right.equalTo(self.compatBarTrack);
    }];
    [_blendBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.compatSummaryLabel.mas_bottom).offset(12);
        make.left.equalTo(self.compatBarTrack);
        make.bottom.equalTo(self.compatibilityCard).offset(-14);
    }];

    // Self-only compact Privacy & Visibility entry row
    _privacyEntryRow = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _privacyEntryRow.backgroundColor = SPTheme.elevatedColor;
    _privacyEntryRow.layer.cornerRadius = SPRadiusMD;
    _privacyEntryRow.layer.cornerCurve = kCACornerCurveContinuous;
    _privacyEntryRow.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    // 隐私设置移入右上角「…」菜单，主页内容区仅保留对他人可见的内容
    _privacyEntryRow.hidden = YES;
    [_privacyEntryRow addTarget:self action:@selector(openPrivacySheet) forControlEvents:UIControlEventTouchUpInside];

    UIImageView *privIcon = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"eye.slash" size:18 weight:UIImageSymbolWeightRegular]];
    privIcon.tintColor = SPTheme.textPrimaryColor;
    privIcon.contentMode = UIViewContentModeScaleAspectFit;
    privIcon.userInteractionEnabled = NO;
    [_privacyEntryRow addSubview:privIcon];

    UILabel *privTitle = [UILabel new];
    privTitle.text = NSLocalizedString(@"展示与隐私", nil);
    privTitle.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
    privTitle.textColor = SPTheme.textPrimaryColor;
    privTitle.userInteractionEnabled = NO;
    [_privacyEntryRow addSubview:privTitle];

    _privacySummaryLabel = [UILabel new];
    _privacySummaryLabel.font = SPTheme.captionFont;
    _privacySummaryLabel.textColor = SPTheme.textSecondaryColor;
    _privacySummaryLabel.userInteractionEnabled = NO;
    [_privacyEntryRow addSubview:_privacySummaryLabel];

    UIImageView *privChev = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"chevron.right" size:13 weight:UIImageSymbolWeightSemibold]];
    privChev.tintColor = SPTheme.textTertiaryColor;
    privChev.userInteractionEnabled = NO;
    [_privacyEntryRow addSubview:privChev];

    [privIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.privacyEntryRow).offset(16);
        make.centerY.equalTo(self.privacyEntryRow);
        make.size.mas_equalTo(CGSizeMake(22, 22));
    }];
    [privChev mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.privacyEntryRow).offset(-14);
        make.centerY.equalTo(self.privacyEntryRow);
        make.size.mas_equalTo(CGSizeMake(10, 14));
    }];
    [privTitle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.privacyEntryRow).offset(12);
        make.left.equalTo(privIcon.mas_right).offset(12);
        make.right.equalTo(privChev.mas_left).offset(-8);
    }];
    [_privacySummaryLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(privTitle.mas_bottom).offset(2);
        make.left.right.equalTo(privTitle);
        make.bottom.equalTo(self.privacyEntryRow).offset(-12);
    }];

    // 个人音乐品味区（歌单与最近常听，告别下半屏留白）
    _tasteSectionWrap = [UIView new];
    _tasteSectionWrap.hidden = !self.isSelfProfile;
    UILabel *tasteTitle = [UILabel new];
    tasteTitle.text = NSLocalizedString(@"歌单与最近常听", nil);
    tasteTitle.font = SPTheme.title2Font;
    tasteTitle.textColor = SPTheme.textPrimaryColor;
    [_tasteSectionWrap addSubview:tasteTitle];

    _tasteItemsStack = [UIStackView new];
    _tasteItemsStack.axis = UILayoutConstraintAxisVertical;
    _tasteItemsStack.spacing = 10;
    [_tasteSectionWrap addSubview:_tasteItemsStack];

    [tasteTitle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.tasteSectionWrap);
    }];
    [_tasteItemsStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(tasteTitle.mas_bottom).offset(12);
        make.left.right.bottom.equalTo(self.tasteSectionWrap);
    }];

    _mainStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        _statusCaptionLabel, _actionRow, _nowPlayingCard, _roomBannerCard, _compatibilityCard, _privacyEntryRow, _tasteSectionWrap
    ]];
    _mainStack.axis = UILayoutConstraintAxisVertical;
    _mainStack.spacing = 16;
    [content addSubview:_mainStack];

    // Layout
    [_ambientView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(260);
    }];
    [_navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(48);
    }];
    [_navBannerAuraWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.navBar.mas_bottom).offset(20);
    }];
    [_navBannerAuraView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.navBannerAuraWrap);
    }];
    [_navBannerScrim mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.navBannerAuraWrap);
    }];
    [_navSolidOverlay mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.navBar);
    }];
    [_navBarSeparator mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.navBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [_backNavButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.navBar).offset(6);
        make.bottom.equalTo(self.navBar).offset(-2);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_navTitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.navBar);
        make.centerY.equalTo(self.backNavButton);
    }];
    [_moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.navBar).offset(-6);
        make.centerY.equalTo(self.backNavButton);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_statusNavButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.moreButton.mas_left).offset(-2);
        make.centerY.equalTo(self.backNavButton);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_scrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.navBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
    [content mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.scrollView);
        make.width.equalTo(self.scrollView);
    }];
    [_bannerContainerView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(content);
        make.height.equalTo(content.mas_width).multipliedBy(9.0 / 16.0);
    }];
    [_bannerImageView mas_makeConstraints:^(MASConstraintMaker *make) {
        self.bannerTopConstraint = make.top.equalTo(self.bannerContainerView);
        make.left.right.bottom.equalTo(self.bannerContainerView);
    }];
    [_bannerBottomScrim mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.bannerContainerView);
        make.height.mas_equalTo(68);
    }];
    [_avatarButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(avatarWrap);
    }];
    [_avatarLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.avatarButton);
    }];
    [_avatarImageView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.avatarButton);
    }];
    [_avatarStatusBadge mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(avatarWrap).offset(3);
        make.bottom.equalTo(avatarWrap).offset(3);
        make.size.mas_equalTo(CGSizeMake(30, 30));
    }];
    [_avatarStatusEmojiLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.avatarStatusBadge);
    }];
    [_onlineDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(avatarWrap).offset(2);
        make.bottom.equalTo(avatarWrap).offset(-2);
        make.size.mas_equalTo(CGSizeMake(12, 12));
    }];
    [self refreshDynamicBorders];
    [_usernameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.nicknameLabel.mas_bottom).offset(2);
        make.left.right.equalTo(self.nicknameLabel);
    }];
    [_inlineStatsButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.usernameLabel.mas_bottom).offset(6);
        make.left.right.equalTo(self.nicknameLabel);
        make.height.mas_greaterThanOrEqualTo(22);
    }];
    [_bioLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.greaterThanOrEqualTo(avatarWrap.mas_bottom).offset(14);
        make.top.greaterThanOrEqualTo(self.inlineStatsButton.mas_bottom).offset(12);
        make.left.equalTo(content).offset(SPMarginHorizontal);
        make.right.equalTo(content).offset(-SPMarginHorizontal);
    }];
    [_mainStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.bioLabel.mas_bottom).offset(16);
        make.left.equalTo(content).offset(SPMarginHorizontal);
        make.right.equalTo(content).offset(-SPMarginHorizontal);
        make.bottom.equalTo(content).offset(-32);
    }];
}

- (void)inlineStatsTapped {
    if (!self.isSelfProfile) return;
    [SPHaptics light];
    SPFriendsHubViewController *vc = [SPFriendsHubViewController new];
    vc.initialTab = 1;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)rebuildTasteShowcase {
    for (UIView *v in [self.tasteItemsStack.arrangedSubviews copy]) {
        [self.tasteItemsStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    if (!self.isSelfProfile) {
        self.tasteSectionWrap.hidden = YES;
        return;
    }
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    NSArray<SPPlaylist *> *playlists = [SPLibraryStore shared].userPlaylists;
    NSInteger plLimit = MIN((NSInteger)playlists.count, 3);
    for (NSInteger i = 0; i < plLimit; i++) {
        SPPlaylist *pl = playlists[i];
        UIView *row = [self tasteRowWithItem:pl subtitle:[NSString stringWithFormat:NSLocalizedString(@"自建歌单 · %lu 首", nil), (unsigned long)pl.tracks.count] isTrack:NO index:i];
        [rows addObject:row];
    }
    NSArray<SPTrack *> *recent = [SPHistoryStore shared].recentTracks;
    NSInteger recLimit = MIN((NSInteger)recent.count, 3);
    for (NSInteger i = 0; i < recLimit; i++) {
        SPTrack *t = recent[i];
        UIView *row = [self tasteRowWithItem:t subtitle:[NSString stringWithFormat:NSLocalizedString(@"最近常听 · %@", nil), t.artistNames] isTrack:YES index:i];
        [rows addObject:row];
    }
    self.tasteSectionWrap.hidden = (rows.count == 0);
    for (UIView *r in rows) {
        [self.tasteItemsStack addArrangedSubview:r];
    }
}

- (UIView *)tasteRowWithItem:(id<SPMediaItem>)item subtitle:(NSString *)subtitle isTrack:(BOOL)isTrack index:(NSInteger)idx {
    SPScaleButton *row = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    row.isStatic = YES;
    row.backgroundColor = SPTheme.elevatedColor;
    row.layer.cornerRadius = SPRadiusMD;
    row.layer.cornerCurve = kCACornerCurveContinuous;
    row.tag = (isTrack ? 1000 : 2000) + idx;
    [row addTarget:self action:@selector(tasteRowTapped:) forControlEvents:UIControlEventTouchUpInside];

    UIImageView *cover = [UIImageView new];
    cover.contentMode = UIViewContentModeScaleAspectFill;
    cover.clipsToBounds = YES;
    cover.layer.cornerRadius = SPRadiusXS;
    cover.userInteractionEnabled = NO;
    [cover sp_setCoverWithItem:item];
    [row addSubview:cover];

    UILabel *title = [UILabel new];
    title.text = item.title;
    title.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = SPTheme.textPrimaryColor;
    title.userInteractionEnabled = NO;

    UILabel *sub = [UILabel new];
    sub.text = subtitle;
    sub.font = SPTheme.captionFont;
    sub.textColor = SPTheme.textSecondaryColor;
    sub.userInteractionEnabled = NO;

    UIStackView *ts = [[UIStackView alloc] initWithArrangedSubviews:@[title, sub]];
    ts.axis = UILayoutConstraintAxisVertical;
    ts.spacing = 2;
    ts.userInteractionEnabled = NO;
    [row addSubview:ts];

    UIImageView *chev = [[UIImageView alloc] initWithImage:[SPTheme symbol:(isTrack ? @"play.fill" : @"chevron.right") size:13 weight:UIImageSymbolWeightSemibold]];
    chev.tintColor = SPTheme.textTertiaryColor;
    chev.contentMode = UIViewContentModeScaleAspectFit;
    chev.userInteractionEnabled = NO;
    [chev setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [chev setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:chev];

    [cover mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.equalTo(row).offset(10);
        make.bottom.equalTo(row).offset(-10);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [chev mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(row).offset(-14);
        make.centerY.equalTo(row);
        make.size.mas_equalTo(CGSizeMake(14, 14));
    }];
    [ts mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(cover.mas_right).offset(12);
        make.right.equalTo(chev.mas_left).offset(-10);
        make.centerY.equalTo(row);
    }];
    return row;
}

- (void)tasteRowTapped:(UIButton *)sender {
    [SPHaptics light];
    if (sender.tag >= 2000) {
        NSInteger idx = sender.tag - 2000;
        NSArray<SPPlaylist *> *pls = [SPLibraryStore shared].userPlaylists;
        if (idx >= 0 && idx < (NSInteger)pls.count) {
            SPDetailViewController *vc = [[SPDetailViewController alloc] initWithMediaItem:pls[idx]];
            [self.navigationController pushViewController:vc animated:YES];
        }
    } else if (sender.tag >= 1000) {
        NSInteger idx = sender.tag - 1000;
        NSArray<SPTrack *> *recent = [SPHistoryStore shared].recentTracks;
        if (idx >= 0 && idx < (NSInteger)recent.count) {
            [[SPPlayerService shared] playTracks:recent startIndex:(NSUInteger)idx contextTitle:NSLocalizedString(@"最近常听", nil)];
        }
    }
}

- (void)renderUser {
    SPSocialUser *u = self.user;
    SPUser *authUser = [SPAuthService shared].currentUser;
    NSString *nick = u.nickname.length > 0 ? u.nickname : (self.isSelfProfile ? authUser.nickname : NSLocalizedString(@"用户", nil));
    NSString *handle = u.username.length > 0 ? u.username : (self.isSelfProfile ? authUser.account : @"");
    NSString *seed = u.userId.length > 0 ? u.userId : (handle.length > 0 ? handle : nick);
    self.avatarButton.backgroundColor = [SPTheme avatarColorForSeed:seed];
    self.avatarLabel.text = u ? u.avatarInitial : (authUser.avatarInitial ?: @"U");
    self.nicknameLabel.text = nick;
    self.usernameLabel.text = handle.length > 0 ? [@"@" stringByAppendingString:handle] : @"";

    if (u.bio.length > 0) {
        self.bioLabel.text = u.bio;
        self.bioLabel.textColor = SPTheme.textSecondaryColor;
        self.bioLabel.hidden = NO;
    } else if (self.isSelfProfile) {
        self.bioLabel.text = NSLocalizedString(@"添加简介", nil);
        self.bioLabel.textColor = SPTheme.textTertiaryColor;
        self.bioLabel.hidden = NO;
    } else {
        self.bioLabel.text = nil;
        self.bioLabel.hidden = YES;
    }

    // Custom avatar
    NSString *absAvatar = [SPSocialAPIClient resolvedAbsoluteURLString:u.avatarURL];
    if (absAvatar.length > 0) {
        __weak typeof(self) weakSelf = self;
        [self.avatarImageView sd_setImageWithURL:[NSURL URLWithString:absAvatar]
                                       completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
            weakSelf.avatarImageView.hidden = (image == nil);
        }];
    } else {
        self.avatarImageView.image = nil;
        self.avatarImageView.hidden = YES;
    }

    // Custom header banner
    NSString *absBanner = [SPSocialAPIClient resolvedAbsoluteURLString:u.bannerURL];
    if (absBanner.length > 0) {
        __weak typeof(self) weakSelf = self;
        [self.bannerImageView sd_setImageWithURL:[NSURL URLWithString:absBanner]
                                       completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
            BOOL ok = (image != nil);
            weakSelf.hasCustomBannerImage = ok;
            weakSelf.bannerImageView.hidden = !ok;
            weakSelf.bannerBottomScrim.hidden = !ok;
            if (ok) {
                CGFloat luma = 0.35;
                UIImage *aura = [SPUserProfileViewController blurredTopAuraImageFromBanner:image outLuminance:&luma];
                weakSelf.bannerTopLuminance = luma;
                weakSelf.navBannerAuraView.image = aura;
                [weakSelf refreshDynamicBorders];
            } else {
                weakSelf.navBannerAuraView.image = nil;
                [weakSelf updateNavBarContrastForBanner];
            }
        }];
    } else {
        self.hasCustomBannerImage = NO;
        self.bannerImageView.image = nil;
        self.navBannerAuraView.image = nil;
        self.bannerImageView.hidden = YES;
        self.bannerBottomScrim.hidden = YES;
        [self updateNavBarContrastForBanner];
    }

    // Online dot & GitHub-style avatar corner status badge
    BOOL online = self.isSelfProfile ? [SPSocialManager shared].isRealtimeConnected : u.online;
    self.onlineDot.backgroundColor = online ? SPTheme.socialBlueColor : SPTheme.textTertiaryColor;

    SPSocialStatus *st = u.status;
    BOOL isHiddenStatus = self.isSelfProfile && ([SPSocialManager shared].statusHidden || u.statusHidden);
    BOOL hasStatus = (st && (st.emoji.length > 0 || st.text.length > 0 || st.isBusy));
    self.avatarStatusBadge.hidden = (!hasStatus && !self.isSelfProfile);
    self.avatarStatusBadge.alpha = isHiddenStatus ? 0.52 : 1.0;
    if (hasStatus) {
        self.avatarStatusEmojiLabel.text = isHiddenStatus ? @"👁" : (st.emoji.length > 0 ? st.emoji : (st.isBusy ? @"🔕" : @"💬"));
        self.avatarStatusEmojiLabel.textColor = SPTheme.textPrimaryColor;
        self.avatarStatusBadge.backgroundColor = isHiddenStatus ? SPTheme.highlightColor : (st.isBusy ? SPTheme.socialAmberColor : SPTheme.elevatedColor);
        if (isHiddenStatus) {
            // 状态已隐藏时不再占整行，仅保留头像右下角半透明角标提示自己
            self.statusCaptionLabel.hidden = YES;
        } else {
            NSString *busySuffix = st.isBusy ? NSLocalizedString(@" · 忙碌", nil) : @"";
            self.statusCaptionLabel.text = [NSString stringWithFormat:@"%@%@", st.displayText, busySuffix];
            self.statusCaptionLabel.textColor = st.isBusy ? SPTheme.socialAmberColor : SPTheme.textSecondaryColor;
            self.statusCaptionLabel.hidden = NO;
        }
    } else {
        self.avatarStatusEmojiLabel.text = @"＋";
        self.avatarStatusEmojiLabel.textColor = SPTheme.textSecondaryColor;
        self.avatarStatusBadge.backgroundColor = SPTheme.elevatedColor;
        self.statusCaptionLabel.hidden = YES;
    }

    NSDictionary *numAttrs = @{
        NSFontAttributeName: [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightBold],
        NSForegroundColorAttributeName: SPTheme.textPrimaryColor
    };
    NSDictionary *lblAttrs = @{
        NSFontAttributeName: [SPTheme fontOfSize:13 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: SPTheme.textSecondaryColor
    };
    NSMutableAttributedString *statsAttr = [NSMutableAttributedString new];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld", (long)u.friendsCount] attributes:numAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:NSLocalizedString(@" 好友 · ", nil) attributes:lblAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld", (long)u.followingCount] attributes:numAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:NSLocalizedString(@" 关注 · ", nil) attributes:lblAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld", (long)u.followersCount] attributes:numAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:NSLocalizedString(@" 粉丝", nil) attributes:lblAttrs]];
    [self.inlineStatsButton setAttributedTitle:statsAttr forState:UIControlStateNormal];

    [self rebuildTasteShowcase];

    if (self.isSelfProfile) {
        self.actionRow.hidden = YES;
        NSString *vis = [SPSocialManager shared].nowPlayingVisibility ?: u.nowPlayingVisibility ?: @"friends";
        BOOL incog = [SPSocialManager shared].incognitoListening;
        NSString *visText = [vis isEqualToString:@"public"] ? NSLocalizedString(@"所有人", nil) : ([vis isEqualToString:@"private"] ? NSLocalizedString(@"仅自己", nil) : NSLocalizedString(@"仅互关好友", nil));
        NSString *playPart = incog ? NSLocalizedString(@"隐身听歌中", nil) : [NSString stringWithFormat:NSLocalizedString(@"播放：%@", nil), visText];
        NSString *stPart = isHiddenStatus ? NSLocalizedString(@"个人状态：已隐藏", nil) : NSLocalizedString(@"个人状态：展示中", nil);
        self.privacySummaryLabel.text = [NSString stringWithFormat:@"%@ · %@", playPart, stPart];
    } else {
        self.actionRow.hidden = NO;
        if (u.isFriend) {
            self.primaryActionBtn.backgroundColor = SPTheme.socialVioletFillColor;
            [self.primaryActionBtn setTitle:NSLocalizedString(@"发私聊", nil) forState:UIControlStateNormal];
            [self.primaryActionBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            [self.secondaryActionBtn setTitle:NSLocalizedString(@"✓ 互关好友", nil) forState:UIControlStateNormal];
            self.secondaryActionBtn.hidden = NO;
        } else if (u.isFollowing) {
            self.primaryActionBtn.backgroundColor = SPTheme.highlightColor;
            [self.primaryActionBtn setTitle:NSLocalizedString(@"已关注", nil) forState:UIControlStateNormal];
            [self.primaryActionBtn setTitleColor:SPTheme.textPrimaryColor forState:UIControlStateNormal];
            self.secondaryActionBtn.hidden = YES;
        } else {
            self.primaryActionBtn.backgroundColor = SPTheme.selectedChipBackgroundColor;
            [self.primaryActionBtn setTitle:(u.isFollowedBy ? NSLocalizedString(@"回关成为好友", nil) : NSLocalizedString(@"关注", nil)) forState:UIControlStateNormal];
            [self.primaryActionBtn setTitleColor:SPTheme.selectedChipTextColor forState:UIControlStateNormal];
            self.secondaryActionBtn.hidden = YES;
        }
    }

    if (u.nowPlaying && u.nowPlaying.track) {
        self.nowPlayingCard.hidden = NO;
        [self.npCoverView sp_setImageWithURLString:u.nowPlaying.track.coverURL placeholderColor:SPTheme.highlightColor];
        self.npBadgeLabel.text = u.nowPlaying.isPlaying ? NSLocalizedString(@"♪ 正在播放", nil) : NSLocalizedString(@"⏸ 最近暂停", nil);
        self.npTrackLabel.text = u.nowPlaying.track.name;
        self.npArtistLabel.text = [u.nowPlaying.track artistNames];
    } else {
        self.nowPlayingCard.hidden = YES;
    }

    if (!self.isSelfProfile && u.activeRoomId.length > 0) {
        self.roomBannerCard.hidden = NO;
        self.roomBannerLabel.text = [NSString stringWithFormat:NSLocalizedString(@"🎧 正在一起听房间「%@」· 点击加入", nil), u.activeRoomName ?: NSLocalizedString(@"一起听", nil)];
    } else {
        self.roomBannerCard.hidden = YES;
    }

    if (!self.isSelfProfile && u.userId.length > 0 && !self.didRequestCompatibility) {
        self.didRequestCompatibility = YES;
        [self loadCompatibilityForUserId:u.userId];
    }
}

- (void)loadCompatibilityForUserId:(NSString *)uid {
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchCompatibilityWithUserId:uid completion:^(NSDictionary *compat, NSError *error) {
        if (!weakSelf || error || !compat) return;
        NSInteger score = [compat[@"score"] respondsToSelector:@selector(integerValue)] ? [compat[@"score"] integerValue] : 60;
        NSString *summary = [compat[@"summary"] isKindOfClass:NSString.class] ? compat[@"summary"] : NSLocalizedString(@"品味各有千秋，适合一起探索新歌", nil);
        weakSelf.compatibilityCard.hidden = NO;
        weakSelf.compatScoreLabel.text = [NSString stringWithFormat:@"%ld%%", (long)score];
        weakSelf.compatSummaryLabel.text = summary;
        CGFloat ratio = MIN(1.0, MAX(0.08, score / 100.0));
        [weakSelf.compatBarWidthRatio uninstall];
        [weakSelf.compatBarFill mas_updateConstraints:^(MASConstraintMaker *make) {
            weakSelf.compatBarWidthRatio = make.width.equalTo(weakSelf.compatBarTrack).multipliedBy(ratio);
        }];
        [weakSelf.compatibilityCard layoutIfNeeded];
    }];
}

- (void)openBlendPlaylistTapped {
    if (!self.user || self.user.userId.length == 0) return;
    [SPHaptics medium];
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchBlendPlaylistWithUserId:self.user.userId completion:^(NSDictionary *blend, NSError *error) {
        if (error || !blend) {
            [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"生成 Blend 歌单失败", nil)];
            return;
        }
        NSArray *rawTracks = [blend[@"tracks"] isKindOfClass:NSArray.class] ? blend[@"tracks"] : @[];
        NSMutableArray<SPTrack *> *tracks = [NSMutableArray array];
        for (id item in rawTracks) {
            SPTrack *t = SPSocialTrackFromDictionary([item isKindOfClass:NSDictionary.class] ? item : nil);
            if (t) [tracks addObject:t];
        }
        if (tracks.count == 0) {
            [SPToast showMessage:NSLocalizedString(@"你们各自多收藏几首歌即可生成每日 Blend", nil)];
            return;
        }
        SPPlaylist *pl = [SPPlaylist new];
        pl.identifier = [blend[@"id"] isKindOfClass:NSString.class] ? blend[@"id"] : @"blend_daily";
        pl.name = [blend[@"title"] isKindOfClass:NSString.class] ? blend[@"title"] : NSLocalizedString(@"每日 Blend", nil);
        pl.desc = [blend[@"subtitle"] isKindOfClass:NSString.class] ? blend[@"subtitle"] : NSLocalizedString(@"每日自动融合两人口味", nil);
        pl.creatorName = NSLocalizedString(@"Blend · 每日更新", nil);
        pl.coverURL = tracks.firstObject.coverURL;
        pl.tracks = tracks;
        SPDetailViewController *detail = [[SPDetailViewController alloc] initWithMediaItem:pl];
        [weakSelf.navigationController pushViewController:detail animated:YES];
    }];
}

- (void)presentShareProfileQR {
    SPSocialUser *u = self.user;
    if (!u || u.username.length == 0) return;
    NSString *inviteURL = [SPSocialAPIClient inviteURLForUsername:u.username];
    UIPasteboard.generalPasteboard.string = inviteURL;
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController confirmSheetWithTitle:[NSString stringWithFormat:NSLocalizedString(@"分享 %@ 的主页", nil), u.nickname ?: u.username]
                                                                           subtitle:NSLocalizedString(@"好友扫码或打开链接即可直达你的音乐主页并互相关注", nil)
                                                                         headerIcon:@"qrcode"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                      highlightCode:[NSString stringWithFormat:@"@%@", u.username]
                                                                       primaryTitle:NSLocalizedString(@"系统分享链接", nil)
                                                                        destructive:NO
                                                                             action:^{
        UIActivityViewController *act = [[UIActivityViewController alloc] initWithActivityItems:@[
            [NSString stringWithFormat:NSLocalizedString(@"来和我一起听歌吧！%@ 的主页：%@", nil), u.nickname ?: u.username, inviteURL]
        ] applicationActivities:nil];
        [SPTheme configurePopoverForViewController:act sourceView:weakSelf.moreButton presentingVC:weakSelf];
        [weakSelf presentViewController:act animated:YES completion:nil];
    }];
    sheet.qrContentURL = inviteURL;
    [sheet presentFrom:self];
}

#pragma mark - Actions

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)avatarTapped {
    if (!self.isSelfProfile) return;
    [SPHaptics light];
    // 未上传自定义头像时，点头像直达相册选图并进入裁剪；已有头像时提供「更换照片 / 恢复默认」
    if (self.user.avatarURL.length == 0) {
        [self openPhotoPickerForMode:SPProfilePickModeAvatar];
        return;
    }
    __weak typeof(self) weakSelf = self;
    SPBottomSheetOption *pickOpt = [SPBottomSheetOption optionWithIcon:@"photo.on.rectangle.angled"
                                                             iconColor:SPTheme.socialBlueColor
                                                                 title:NSLocalizedString(@"从相册选择并裁剪头像", nil)
                                                              subtitle:nil
                                                              selected:NO
                                                                action:^{
        [weakSelf openPhotoPickerForMode:SPProfilePickModeAvatar];
    }];
    SPBottomSheetOption *resetOpt = [SPBottomSheetOption optionWithIcon:@"arrow.counterclockwise"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:NSLocalizedString(@"恢复默认首字母头像", nil)
                                                               subtitle:nil
                                                               selected:NO
                                                                 action:^{
        [[SPSocialAPIClient shared] deleteAvatarWithCompletion:^(SPSocialUser *updated, NSError *err) {
            if (err) { [SPToast showMessage:err.localizedDescription]; return; }
            weakSelf.user = updated;
            [weakSelf renderUser];
            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
            [SPToast showMessage:NSLocalizedString(@"已恢复默认头像", nil)];
        }];
    }];
    resetOpt.destructive = YES;
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"更换头像", nil)
                                                                           subtitle:nil
                                                                         headerIcon:@"person.crop.circle"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:@[pickOpt, resetOpt]];
    [sheet presentFrom:self];
}

- (void)bannerEditTapped {
    if (!self.isSelfProfile) return;
    [SPHaptics light];
    if (self.user.bannerURL.length == 0) {
        [self openPhotoPickerForMode:SPProfilePickModeBanner];
        return;
    }
    __weak typeof(self) weakSelf = self;
    SPBottomSheetOption *pickOpt = [SPBottomSheetOption optionWithIcon:@"photo.on.rectangle.angled"
                                                             iconColor:SPTheme.socialBlueColor
                                                                 title:NSLocalizedString(@"从相册选择并裁剪背景", nil)
                                                              subtitle:NSLocalizedString(@"覆盖头像后方的主页顶部区域", nil)
                                                              selected:NO
                                                                action:^{
        [weakSelf openPhotoPickerForMode:SPProfilePickModeBanner];
    }];
    SPBottomSheetOption *resetOpt = [SPBottomSheetOption optionWithIcon:@"arrow.counterclockwise"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:NSLocalizedString(@"恢复默认渐变背景", nil)
                                                               subtitle:nil
                                                               selected:NO
                                                                 action:^{
        [[SPSocialAPIClient shared] deleteBannerWithCompletion:^(SPSocialUser *updated, NSError *err) {
            if (err) { [SPToast showMessage:err.localizedDescription]; return; }
            weakSelf.user = updated;
            [weakSelf renderUser];
            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
            [SPToast showMessage:NSLocalizedString(@"已恢复默认背景", nil)];
        }];
    }];
    resetOpt.destructive = YES;
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"主页顶部背景", nil)
                                                                           subtitle:nil
                                                                         headerIcon:@"photo"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:@[pickOpt, resetOpt]];
    [sheet presentFrom:self];
}

- (void)openPhotoPickerForMode:(SPProfilePickMode)mode {
    self.activePickMode = mode;
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.selectionLimit = 1;
    config.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    SPProfilePickMode pickMode = self.activePickMode;
    PHPickerResult *first = results.firstObject;
    __weak typeof(self) weakSelf = self;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!first || ![first.itemProvider canLoadObjectOfClass:UIImage.class]) return;
        [first.itemProvider loadObjectOfClass:UIImage.class completionHandler:^(__kindof id<NSItemProviderReading> object, NSError *error) {
            UIImage *img = [object isKindOfClass:UIImage.class] ? (UIImage *)object : nil;
            if (!img) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                SPImageCropShape shape = (pickMode == SPProfilePickModeBanner) ? SPImageCropShapeBanner : SPImageCropShapeCircle;
                SPImageCropViewController *cropVC = [[SPImageCropViewController alloc] initWithImage:img shape:shape completion:^(UIImage *cropped, NSData *jpegData) {
                    if (!jpegData) return;
                    if (pickMode == SPProfilePickModeBanner) {
                        [SPToast showMessage:NSLocalizedString(@"正在上传主页背景...", nil)];
                        [[SPSocialAPIClient shared] uploadBannerImageData:jpegData mimeType:@"image/jpeg" completion:^(SPSocialUser *updated, NSError *upErr) {
                            if (upErr || !updated) {
                                [SPToast showMessage:upErr.localizedDescription ?: NSLocalizedString(@"背景上传失败", nil)];
                                return;
                            }
                            strongSelf.user = updated;
                            [strongSelf renderUser];
                            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
                            [SPToast showMessage:NSLocalizedString(@"主页背景已更新", nil)];
                        }];
                    } else {
                        [SPToast showMessage:NSLocalizedString(@"正在上传头像...", nil)];
                        [[SPSocialAPIClient shared] uploadAvatarImageData:jpegData mimeType:@"image/jpeg" completion:^(SPSocialUser *updated, NSError *upErr) {
                            if (upErr || !updated) {
                                [SPToast showMessage:upErr.localizedDescription ?: NSLocalizedString(@"头像上传失败", nil)];
                                return;
                            }
                            strongSelf.user = updated;
                            [strongSelf renderUser];
                            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
                            [SPToast showMessage:NSLocalizedString(@"头像已更新", nil)];
                        }];
                    }
                }];
                [strongSelf presentViewController:cropVC animated:YES completion:nil];
            });
        }];
    }];
}

- (void)statusBadgeTapped {
    if (!self.isSelfProfile) return;
    [SPHaptics light];
    __weak typeof(self) weakSelf = self;
    [SPStatusEditorSheet presentFrom:self currentStatus:self.user.status completion:^(SPSocialStatus *status) {
        weakSelf.user.status = status;
        [weakSelf renderUser];
    }];
}

- (void)primaryActionTapped {
    [SPHaptics light];
    if (self.isSelfProfile || !self.user) return;
    __weak typeof(self) weakSelf = self;
    if (self.user.isFriend) {
        [[SPSocialAPIClient shared] openConversationWithPeerId:self.user.userId completion:^(SPSocialConversation *conv, NSError *error) {
            if (error || !conv) {
                [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"无法打开私聊", nil)];
                return;
            }
            SPChatViewController *chatVC = [[SPChatViewController alloc] initWithConversation:conv];
            [weakSelf.navigationController pushViewController:chatVC animated:YES];
        }];
    } else if (self.user.isFollowing) {
        [self confirmUnfollow];
    } else {
        [[SPSocialAPIClient shared] followUserId:self.user.userId completion:^(BOOL isFollowing, BOOL isFriend, NSString *msg, NSError *error) {
            if (error) { [SPToast showMessage:error.localizedDescription]; return; }
            [SPToast showMessage:msg ?: (isFriend ? NSLocalizedString(@"已互关成为好友", nil) : NSLocalizedString(@"关注成功", nil))];
            [weakSelf fetchLatestProfile];
            [[SPSocialManager shared] refreshFriendsAndActivity:nil];
            [[SPSocialManager shared] refreshProfileAndCounts:nil];
        }];
    }
}

- (void)secondaryActionTapped {
    [SPHaptics light];
    if (self.isSelfProfile || !self.user) return;
    if (self.user.isFriend) {
        __weak typeof(self) weakSelf = self;
        SPBottomSheetOption *removeFriendOpt = [SPBottomSheetOption optionWithIcon:@"person.badge.minus"
                                                                         iconColor:SPTheme.dangerColor
                                                                             title:NSLocalizedString(@"删除好友", nil)
                                                                          subtitle:NSLocalizedString(@"双向解除好友关系，不拉黑，之后仍可重新关注", nil)
                                                                          selected:NO
                                                                            action:^{ [weakSelf confirmRemoveFriend]; }];
        removeFriendOpt.destructive = YES;
        SPBottomSheetOption *unfollowOpt = [SPBottomSheetOption optionWithIcon:@"person.crop.circle.badge.minus"
                                                                     iconColor:SPTheme.textSecondaryColor
                                                                         title:NSLocalizedString(@"仅取消关注", nil)
                                                                      subtitle:NSLocalizedString(@"仅取消我对 TA 的关注", nil)
                                                                      selected:NO
                                                                        action:^{ [weakSelf confirmUnfollow]; }];
        SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:self.user.nickname ?: NSLocalizedString(@"好友关系", nil)
                                                                               subtitle:NSLocalizedString(@"选择要调整的好友关系", nil)
                                                                             headerIcon:@"person.2"
                                                                        headerIconColor:SPTheme.socialBlueColor
                                                                                options:@[removeFriendOpt, unfollowOpt]];
        [sheet presentFrom:self];
    } else if (self.user.isFollowing) {
        [self confirmUnfollow];
    }
}

- (void)confirmRemoveFriend {
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController confirmSheetWithTitle:NSLocalizedString(@"删除好友", nil)
                                                                           subtitle:[NSString stringWithFormat:NSLocalizedString(@"删除 %@ 后将解除双方互关好友关系，但不会拉黑对方，后续仍可随时重新关注。", nil), self.user.nickname ?: NSLocalizedString(@"该用户", nil)]
                                                                         headerIcon:@"person.badge.minus"
                                                                    headerIconColor:SPTheme.dangerColor
                                                                      highlightCode:nil
                                                                       primaryTitle:NSLocalizedString(@"确认删除好友", nil)
                                                                        destructive:YES
                                                                             action:^{
        [[SPSocialAPIClient shared] removeFriendUserId:weakSelf.user.userId completion:^(BOOL success, NSError *error) {
            if (error) { [SPToast showMessage:error.localizedDescription]; return; }
            [SPToast showMessage:NSLocalizedString(@"已删除好友", nil)];
            [weakSelf fetchLatestProfile];
            [[SPSocialManager shared] refreshFriendsAndActivity:nil];
            [[SPSocialManager shared] refreshProfileAndCounts:nil];
        }];
    }];
    [sheet presentFrom:self];
}

- (void)confirmUnfollow {
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController confirmSheetWithTitle:NSLocalizedString(@"取消关注", nil)
                                                                           subtitle:[NSString stringWithFormat:NSLocalizedString(@"取消关注 %@ 后，将同时解除互关好友关系。", nil), self.user.nickname ?: NSLocalizedString(@"该用户", nil)]
                                                                         headerIcon:@"person.badge.minus"
                                                                    headerIconColor:SPTheme.dangerColor
                                                                      highlightCode:nil
                                                                       primaryTitle:NSLocalizedString(@"取消关注", nil)
                                                                        destructive:YES
                                                                             action:^{
        [[SPSocialAPIClient shared] unfollowUserId:weakSelf.user.userId completion:^(BOOL success, NSError *error) {
            if (error) { [SPToast showMessage:error.localizedDescription]; return; }
            [SPToast showMessage:NSLocalizedString(@"已取消关注", nil)];
            [weakSelf fetchLatestProfile];
            [[SPSocialManager shared] refreshFriendsAndActivity:nil];
            [[SPSocialManager shared] refreshProfileAndCounts:nil];
        }];
    }];
    [sheet presentFrom:self];
}

- (void)moreTapped {
    [SPHaptics light];
    if (self.isSelfProfile) {
        __weak typeof(self) weakSelf = self;
        SPBottomSheetOption *editOpt = [SPBottomSheetOption optionWithIcon:@"pencil"
                                                                 iconColor:SPTheme.textPrimaryColor
                                                                     title:NSLocalizedString(@"编辑资料", nil)
                                                                  subtitle:nil
                                                                  selected:NO
                                                                    action:^{ [weakSelf promptEditProfile]; }];
        SPBottomSheetOption *avatarOpt = [SPBottomSheetOption optionWithIcon:@"person.crop.circle"
                                                                   iconColor:SPTheme.textPrimaryColor
                                                                       title:NSLocalizedString(@"更换头像", nil)
                                                                    subtitle:nil
                                                                    selected:NO
                                                                      action:^{ [weakSelf avatarTapped]; }];
        SPBottomSheetOption *bannerOpt = [SPBottomSheetOption optionWithIcon:@"photo"
                                                                   iconColor:SPTheme.textPrimaryColor
                                                                       title:NSLocalizedString(@"更换背景", nil)
                                                                    subtitle:nil
                                                                    selected:NO
                                                                      action:^{ [weakSelf bannerEditTapped]; }];
        SPBottomSheetOption *statusOpt = [SPBottomSheetOption optionWithIcon:@"face.smiling"
                                                                   iconColor:SPTheme.socialBlueColor
                                                                       title:NSLocalizedString(@"个人状态", nil)
                                                                    subtitle:nil
                                                                    selected:NO
                                                                      action:^{ [weakSelf statusBadgeTapped]; }];
        SPBottomSheetOption *privacyOpt = [SPBottomSheetOption optionWithIcon:@"eye.slash"
                                                                    iconColor:SPTheme.textPrimaryColor
                                                                        title:NSLocalizedString(@"展示与隐私", nil)
                                                                     subtitle:self.privacySummaryLabel.text
                                                                     selected:NO
                                                                       action:^{ [weakSelf openPrivacySheet]; }];
        SPBottomSheetOption *qrOpt = [SPBottomSheetOption optionWithIcon:@"qrcode"
                                                               iconColor:SPTheme.socialBlueColor
                                                                   title:NSLocalizedString(@"分享主页二维码", nil)
                                                                subtitle:NSLocalizedString(@"生成好友直达链接与二维码名片", nil)
                                                                selected:NO
                                                                  action:^{ [weakSelf presentShareProfileQR]; }];
        SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"编辑主页", nil)
                                                                               subtitle:nil
                                                                             headerIcon:@"slider.horizontal.3"
                                                                        headerIconColor:SPTheme.textPrimaryColor
                                                                                options:@[editOpt, avatarOpt, bannerOpt, statusOpt, privacyOpt, qrOpt]];
        [sheet presentFrom:self];
        return;
    }
    if (!self.user) return;
    __weak typeof(self) weakSelf = self;
    NSMutableArray<SPBottomSheetOption *> *peerOpts = [NSMutableArray array];
    SPBottomSheetOption *sharePeerQR = [SPBottomSheetOption optionWithIcon:@"qrcode"
                                                                 iconColor:SPTheme.socialBlueColor
                                                                     title:NSLocalizedString(@"分享 TA 的主页链接", nil)
                                                                  subtitle:nil
                                                                  selected:NO
                                                                    action:^{ [weakSelf presentShareProfileQR]; }];
    [peerOpts addObject:sharePeerQR];
    if (self.user.isFriend) {
        SPBottomSheetOption *removeFriendOpt = [SPBottomSheetOption optionWithIcon:@"person.badge.minus"
                                                                         iconColor:SPTheme.dangerColor
                                                                             title:NSLocalizedString(@"删除好友", nil)
                                                                          subtitle:NSLocalizedString(@"解除双向好友关系，不会拉黑对方", nil)
                                                                          selected:NO
                                                                            action:^{ [weakSelf confirmRemoveFriend]; }];
        removeFriendOpt.destructive = YES;
        [peerOpts addObject:removeFriendOpt];
    }
    SPBottomSheetOption *blockOpt = [SPBottomSheetOption optionWithIcon:@"hand.raised.fill"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:NSLocalizedString(@"拉黑该用户", nil)
                                                               subtitle:NSLocalizedString(@"解除好友且彼此不可见", nil)
                                                               selected:NO
                                                                 action:^{
        [[SPSocialAPIClient shared] blockUserId:weakSelf.user.userId completion:^(BOOL ok, NSError *err) {
            if (!err) {
                [SPToast showMessage:NSLocalizedString(@"已拉黑该用户", nil)];
                [[SPSocialManager shared] refreshFriendsAndActivity:nil];
                [[SPSocialManager shared] refreshConversations:nil];
                [[SPSocialManager shared] refreshProfileAndCounts:nil];
                [weakSelf.navigationController popViewControllerAnimated:YES];
            }
        }];
    }];
    blockOpt.destructive = YES;
    [peerOpts addObject:blockOpt];
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:self.user.nickname
                                                                           subtitle:nil
                                                                         headerIcon:@"ellipsis.circle"
                                                                    headerIconColor:SPTheme.textSecondaryColor
                                                                            options:peerOpts];
    [sheet presentFrom:self];
}

- (void)promptEditProfile {
    SPBottomSheetField *nickField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"昵称", nil) initialText:self.user.nickname placeholder:NSLocalizedString(@"输入你的展示昵称", nil)];
    SPBottomSheetField *bioField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"个人简介", nil) initialText:self.user.bio placeholder:NSLocalizedString(@"介绍一下你的音乐品味（最多 200 字）", nil)];

    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"编辑个人资料", nil)
                                                                        subtitle:NSLocalizedString(@"修改后的昵称与简介将实时同步给所有好友", nil)
                                                                      headerIcon:@"pencil"
                                                                 headerIconColor:SPTheme.socialBlueColor
                                                                          fields:@[nickField, bioField]
                                                                    primaryTitle:NSLocalizedString(@"保存资料", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *nick = values.count > 0 ? values[0] : @"";
        NSString *bio = values.count > 1 ? values[1] : @"";
        [[SPSocialAPIClient shared] updateProfileNickname:nick bio:bio completion:^(SPSocialUser *updated, NSError *err) {
            if (err) { [SPToast showMessage:err.localizedDescription]; return; }
            weakSelf.user = updated;
            [weakSelf renderUser];
            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
            [SPToast showMessage:NSLocalizedString(@"资料已更新", nil)];
        }];
    }];
    [sheet presentFrom:self];
}

- (void)openPrivacySheet {
    [SPHaptics light];
    SPSocialManager *mgr = [SPSocialManager shared];
    NSString *vis = mgr.nowPlayingVisibility ?: self.user.nowPlayingVisibility ?: @"friends";
    BOOL incog = mgr.incognitoListening;
    BOOL stHidden = mgr.statusHidden || self.user.statusHidden;

    SPProfilePrivacySheet *sheet = [[SPProfilePrivacySheet alloc] initWithVisibility:vis incognito:incog statusHidden:stHidden];
    __weak typeof(self) weakSelf = self;
    sheet.onVisibilityChanged = ^(NSString *visibility, BOOL incognito) {
        [[SPSocialManager shared] setNowPlayingVisibility:visibility incognito:incognito completion:^(NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"保存失败", nil)];
            } else {
                [weakSelf renderUser];
            }
        }];
    };
    sheet.onStatusHiddenChanged = ^(BOOL hidden) {
        [[SPSocialManager shared] setStatusHidden:hidden completion:^(NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"保存失败", nil)];
            } else {
                weakSelf.user.statusHidden = hidden;
                [weakSelf renderUser];
                [SPToast showMessage:hidden ? NSLocalizedString(@"个人状态已对他人隐藏", nil) : NSLocalizedString(@"个人状态已恢复展示", nil)];
            }
        }];
    };
    [self presentViewController:sheet animated:NO completion:nil];
}

- (void)playSameTrackTapped {
    SPTrack *t = self.user.nowPlaying.track;
    if (!t) return;
    [SPHaptics medium];
    [[SPPlayerService shared] playTracks:@[t] startIndex:0 contextTitle:[NSString stringWithFormat:NSLocalizedString(@"%@ 正在听", nil), self.user.nickname]];
    [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"正在播放「%@」", nil), t.name]];
}

- (void)joinUserRoomTapped {
    if (self.user.activeRoomId.length == 0) return;
    [SPHaptics medium];
    __weak typeof(self) weakSelf = self;
    [[SPSocialManager shared] joinRoomWithId:self.user.activeRoomId inviteCode:nil completion:^(SPSocialRoom *room, NSError *error) {
        if (error || !room) {
            [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"加入房间失败", nil)];
            return;
        }
        [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
    }];
}

@end
