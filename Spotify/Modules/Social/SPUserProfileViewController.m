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
    _backdropView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    _backdropView.alpha = 0;
    [_backdropView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissSheet)]];
    [self.view addSubview:_backdropView];
    [_backdropView mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(self.view); }];

    _sheetView = [UIView new];
    _sheetView.backgroundColor = SPTheme.elevatedColor;
    _sheetView.layer.cornerRadius = SPRadiusLG;
    _sheetView.layer.cornerCurve = kCACornerCurveContinuous;
    _sheetView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _sheetView.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _sheetView.alpha = 0;
    [self.view addSubview:_sheetView];

    UIView *grabber = [UIView new];
    grabber.backgroundColor = SPTheme.separatorColor;
    grabber.layer.cornerRadius = 2.0;
    [_sheetView addSubview:grabber];

    UILabel *titleLbl = [UILabel new];
    titleLbl.text = @"主页展示与隐私";
    titleLbl.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
    titleLbl.textColor = SPTheme.textPrimaryColor;

    UILabel *subLbl = [UILabel new];
    subLbl.text = @"随时控制好友能否看到你的实时听歌动态与个人状态";
    subLbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
    subLbl.textColor = SPTheme.textSecondaryColor;

    UILabel *sec1Lbl = [UILabel new];
    sec1Lbl.text = @"正在播放可见范围";
    sec1Lbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
    sec1Lbl.textColor = SPTheme.textSecondaryColor;

    NSArray<NSDictionary *> *visOpts = @[
        @{@"key": @"public", @"title": @"所有人可见", @"sub": @"关注你的人及个人主页访客均可看到"},
        @{@"key": @"friends", @"title": @"仅互关好友", @"sub": @"只对互相关注的好友展示当前播放"},
        @{@"key": @"private", @"title": @"仅自己可见", @"sub": @"对其他人完全隐藏播放记录"},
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
    sec2Lbl.text = @"状态与隐身";
    sec2Lbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
    sec2Lbl.textColor = SPTheme.textSecondaryColor;

    UIView *togglesCard = [UIView new];
    togglesCard.backgroundColor = SPTheme.highlightColor;
    togglesCard.layer.cornerRadius = SPRadiusMD;
    togglesCard.layer.cornerCurve = kCACornerCurveContinuous;

    _incogSwitch = [SPToggleSwitch new];
    _incogSwitch.onTintColor = SPTheme.socialVioletFillColor;
    [_incogSwitch setOn:self.incognitoOn animated:NO];
    [_incogSwitch addTarget:self action:@selector(incogSwitchChanged) forControlEvents:UIControlEventValueChanged];

    _hideStatusSwitch = [SPToggleSwitch new];
    _hideStatusSwitch.onTintColor = SPTheme.socialVioletFillColor;
    [_hideStatusSwitch setOn:self.statusHiddenOn animated:NO];
    [_hideStatusSwitch addTarget:self action:@selector(hideStatusSwitchChanged) forControlEvents:UIControlEventValueChanged];

    UIView *rowIncog = [self toggleRowWithTitle:@"隐身听歌" subtitle:@"暂时停止向好友共享当前播放歌曲" toggle:_incogSwitch];
    UIView *divider = [UIView new];
    divider.backgroundColor = SPTheme.separatorColor;
    UIView *rowHideSt = [self toggleRowWithTitle:@"隐藏个人状态" subtitle:@"开启后他人无法看到你的状态表情与文案" toggle:_hideStatusSwitch];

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
    doneBtn.backgroundColor = SPTheme.textPrimaryColor;
    doneBtn.layer.cornerRadius = 22.0;
    doneBtn.layer.cornerCurve = kCACornerCurveContinuous;
    [doneBtn setTitle:@"完成" forState:UIControlStateNormal];
    [doneBtn setTitleColor:SPTheme.backgroundColor forState:UIControlStateNormal];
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

- (void)refreshSelectionVisuals {
    NSArray<NSString *> *keys = @[@"public", @"friends", @"private"];
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *violet = [SPTheme.socialVioletColor resolvedColorWithTraitCollection:tc];
    for (NSInteger i = 0; i < (NSInteger)self.visButtons.count; i++) {
        BOOL sel = [keys[i] isEqualToString:self.selectedVisibility];
        SPScaleButton *btn = self.visButtons[i];
        UIImageView *chk = self.visChecks[i];
        btn.backgroundColor = sel ? [violet colorWithAlphaComponent:(isLight ? 0.10 : 0.15)] : SPTheme.highlightColor;
        btn.layer.borderColor = sel ? [violet colorWithAlphaComponent:0.55].CGColor : [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
        chk.image = [SPTheme symbol:(sel ? @"checkmark.circle.fill" : @"circle") size:20 weight:(sel ? UIImageSymbolWeightSemibold : UIImageSymbolWeightRegular)];
        chk.tintColor = sel ? violet : SPTheme.textTertiaryColor;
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

@interface SPUserProfileViewController () <PHPickerViewControllerDelegate>
@property (nonatomic, copy, nullable) NSString *targetUserId;
@property (nonatomic, strong, nullable) SPSocialUser *user;
@property (nonatomic, assign) SPProfilePickMode activePickMode;
@property (nonatomic, assign) BOOL hasCustomBannerImage;

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *bannerImageView;
@property (nonatomic, strong) SPGradientView *bannerTopScrim;
@property (nonatomic, strong) SPGradientView *bannerBottomScrim;
@property (nonatomic, strong) SPScaleButton *bannerEditPill;
@property (nonatomic, strong) UILabel *navTitleLabel;
@property (nonatomic, strong) SPScaleButton *backNavButton;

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

- (void)refreshDynamicBorders {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    UIColor *bg = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc];
    self.avatarStatusBadge.layer.borderColor = bg.CGColor;
    self.onlineDot.layer.borderColor = bg.CGColor;
    self.secondaryActionBtn.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.privacyEntryRow.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.roomBannerCard.layer.borderColor = [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.38].CGColor;
    self.bannerBottomScrim.colors = @[[bg colorWithAlphaComponent:0.0], [bg colorWithAlphaComponent:0.78], bg];
    [self updateNavBarContrastForBanner];
}

- (void)updateNavBarContrastForBanner {
    BOOL overPhoto = self.hasCustomBannerImage;
    UIColor *fg = overPhoto ? UIColor.whiteColor : SPTheme.textPrimaryColor;
    UIColor *pillBg = overPhoto ? [UIColor colorWithWhite:0 alpha:0.32] : UIColor.clearColor;
    self.navTitleLabel.textColor = fg;
    self.backNavButton.tintColor = fg;
    self.backNavButton.backgroundColor = pillBg;
    self.moreButton.tintColor = fg;
    self.moreButton.backgroundColor = pillBg;
    self.statusNavButton.tintColor = fg;
    self.statusNavButton.backgroundColor = pillBg;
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
            }
        }];
    }
}

- (void)setupViews {
    SPGradientView *ambient = [SPGradientView new];
    ambient.colors = @[SPTheme.twilightTopColor, [SPTheme.twilightTopColor colorWithAlphaComponent:0.35], SPTheme.backgroundColor];
    ambient.locations = @[@0.0, @0.45, @1.0];
    [self.view addSubview:ambient];

    // 自定义主页顶部背景图（覆盖头像后的上半区域，搭配上下双层渐隐确保导航与文字清晰可读）
    _bannerImageView = [UIImageView new];
    _bannerImageView.contentMode = UIViewContentModeScaleAspectFill;
    _bannerImageView.clipsToBounds = YES;
    _bannerImageView.hidden = YES;
    [self.view addSubview:_bannerImageView];

    _bannerTopScrim = [SPGradientView new];
    _bannerTopScrim.colors = @[[UIColor colorWithWhite:0 alpha:0.44], [UIColor colorWithWhite:0 alpha:0.0]];
    _bannerTopScrim.locations = @[@0.0, @1.0];
    _bannerTopScrim.userInteractionEnabled = NO;
    _bannerTopScrim.hidden = YES;
    [self.view addSubview:_bannerTopScrim];

    _bannerBottomScrim = [SPGradientView new];
    _bannerBottomScrim.locations = @[@0.0, @0.65, @1.0];
    _bannerBottomScrim.userInteractionEnabled = NO;
    _bannerBottomScrim.hidden = YES;
    [self.view addSubview:_bannerBottomScrim];

    UIView *navBar = [UIView new];
    [self.view addSubview:navBar];

    _backNavButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_backNavButton sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    _backNavButton.tintColor = SPTheme.textPrimaryColor;
    _backNavButton.layer.cornerRadius = 18.0;
    [_backNavButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:_backNavButton];

    _navTitleLabel = [UILabel new];
    _navTitleLabel.text = self.isSelfProfile ? @"我的主页" : @"个人主页";
    _navTitleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    _navTitleLabel.textColor = SPTheme.textPrimaryColor;
    [navBar addSubview:_navTitleLabel];

    _moreButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_moreButton sp_setSymbol:@"ellipsis" size:18 weight:UIImageSymbolWeightMedium animated:NO];
    _moreButton.tintColor = SPTheme.textPrimaryColor;
    _moreButton.layer.cornerRadius = 18.0;
    [_moreButton addTarget:self action:@selector(moreTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:_moreButton];

    _statusNavButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_statusNavButton sp_setSymbol:@"face.smiling" size:18 weight:UIImageSymbolWeightRegular animated:NO];
    _statusNavButton.tintColor = SPTheme.textPrimaryColor;
    _statusNavButton.layer.cornerRadius = 18.0;
    _statusNavButton.hidden = YES;
    _statusNavButton.accessibilityLabel = @"设置个人状态";
    [_statusNavButton addTarget:self action:@selector(statusBadgeTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:_statusNavButton];

    _scrollView = [UIScrollView new];
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:_scrollView];

    UIView *content = [UIView new];
    [_scrollView addSubview:content];

    // Spotify 杂志风左对齐头部：88pt 种子色头像 + 30pt 状态徽标 + 28pt Bold 大标题昵称 + 内联一行统计
    UIView *avatarWrap = [UIView new];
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
    _statusCaptionLabel.textColor = SPTheme.socialVioletColor;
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

    // Self-only compact Privacy & Visibility entry row
    _privacyEntryRow = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _privacyEntryRow.backgroundColor = SPTheme.elevatedColor;
    _privacyEntryRow.layer.cornerRadius = SPRadiusMD;
    _privacyEntryRow.layer.cornerCurve = kCACornerCurveContinuous;
    _privacyEntryRow.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _privacyEntryRow.hidden = !self.isSelfProfile;
    [_privacyEntryRow addTarget:self action:@selector(openPrivacySheet) forControlEvents:UIControlEventTouchUpInside];

    UIImageView *privIcon = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"eye.slash" size:18 weight:UIImageSymbolWeightRegular]];
    privIcon.tintColor = SPTheme.textPrimaryColor;
    privIcon.contentMode = UIViewContentModeScaleAspectFit;
    privIcon.userInteractionEnabled = NO;
    [_privacyEntryRow addSubview:privIcon];

    UILabel *privTitle = [UILabel new];
    privTitle.text = @"展示与隐私";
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
    tasteTitle.text = @"歌单与最近常听";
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
        _statusCaptionLabel, _actionRow, _nowPlayingCard, _roomBannerCard, _privacyEntryRow, _tasteSectionWrap
    ]];
    _mainStack.axis = UILayoutConstraintAxisVertical;
    _mainStack.spacing = 16;
    [content addSubview:_mainStack];

    // Layout
    [ambient mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(260);
    }];
    [_bannerImageView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(252);
    }];
    [_bannerTopScrim mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.bannerImageView);
        make.height.mas_equalTo(108);
    }];
    [_bannerBottomScrim mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.bannerImageView);
        make.height.mas_equalTo(136);
    }];
    [navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(48);
    }];
    [_backNavButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(navBar).offset(10);
        make.bottom.equalTo(navBar).offset(-5);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [_navTitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(navBar);
        make.centerY.equalTo(self.backNavButton);
    }];
    [_moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(navBar).offset(-10);
        make.centerY.equalTo(self.backNavButton);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [_statusNavButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.moreButton.mas_left).offset(-6);
        make.centerY.equalTo(self.backNavButton);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [_scrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
    [content mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.scrollView);
        make.width.equalTo(self.scrollView);
    }];
    [self refreshDynamicBorders];
    [avatarWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(content).offset(14);
        make.left.equalTo(content).offset(SPMarginHorizontal);
        make.size.mas_equalTo(CGSizeMake(88, 88));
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
    [_nicknameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(avatarWrap).offset(4);
        make.left.equalTo(avatarWrap.mas_right).offset(16);
        make.right.equalTo(content).offset(-SPMarginHorizontal);
    }];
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
        UIView *row = [self tasteRowWithItem:pl subtitle:[NSString stringWithFormat:@"自建歌单 · %lu 首", (unsigned long)pl.tracks.count] isTrack:NO index:i];
        [rows addObject:row];
    }
    NSArray<SPTrack *> *recent = [SPHistoryStore shared].recentTracks;
    NSInteger recLimit = MIN((NSInteger)recent.count, 3);
    for (NSInteger i = 0; i < recLimit; i++) {
        SPTrack *t = recent[i];
        UIView *row = [self tasteRowWithItem:t subtitle:[NSString stringWithFormat:@"最近常听 · %@", t.artistNames] isTrack:YES index:i];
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
            [[SPPlayerService shared] playTracks:recent startIndex:(NSUInteger)idx contextTitle:@"最近常听"];
        }
    }
}

- (void)renderUser {
    SPSocialUser *u = self.user;
    SPUser *authUser = [SPAuthService shared].currentUser;
    NSString *nick = u.nickname.length > 0 ? u.nickname : (self.isSelfProfile ? authUser.nickname : @"用户");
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
        self.bioLabel.text = @"添加简介";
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
            weakSelf.bannerTopScrim.hidden = !ok;
            weakSelf.bannerBottomScrim.hidden = !ok;
            [weakSelf updateNavBarContrastForBanner];
        }];
    } else {
        self.hasCustomBannerImage = NO;
        self.bannerImageView.image = nil;
        self.bannerImageView.hidden = YES;
        self.bannerTopScrim.hidden = YES;
        self.bannerBottomScrim.hidden = YES;
        [self updateNavBarContrastForBanner];
    }

    // Online dot & GitHub-style avatar corner status badge
    BOOL online = self.isSelfProfile ? [SPSocialManager shared].isRealtimeConnected : u.online;
    self.onlineDot.backgroundColor = online ? SPTheme.brandGreenColor : SPTheme.textTertiaryColor;

    SPSocialStatus *st = u.status;
    BOOL isHiddenStatus = self.isSelfProfile && ([SPSocialManager shared].statusHidden || u.statusHidden);
    BOOL hasStatus = (st && (st.emoji.length > 0 || st.text.length > 0 || st.isBusy));
    self.avatarStatusBadge.hidden = (!hasStatus && !self.isSelfProfile);
    self.avatarStatusBadge.alpha = isHiddenStatus ? 0.52 : 1.0;
    if (hasStatus) {
        self.avatarStatusEmojiLabel.text = st.emoji.length > 0 ? st.emoji : (st.isBusy ? @"🔕" : @"💬");
        self.avatarStatusEmojiLabel.textColor = SPTheme.textPrimaryColor;
        self.avatarStatusBadge.backgroundColor = st.isBusy ? SPTheme.socialAmberColor : SPTheme.elevatedColor;
        NSString *busySuffix = st.isBusy ? @" · 忙碌" : @"";
        NSString *hiddenSuffix = isHiddenStatus ? @" · 已对他人隐藏" : @"";
        self.statusCaptionLabel.text = [NSString stringWithFormat:@"%@%@%@", st.displayText, busySuffix, hiddenSuffix];
        self.statusCaptionLabel.textColor = isHiddenStatus
            ? SPTheme.textSecondaryColor
            : (st.isBusy ? SPTheme.socialAmberColor : SPTheme.socialVioletColor);
        self.statusCaptionLabel.hidden = NO;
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
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:@" 好友 · " attributes:lblAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld", (long)u.followingCount] attributes:numAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:@" 关注 · " attributes:lblAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld", (long)u.followersCount] attributes:numAttrs]];
    [statsAttr appendAttributedString:[[NSAttributedString alloc] initWithString:@" 粉丝" attributes:lblAttrs]];
    [self.inlineStatsButton setAttributedTitle:statsAttr forState:UIControlStateNormal];

    [self rebuildTasteShowcase];

    if (self.isSelfProfile) {
        self.actionRow.hidden = YES;
        NSString *vis = [SPSocialManager shared].nowPlayingVisibility ?: u.nowPlayingVisibility ?: @"friends";
        BOOL incog = [SPSocialManager shared].incognitoListening;
        NSString *visText = [vis isEqualToString:@"public"] ? @"所有人" : ([vis isEqualToString:@"private"] ? @"仅自己" : @"仅互关好友");
        NSString *playPart = incog ? @"隐身听歌中" : [NSString stringWithFormat:@"播放：%@", visText];
        NSString *stPart = isHiddenStatus ? @"个人状态：已隐藏" : @"个人状态：展示中";
        self.privacySummaryLabel.text = [NSString stringWithFormat:@"%@ · %@", playPart, stPart];
    } else {
        self.actionRow.hidden = NO;
        if (u.isFriend) {
            self.primaryActionBtn.backgroundColor = SPTheme.socialVioletFillColor;
            [self.primaryActionBtn setTitle:@"发私聊" forState:UIControlStateNormal];
            [self.primaryActionBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            [self.secondaryActionBtn setTitle:@"✓ 互关好友" forState:UIControlStateNormal];
            self.secondaryActionBtn.hidden = NO;
        } else if (u.isFollowing) {
            self.primaryActionBtn.backgroundColor = SPTheme.highlightColor;
            [self.primaryActionBtn setTitle:@"已关注" forState:UIControlStateNormal];
            [self.primaryActionBtn setTitleColor:SPTheme.textPrimaryColor forState:UIControlStateNormal];
            self.secondaryActionBtn.hidden = YES;
        } else {
            self.primaryActionBtn.backgroundColor = SPTheme.textPrimaryColor;
            [self.primaryActionBtn setTitle:(u.isFollowedBy ? @"回关成为好友" : @"关注") forState:UIControlStateNormal];
            [self.primaryActionBtn setTitleColor:SPTheme.backgroundColor forState:UIControlStateNormal];
            self.secondaryActionBtn.hidden = YES;
        }
    }

    if (u.nowPlaying && u.nowPlaying.track) {
        self.nowPlayingCard.hidden = NO;
        [self.npCoverView sp_setImageWithURLString:u.nowPlaying.track.coverURL placeholderColor:SPTheme.highlightColor];
        self.npBadgeLabel.text = u.nowPlaying.isPlaying ? @"♪ 正在播放" : @"⏸ 最近暂停";
        self.npTrackLabel.text = u.nowPlaying.track.name;
        self.npArtistLabel.text = [u.nowPlaying.track artistNames];
    } else {
        self.nowPlayingCard.hidden = YES;
    }

    if (!self.isSelfProfile && u.activeRoomId.length > 0) {
        self.roomBannerCard.hidden = NO;
        self.roomBannerLabel.text = [NSString stringWithFormat:@"🎧 正在一起听房间「%@」· 点击加入", u.activeRoomName ?: @"一起听"];
    } else {
        self.roomBannerCard.hidden = YES;
    }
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
                                                             iconColor:SPTheme.accentColor
                                                                 title:@"从相册选择并裁剪头像"
                                                              subtitle:nil
                                                              selected:NO
                                                                action:^{
        [weakSelf openPhotoPickerForMode:SPProfilePickModeAvatar];
    }];
    SPBottomSheetOption *resetOpt = [SPBottomSheetOption optionWithIcon:@"arrow.counterclockwise"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:@"恢复默认首字母头像"
                                                               subtitle:nil
                                                               selected:NO
                                                                 action:^{
        [[SPSocialAPIClient shared] deleteAvatarWithCompletion:^(SPSocialUser *updated, NSError *err) {
            if (err) { [SPToast showMessage:err.localizedDescription]; return; }
            weakSelf.user = updated;
            [weakSelf renderUser];
            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
            [SPToast showMessage:@"已恢复默认头像"];
        }];
    }];
    resetOpt.destructive = YES;
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:@"更换头像"
                                                                           subtitle:nil
                                                                         headerIcon:@"person.crop.circle"
                                                                    headerIconColor:SPTheme.accentColor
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
                                                             iconColor:SPTheme.socialVioletColor
                                                                 title:@"从相册选择并裁剪背景"
                                                              subtitle:@"覆盖头像后方的主页顶部区域"
                                                              selected:NO
                                                                action:^{
        [weakSelf openPhotoPickerForMode:SPProfilePickModeBanner];
    }];
    SPBottomSheetOption *resetOpt = [SPBottomSheetOption optionWithIcon:@"arrow.counterclockwise"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:@"恢复默认渐变背景"
                                                               subtitle:nil
                                                               selected:NO
                                                                 action:^{
        [[SPSocialAPIClient shared] deleteBannerWithCompletion:^(SPSocialUser *updated, NSError *err) {
            if (err) { [SPToast showMessage:err.localizedDescription]; return; }
            weakSelf.user = updated;
            [weakSelf renderUser];
            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
            [SPToast showMessage:@"已恢复默认背景"];
        }];
    }];
    resetOpt.destructive = YES;
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:@"主页顶部背景"
                                                                           subtitle:nil
                                                                         headerIcon:@"photo"
                                                                    headerIconColor:SPTheme.socialVioletColor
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
                        [SPToast showMessage:@"正在上传主页背景..."];
                        [[SPSocialAPIClient shared] uploadBannerImageData:jpegData mimeType:@"image/jpeg" completion:^(SPSocialUser *updated, NSError *upErr) {
                            if (upErr || !updated) {
                                [SPToast showMessage:upErr.localizedDescription ?: @"背景上传失败"];
                                return;
                            }
                            strongSelf.user = updated;
                            [strongSelf renderUser];
                            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
                            [SPToast showMessage:@"主页背景已更新"];
                        }];
                    } else {
                        [SPToast showMessage:@"正在上传头像..."];
                        [[SPSocialAPIClient shared] uploadAvatarImageData:jpegData mimeType:@"image/jpeg" completion:^(SPSocialUser *updated, NSError *upErr) {
                            if (upErr || !updated) {
                                [SPToast showMessage:upErr.localizedDescription ?: @"头像上传失败"];
                                return;
                            }
                            strongSelf.user = updated;
                            [strongSelf renderUser];
                            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
                            [SPToast showMessage:@"头像已更新"];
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
                [SPToast showMessage:error.localizedDescription ?: @"无法打开私聊"];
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
            [SPToast showMessage:msg ?: (isFriend ? @"已互关成为好友" : @"关注成功")];
            [weakSelf fetchLatestProfile];
            [[SPSocialManager shared] refreshFriendsAndActivity:nil];
        }];
    }
}

- (void)secondaryActionTapped {
    [SPHaptics light];
    if (self.isSelfProfile || !self.user) return;
    if (self.user.isFollowing) {
        [self confirmUnfollow];
    }
}

- (void)confirmUnfollow {
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController confirmSheetWithTitle:@"取消关注"
                                                                           subtitle:[NSString stringWithFormat:@"取消关注 %@ 后，将同时解除互关好友关系。", self.user.nickname ?: @"该用户"]
                                                                         headerIcon:@"person.badge.minus"
                                                                    headerIconColor:SPTheme.dangerColor
                                                                      highlightCode:nil
                                                                       primaryTitle:@"取消关注"
                                                                        destructive:YES
                                                                             action:^{
        [[SPSocialAPIClient shared] unfollowUserId:weakSelf.user.userId completion:^(BOOL success, NSError *error) {
            if (error) { [SPToast showMessage:error.localizedDescription]; return; }
            [SPToast showMessage:@"已取消关注"];
            [weakSelf fetchLatestProfile];
            [[SPSocialManager shared] refreshFriendsAndActivity:nil];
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
                                                                     title:@"编辑资料"
                                                                  subtitle:nil
                                                                  selected:NO
                                                                    action:^{ [weakSelf promptEditProfile]; }];
        SPBottomSheetOption *avatarOpt = [SPBottomSheetOption optionWithIcon:@"person.crop.circle"
                                                                   iconColor:SPTheme.textPrimaryColor
                                                                       title:@"更换头像"
                                                                    subtitle:nil
                                                                    selected:NO
                                                                      action:^{ [weakSelf avatarTapped]; }];
        SPBottomSheetOption *bannerOpt = [SPBottomSheetOption optionWithIcon:@"photo"
                                                                   iconColor:SPTheme.textPrimaryColor
                                                                       title:@"更换背景"
                                                                    subtitle:nil
                                                                    selected:NO
                                                                      action:^{ [weakSelf bannerEditTapped]; }];
        SPBottomSheetOption *statusOpt = [SPBottomSheetOption optionWithIcon:@"face.smiling"
                                                                   iconColor:SPTheme.socialVioletColor
                                                                       title:@"个人状态"
                                                                    subtitle:nil
                                                                    selected:NO
                                                                      action:^{ [weakSelf statusBadgeTapped]; }];
        SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:@"编辑主页"
                                                                               subtitle:nil
                                                                             headerIcon:@"slider.horizontal.3"
                                                                        headerIconColor:SPTheme.textPrimaryColor
                                                                                options:@[editOpt, avatarOpt, bannerOpt, statusOpt]];
        [sheet presentFrom:self];
        return;
    }
    if (!self.user) return;
    __weak typeof(self) weakSelf = self;
    SPBottomSheetOption *blockOpt = [SPBottomSheetOption optionWithIcon:@"hand.raised.fill"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:@"拉黑该用户"
                                                               subtitle:@"解除好友且彼此不可见"
                                                               selected:NO
                                                                 action:^{
        [[SPSocialAPIClient shared] blockUserId:weakSelf.user.userId completion:^(BOOL ok, NSError *err) {
            if (!err) {
                [SPToast showMessage:@"已拉黑该用户"];
                [[SPSocialManager shared] refreshFriendsAndActivity:nil];
                [weakSelf.navigationController popViewControllerAnimated:YES];
            }
        }];
    }];
    blockOpt.destructive = YES;
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:self.user.nickname
                                                                           subtitle:nil
                                                                         headerIcon:@"ellipsis.circle"
                                                                    headerIconColor:SPTheme.textSecondaryColor
                                                                            options:@[blockOpt]];
    [sheet presentFrom:self];
}

- (void)promptEditProfile {
    SPBottomSheetField *nickField = [SPBottomSheetField fieldWithLabel:@"昵称" initialText:self.user.nickname placeholder:@"输入你的展示昵称"];
    SPBottomSheetField *bioField = [SPBottomSheetField fieldWithLabel:@"个人简介" initialText:self.user.bio placeholder:@"介绍一下你的音乐品味（最多 200 字）"];

    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:@"编辑个人资料"
                                                                        subtitle:@"修改后的昵称与简介将实时同步给所有好友"
                                                                      headerIcon:@"pencil"
                                                                 headerIconColor:SPTheme.accentColor
                                                                          fields:@[nickField, bioField]
                                                                    primaryTitle:@"保存资料"
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *nick = values.count > 0 ? values[0] : @"";
        NSString *bio = values.count > 1 ? values[1] : @"";
        [[SPSocialAPIClient shared] updateProfileNickname:nick bio:bio completion:^(SPSocialUser *updated, NSError *err) {
            if (err) { [SPToast showMessage:err.localizedDescription]; return; }
            weakSelf.user = updated;
            [weakSelf renderUser];
            [[SPSocialManager shared] applyUpdatedSelfProfile:updated];
            [SPToast showMessage:@"资料已更新"];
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
                [SPToast showMessage:err.localizedDescription ?: @"保存失败"];
            } else {
                [weakSelf renderUser];
            }
        }];
    };
    sheet.onStatusHiddenChanged = ^(BOOL hidden) {
        [[SPSocialManager shared] setStatusHidden:hidden completion:^(NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: @"保存失败"];
            } else {
                weakSelf.user.statusHidden = hidden;
                [weakSelf renderUser];
                [SPToast showMessage:hidden ? @"个人状态已对他人隐藏" : @"个人状态已恢复展示"];
            }
        }];
    };
    [self presentViewController:sheet animated:NO completion:nil];
}

- (void)playSameTrackTapped {
    SPTrack *t = self.user.nowPlaying.track;
    if (!t) return;
    [SPHaptics medium];
    [[SPPlayerService shared] playTracks:@[t] startIndex:0 contextTitle:[NSString stringWithFormat:@"%@ 正在听", self.user.nickname]];
    [SPToast showMessage:[NSString stringWithFormat:@"正在播放「%@」", t.name]];
}

- (void)joinUserRoomTapped {
    if (self.user.activeRoomId.length == 0) return;
    [SPHaptics medium];
    __weak typeof(self) weakSelf = self;
    [[SPSocialManager shared] joinRoomWithId:self.user.activeRoomId inviteCode:nil completion:^(SPSocialRoom *room, NSError *error) {
        if (error || !room) {
            [SPToast showMessage:error.localizedDescription ?: @"加入房间失败"];
            return;
        }
        [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
    }];
}

@end
