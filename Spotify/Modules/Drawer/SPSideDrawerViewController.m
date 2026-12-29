//
//  SPSideDrawerViewController.m
//  Spotify
//

#import "SPSideDrawerViewController.h"
#import "SPUserAvatarButton.h"
#import "SPScaleButton.h"
#import "SPToggleSwitch.h"
#import "SPAuthService.h"
#import "SPSocialManager.h"
#import "SPStatusEditorSheet.h"
#import "SPBottomSheetController.h"
#import "SPLibraryStore.h"
#import "SPHistoryStore.h"
#import "SPPlayerService.h"
#import "SceneDelegate.h"
#import "SPHaptics.h"
#import "SPToast.h"

#pragma mark - Drawer Highlight Row Button

@interface SPDrawerRowButton : SPScaleButton
@end

@implementation SPDrawerRowButton

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    UIColor *target = highlighted ? SPTheme.highlightColor : UIColor.clearColor;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        self.backgroundColor = target;
    } else {
        [UIView animateWithDuration:0.12
                              delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                         animations:^{
            self.backgroundColor = target;
        } completion:nil];
    }
}

@end

#pragma mark - SPSideDrawerViewController

@interface SPSideDrawerViewController () <SPAuthObserver>
@property (nonatomic, strong) SPUserAvatarButton *avatarButton;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *planBadgeLabel;
@property (nonatomic, strong) UIView *avatarStatusBadge;
@property (nonatomic, strong) UILabel *avatarStatusEmojiLabel;
@property (nonatomic, strong) SPScaleButton *statusEntryButton;

@property (nonatomic, strong) UIView *statsCard;
@property (nonatomic, strong) UILabel *likedCountLabel;
@property (nonatomic, strong) UILabel *playlistCountLabel;
@property (nonatomic, strong) UILabel *followedCountLabel;

@property (nonatomic, strong) UILabel *friendsSubtitleLabel;
@property (nonatomic, strong) UILabel *dmSubtitleLabel;
@property (nonatomic, strong) UILabel *dmUnreadBadgeLabel;
@property (nonatomic, strong) UILabel *roomsSubtitleLabel;
@property (nonatomic, strong) UILabel *roomLiveBadgeLabel;
@property (nonatomic, strong) UILabel *historySubtitleLabel;
@property (nonatomic, strong) UILabel *sleepSubtitleLabel;
@property (nonatomic, strong) SPToggleSwitch *themeSwitch;

@property (nonatomic, strong) UIView *footerLoggedInRow;
@property (nonatomic, strong) SPScaleButton *switchAccountButton;
@property (nonatomic, strong) SPScaleButton *logoutInlineButton;
@property (nonatomic, strong) SPScaleButton *authActionButton;
@end

@implementation SPSideDrawerViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [[SPAuthService shared] removeObserver:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.elevatedColor;
    [self setupViews];
    [[SPAuthService shared] addObserver:self];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(reloadStatsAndBadges) name:SPLibraryDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(reloadStatsAndBadges) name:SPHistoryDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(reloadSleepTimerBadge) name:SPPlayerSleepTimerDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(reloadUserState) name:SPAuthUserProfileDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(reloadSocialState) name:SPSocialStateDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(reloadSocialState) name:SPSocialRoomDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(themeDidChange) name:SPThemeDidChangeNotification object:nil];
    [self refreshContent];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshContent];
}

- (void)refreshContent {
    [self reloadUserState];
    [self reloadStatsAndBadges];
    [self reloadSocialState];
    [self reloadSleepTimerBadge];
    [self.themeSwitch setOn:SPTheme.isDarkMode animated:NO];
}

- (void)setupViews {
    UIView *rightBorder = [UIView new];
    rightBorder.backgroundColor = SPTheme.separatorColor;
    [self.view addSubview:rightBorder];

    // 顶部个人资料区
    SPDrawerRowButton *profileCard = [SPDrawerRowButton buttonWithType:UIButtonTypeCustom];
    profileCard.isStatic = YES;
    [profileCard addTarget:self action:@selector(profileTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:profileCard];

    _avatarButton = [[SPUserAvatarButton alloc] initWithDiameter:52];
    _avatarButton.userInteractionEnabled = NO;
    [profileCard addSubview:_avatarButton];

    _nameLabel = [UILabel new];
    _nameLabel.font = SPTheme.title2Font;
    _nameLabel.textColor = SPTheme.textPrimaryColor;
    [profileCard addSubview:_nameLabel];

    _subLabel = [UILabel new];
    _subLabel.font = SPTheme.subheadFont;
    _subLabel.textColor = SPTheme.textSecondaryColor;
    [profileCard addSubview:_subLabel];

    _planBadgeLabel = [UILabel new];
    _planBadgeLabel.font = SPTheme.microFont;
    _planBadgeLabel.textColor = SPTheme.textSecondaryColor;
    _planBadgeLabel.backgroundColor = UIColor.clearColor;
    _planBadgeLabel.textAlignment = NSTextAlignmentCenter;
    _planBadgeLabel.layer.cornerRadius = SPRadiusSM;
    _planBadgeLabel.layer.cornerCurve = kCACornerCurveContinuous;
    _planBadgeLabel.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _planBadgeLabel.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _planBadgeLabel.clipsToBounds = YES;
    [profileCard addSubview:_planBadgeLabel];

    // GitHub 风格头像右下角状态徽标（纯展示当前表情，不拦截头像点击）
    _avatarStatusBadge = [UIView new];
    _avatarStatusBadge.backgroundColor = SPTheme.highlightColor;
    _avatarStatusBadge.layer.cornerRadius = 11.0;
    _avatarStatusBadge.layer.cornerCurve = kCACornerCurveCircular;
    _avatarStatusBadge.layer.borderWidth = 2.0;
    _avatarStatusBadge.layer.borderColor = [SPTheme.elevatedColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _avatarStatusBadge.userInteractionEnabled = NO;
    _avatarStatusBadge.hidden = YES;
    [profileCard addSubview:_avatarStatusBadge];

    _avatarStatusEmojiLabel = [UILabel new];
    _avatarStatusEmojiLabel.font = [UIFont systemFontOfSize:11.5];
    _avatarStatusEmojiLabel.textAlignment = NSTextAlignmentCenter;
    _avatarStatusEmojiLabel.userInteractionEnabled = NO;
    [_avatarStatusBadge addSubview:_avatarStatusEmojiLabel];

    [_avatarStatusEmojiLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.avatarStatusBadge);
    }];

    // 右侧独立个人状态快捷按钮（不占新行、与头像点击物理隔离）
    _statusEntryButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_statusEntryButton sp_setSymbol:@"face.smiling" size:16 weight:UIImageSymbolWeightMedium animated:NO];
    _statusEntryButton.tintColor = SPTheme.textSecondaryColor;
    _statusEntryButton.backgroundColor = SPTheme.highlightColor;
    _statusEntryButton.layer.cornerRadius = 16.0;
    _statusEntryButton.layer.cornerCurve = kCACornerCurveCircular;
    _statusEntryButton.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _statusEntryButton.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _statusEntryButton.accessibilityLabel = NSLocalizedString(@"设置个人状态", nil);
    [_statusEntryButton addTarget:self action:@selector(statusPillTapped) forControlEvents:UIControlEventTouchUpInside];
    [profileCard addSubview:_statusEntryButton];

    // 社交关系三栏实时概览卡（替代与音乐库重复的 0 值统计卡）
    _statsCard = [UIView new];
    _statsCard.backgroundColor = SPTheme.highlightColor;
    _statsCard.layer.cornerRadius = SPRadiusMD;
    _statsCard.layer.cornerCurve = kCACornerCurveContinuous;
    _statsCard.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _statsCard.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    [self.view addSubview:_statsCard];

    UILabel *likedVal = nil;
    UIView *likedItem = [self statColumnWithTitle:NSLocalizedString(@"好友", nil) valueLabel:&likedVal action:@selector(friendsTapped)];
    _likedCountLabel = likedVal;

    UILabel *plVal = nil;
    UIView *plItem = [self statColumnWithTitle:NSLocalizedString(@"关注", nil) valueLabel:&plVal action:@selector(friendsTapped)];
    _playlistCountLabel = plVal;

    UILabel *followVal = nil;
    UIView *followItem = [self statColumnWithTitle:NSLocalizedString(@"粉丝", nil) valueLabel:&followVal action:@selector(friendsTapped)];
    _followedCountLabel = followVal;

    UIStackView *statsStack = [[UIStackView alloc] initWithArrangedSubviews:@[likedItem, plItem, followItem]];
    statsStack.axis = UILayoutConstraintAxisHorizontal;
    statsStack.distribution = UIStackViewDistributionFillEqually;
    [_statsCard addSubview:statsStack];

    // 滚动菜单区
    UIScrollView *menuScroll = [UIScrollView new];
    menuScroll.showsVerticalScrollIndicator = NO;
    menuScroll.alwaysBounceVertical = YES;
    [self.view addSubview:menuScroll];

    // 社交模块菜单（模仿 Spotify 左侧边栏）
    UIView *rowMyProfile = [self menuRowWithIcon:@"person.crop.circle"
                                           title:NSLocalizedString(@"我的主页", nil)
                                   subtitleLabel:nil
                                    trailingView:nil
                                          action:@selector(myProfileTapped)];

    UILabel *friendsSub = nil;
    UIView *rowFriends = [self menuRowWithIcon:@"person.2"
                                         title:NSLocalizedString(@"好友与动态", nil)
                                 subtitleLabel:&friendsSub
                                  trailingView:nil
                                        action:@selector(friendsTapped)];
    _friendsSubtitleLabel = friendsSub;

    _dmUnreadBadgeLabel = [UILabel new];
    _dmUnreadBadgeLabel.font = [SPTheme monospacedDigitFontOfSize:11 weight:UIFontWeightBold];
    _dmUnreadBadgeLabel.textColor = UIColor.whiteColor;
    _dmUnreadBadgeLabel.backgroundColor = SPTheme.socialVioletFillColor;
    _dmUnreadBadgeLabel.textAlignment = NSTextAlignmentCenter;
    _dmUnreadBadgeLabel.layer.cornerRadius = SPRadiusSM;
    _dmUnreadBadgeLabel.layer.cornerCurve = kCACornerCurveContinuous;
    _dmUnreadBadgeLabel.clipsToBounds = YES;
    _dmUnreadBadgeLabel.hidden = YES;
    [_dmUnreadBadgeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(20);
        make.width.mas_greaterThanOrEqualTo(20);
    }];

    UILabel *dmSub = nil;
    UIView *rowMessages = [self menuRowWithIcon:@"bubble.left.and.bubble.right"
                                          title:NSLocalizedString(@"私聊消息", nil)
                                  subtitleLabel:&dmSub
                                   trailingView:_dmUnreadBadgeLabel
                                         action:@selector(messagesTapped)];
    _dmSubtitleLabel = dmSub;

    _roomLiveBadgeLabel = [UILabel new];
    _roomLiveBadgeLabel.font = [SPTheme fontOfSize:11 weight:UIFontWeightSemibold];
    _roomLiveBadgeLabel.textColor = SPTheme.socialBlueColor;
    _roomLiveBadgeLabel.backgroundColor = [SPTheme.socialBlueColor colorWithAlphaComponent:0.15];
    _roomLiveBadgeLabel.textAlignment = NSTextAlignmentCenter;
    _roomLiveBadgeLabel.text = NSLocalizedString(@"  同听中  ", nil);
    _roomLiveBadgeLabel.layer.cornerRadius = 9.5;
    _roomLiveBadgeLabel.layer.cornerCurve = kCACornerCurveContinuous;
    _roomLiveBadgeLabel.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _roomLiveBadgeLabel.layer.borderColor = [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]] colorWithAlphaComponent:0.35].CGColor;
    _roomLiveBadgeLabel.clipsToBounds = YES;
    _roomLiveBadgeLabel.hidden = YES;
    [_roomLiveBadgeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(19);
    }];

    UILabel *roomsSub = nil;
    UIView *rowRooms = [self menuRowWithIcon:@"headphones"
                                       title:NSLocalizedString(@"一起听房间", nil)
                               subtitleLabel:&roomsSub
                                trailingView:_roomLiveBadgeLabel
                                      action:@selector(roomsTapped)];
    _roomsSubtitleLabel = roomsSub;

    UIView *socialDividerWrap = [UIView new];
    UIView *socialDivider = [UIView new];
    socialDivider.backgroundColor = SPTheme.separatorColor;
    [socialDividerWrap addSubview:socialDivider];
    [socialDividerWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(10);
    }];
    [socialDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(socialDividerWrap).offset(20);
        make.right.equalTo(socialDividerWrap).offset(-20);
        make.centerY.equalTo(socialDividerWrap);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];

    UIView *rowActivity = [self menuRowWithIcon:@"sparkles"
                                        title:NSLocalizedString(@"新歌速递", nil)
                                subtitleLabel:nil
                                 trailingView:nil
                                       action:@selector(activityTapped)];
    UILabel *histSub = nil;
    UIView *rowHistory = [self menuRowWithIcon:@"clock.arrow.circlepath"
                                       title:NSLocalizedString(@"收听历史", nil)
                               subtitleLabel:&histSub
                                trailingView:nil
                                      action:@selector(historyTapped)];
    _historySubtitleLabel = histSub;

    UILabel *sleepSub = nil;
    UIView *rowSleep = [self menuRowWithIcon:@"moon.zzz"
                                     title:NSLocalizedString(@"睡眠定时", nil)
                             subtitleLabel:&sleepSub
                              trailingView:nil
                                    action:@selector(sleepTimerTapped)];
    _sleepSubtitleLabel = sleepSub;

    _themeSwitch = [SPToggleSwitch new];
    [_themeSwitch addTarget:self action:@selector(themeSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    UIView *rowTheme = [self menuRowWithIcon:@"circle.lefthalf.filled"
                                     title:NSLocalizedString(@"深色外观", nil)
                             subtitleLabel:nil
                              trailingView:_themeSwitch
                                    action:nil];

    UIView *rowSettings = [self menuRowWithIcon:@"gearshape"
                                        title:NSLocalizedString(@"设置与隐私", nil)
                                subtitleLabel:nil
                                 trailingView:nil
                                       action:@selector(settingsTapped)];

    UIStackView *menuStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        rowMyProfile, rowFriends, rowMessages, rowRooms, socialDividerWrap,
        rowActivity, rowHistory, rowSleep, rowTheme, rowSettings
    ]];
    menuStack.axis = UILayoutConstraintAxisVertical;
    menuStack.spacing = 2;
    [menuScroll addSubview:menuStack];

    // 底部轻量账号操作区（登录态：单行轻文字「切换账号 · 退出登录」；未登录：单一按钮）
    _footerLoggedInRow = [UIView new];
    UIView *footerLine = [UIView new];
    footerLine.backgroundColor = SPTheme.separatorColor;
    [_footerLoggedInRow addSubview:footerLine];

    _switchAccountButton = [SPScaleButton buttonWithStyle:SPButtonStyleText title:NSLocalizedString(@"切换账号", nil)];
    _switchAccountButton.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    [_switchAccountButton setTitleColor:SPTheme.textSecondaryColor forState:UIControlStateNormal];
    [_switchAccountButton addTarget:self action:@selector(switchAccountTapped) forControlEvents:UIControlEventTouchUpInside];

    UILabel *dotSep = [UILabel new];
    dotSep.text = @"·";
    dotSep.font = SPTheme.subheadFont;
    dotSep.textColor = SPTheme.textTertiaryColor;

    _logoutInlineButton = [SPScaleButton buttonWithStyle:SPButtonStyleText title:NSLocalizedString(@"退出登录", nil)];
    _logoutInlineButton.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    [_logoutInlineButton setTitleColor:SPTheme.dangerColor forState:UIControlStateNormal];
    [_logoutInlineButton addTarget:self action:@selector(authActionTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *inlineRow = [[UIStackView alloc] initWithArrangedSubviews:@[_switchAccountButton, dotSep, _logoutInlineButton]];
    inlineRow.axis = UILayoutConstraintAxisHorizontal;
    inlineRow.alignment = UIStackViewAlignmentCenter;
    inlineRow.spacing = 12;
    [_footerLoggedInRow addSubview:inlineRow];

    [footerLine mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.footerLoggedInRow);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [inlineRow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(footerLine.mas_bottom).offset(10);
        make.centerX.equalTo(self.footerLoggedInRow);
        make.bottom.equalTo(self.footerLoggedInRow);
        make.height.mas_equalTo(36);
    }];

    _authActionButton = [SPScaleButton buttonWithStyle:SPButtonStyleSecondary title:NSLocalizedString(@"登录 / 注册", nil)];
    _authActionButton.layer.cornerRadius = SPRadiusLG;
    _authActionButton.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    [_authActionButton addTarget:self action:@selector(authActionTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *footerStack = [[UIStackView alloc] initWithArrangedSubviews:@[_footerLoggedInRow, _authActionButton]];
    footerStack.axis = UILayoutConstraintAxisVertical;
    footerStack.spacing = 8;
    [self.view addSubview:footerStack];

    [rightBorder mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.bottom.right.equalTo(self.view);
        make.width.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [profileCard mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(14);
        make.left.right.equalTo(self.view);
    }];
    [_avatarButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(profileCard).offset(4);
        make.left.equalTo(profileCard).offset(20);
        make.size.mas_equalTo(CGSizeMake(52, 52));
    }];
    [_avatarStatusBadge mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.avatarButton).offset(3);
        make.bottom.equalTo(self.avatarButton).offset(2);
        make.size.mas_equalTo(CGSizeMake(22, 22));
    }];
    [_statusEntryButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(profileCard).offset(-18);
        make.centerY.equalTo(self.avatarButton);
        make.size.mas_equalTo(CGSizeMake(32, 32));
    }];
    [_nameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.avatarButton).offset(2);
        make.left.equalTo(self.avatarButton.mas_right).offset(14);
        make.right.equalTo(self.statusEntryButton.mas_left).offset(-10);
    }];
    [_subLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.nameLabel.mas_bottom).offset(4);
        make.left.right.equalTo(self.nameLabel);
    }];
    [_planBadgeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.avatarButton.mas_bottom).offset(12);
        make.left.equalTo(self.avatarButton);
        make.height.mas_equalTo(18);
        make.width.mas_greaterThanOrEqualTo(88);
        make.bottom.equalTo(profileCard).offset(-10);
    }];
    [_statsCard mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(profileCard.mas_bottom).offset(4);
        make.left.equalTo(self.view).offset(18);
        make.right.equalTo(self.view).offset(-18);
        make.height.mas_equalTo(58);
    }];
    [statsStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.statsCard);
    }];
    [menuScroll mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.statsCard.mas_bottom).offset(12);
        make.left.right.equalTo(self.view);
        make.bottom.equalTo(footerStack.mas_top).offset(-12);
    }];
    [menuStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(menuScroll);
        make.width.equalTo(menuScroll);
    }];
    [_authActionButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(44);
    }];
    [footerStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideBottom).offset(-14);
    }];
}

- (UIView *)statColumnWithTitle:(NSString *)title valueLabel:(UILabel * __autoreleasing *)outValueLabel action:(SEL)action {
    SPScaleButton *btn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UILabel *val = [UILabel new];
    val.font = [SPTheme monospacedDigitFontOfSize:16 weight:UIFontWeightBold];
    val.textColor = SPTheme.textPrimaryColor;
    val.textAlignment = NSTextAlignmentCenter;
    val.text = @"0";
    val.userInteractionEnabled = NO;

    UILabel *cap = [UILabel new];
    cap.font = [SPTheme fontOfSize:11 weight:UIFontWeightMedium];
    cap.textColor = SPTheme.textSecondaryColor;
    cap.textAlignment = NSTextAlignmentCenter;
    cap.text = title;
    cap.userInteractionEnabled = NO;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[val, cap]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 2;
    stack.userInteractionEnabled = NO;
    [btn addSubview:stack];
    [stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(btn);
        make.left.greaterThanOrEqualTo(btn).offset(4);
        make.right.lessThanOrEqualTo(btn).offset(-4);
    }];
    if (outValueLabel) *outValueLabel = val;
    return btn;
}

- (UIView *)menuRowWithIcon:(NSString *)symbol
                      title:(NSString *)title
              subtitleLabel:(UILabel * __autoreleasing _Nullable * _Nullable)outSubtitleLabel
               trailingView:(nullable UIView *)trailingView
                     action:(nullable SEL)action {
    UIView *row = nil;
    if (action) {
        SPDrawerRowButton *btn = [SPDrawerRowButton buttonWithType:UIButtonTypeCustom];
        btn.isStatic = YES;
        [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
        row = btn;
    } else {
        row = [UIView new];
    }

    UIImageView *iconView = [[UIImageView alloc] initWithImage:[SPTheme symbol:symbol size:19 weight:UIImageSymbolWeightMedium]];
    iconView.tintColor = SPTheme.textPrimaryColor;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.userInteractionEnabled = NO;
    [row addSubview:iconView];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = title;
    titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
    titleLabel.textColor = SPTheme.textPrimaryColor;
    titleLabel.userInteractionEnabled = NO;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 2;
    stack.userInteractionEnabled = NO;
    if (outSubtitleLabel) {
        UILabel *sub = [UILabel new];
        sub.font = [SPTheme monospacedDigitFontOfSize:12 weight:UIFontWeightRegular];
        sub.textColor = SPTheme.textSecondaryColor;
        sub.userInteractionEnabled = NO;
        [stack addArrangedSubview:sub];
        *outSubtitleLabel = sub;
    }
    [row addSubview:stack];

    if (trailingView) {
        [trailingView setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [trailingView setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [row addSubview:trailingView];
        [trailingView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(row).offset(-20);
            make.centerY.equalTo(row);
        }];
    }

    [row mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_greaterThanOrEqualTo(48);
    }];
    [iconView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(row).offset(20);
        make.centerY.equalTo(row);
        make.size.mas_equalTo(CGSizeMake(22, 22));
    }];
    [stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(iconView.mas_right).offset(14);
        make.right.equalTo(trailingView ? trailingView.mas_left : row).offset(-12);
        make.top.equalTo(row).offset(10);
        make.bottom.equalTo(row).offset(-10);
    }];
    return row;
}

#pragma mark - Reload

- (void)reloadUserState {
    SPAuthService *auth = [SPAuthService shared];
    if (auth.isLoggedIn) {
        SPUser *u = auth.currentUser;
        SPSocialUser *me = [SPSocialManager shared].meProfile;
        self.nameLabel.text = (me.nickname.length > 0) ? me.nickname : u.nickname;
        self.subLabel.text = (me.username.length > 0) ? [NSString stringWithFormat:@"@%@", me.username] : u.displayHandle;
        self.planBadgeLabel.hidden = NO;
        self.planBadgeLabel.text = [NSString stringWithFormat:@"  %@  ", u.planName ?: @"Premium"];
        self.footerLoggedInRow.hidden = NO;
        self.authActionButton.hidden = YES;
    } else {
        self.nameLabel.text = NSLocalizedString(@"未登录", nil);
        self.subLabel.text = NSLocalizedString(@"登录以同步收藏与好友", nil);
        self.planBadgeLabel.hidden = YES;
        self.footerLoggedInRow.hidden = YES;
        self.authActionButton.hidden = NO;
    }
}

- (void)reloadStatsAndBadges {
    SPSocialManager *mgr = [SPSocialManager shared];
    SPSocialUser *me = mgr.meProfile;
    NSInteger friends = me ? me.friendsCount : (NSInteger)mgr.friends.count;
    NSInteger following = me ? me.followingCount : 0;
    NSInteger followers = me ? me.followersCount : 0;
    BOOL showSocialCard = mgr.isCloudSessionActive;
    self.statsCard.hidden = !showSocialCard;
    [self.statsCard mas_updateConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(showSocialCard ? 58.0 : 0.0);
    }];
    self.likedCountLabel.text = [NSString stringWithFormat:@"%ld", (long)friends];
    self.playlistCountLabel.text = [NSString stringWithFormat:@"%ld", (long)following];
    self.followedCountLabel.text = [NSString stringWithFormat:@"%ld", (long)followers];

    NSUInteger histCount = [SPHistoryStore shared].recentTracks.count;
    self.historySubtitleLabel.hidden = (histCount == 0);
    self.historySubtitleLabel.text = histCount > 0
        ? [NSString stringWithFormat:NSLocalizedString(@"最近播放 %lu 首", nil), (unsigned long)histCount]
        : nil;
}

- (void)reloadSocialState {
    [self reloadUserState];
    [self reloadStatsAndBadges];
    SPSocialManager *mgr = [SPSocialManager shared];
    BOOL active = mgr.isCloudSessionActive;
    SPSocialStatus *st = mgr.meProfile.status;
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];

    self.statusEntryButton.hidden = !active;
    self.statusEntryButton.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.avatarStatusBadge.layer.borderColor = [SPTheme.elevatedColor resolvedColorWithTraitCollection:tc].CGColor;
    self.planBadgeLabel.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.roomLiveBadgeLabel.layer.borderColor = [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.35].CGColor;
    BOOL hasStatus = (active && st && (st.emoji.length > 0 || st.text.length > 0 || st.isBusy));
    self.avatarStatusBadge.hidden = !hasStatus;
    if (hasStatus) {
        NSString *emoji = st.emoji.length > 0 ? st.emoji : (st.isBusy ? @"🔕" : @"💬");
        self.avatarStatusEmojiLabel.text = emoji;
        self.avatarStatusBadge.backgroundColor = st.isBusy
            ? SPTheme.socialAmberColor
            : SPTheme.highlightColor;
        self.statusEntryButton.tintColor = st.isBusy ? SPTheme.socialAmberColor : SPTheme.socialBlueColor;
    } else {
        self.statusEntryButton.tintColor = SPTheme.textSecondaryColor;
    }

    NSUInteger friendCount = mgr.friends.count;
    NSUInteger listeningCount = 0;
    for (SPSocialUser *u in mgr.activityFeed) {
        if (u.nowPlaying && u.nowPlaying.track) listeningCount++;
    }
    if (active && listeningCount > 0) {
        self.friendsSubtitleLabel.hidden = NO;
        self.friendsSubtitleLabel.text = [NSString stringWithFormat:NSLocalizedString(@"%lu 人正在听歌", nil), (unsigned long)listeningCount];
    } else if (active && friendCount > 0) {
        self.friendsSubtitleLabel.hidden = NO;
        self.friendsSubtitleLabel.text = [NSString stringWithFormat:NSLocalizedString(@"%lu 位好友", nil), (unsigned long)friendCount];
    } else {
        self.friendsSubtitleLabel.hidden = YES;
        self.friendsSubtitleLabel.text = nil;
    }

    NSInteger unread = mgr.totalUnreadCount;
    self.dmUnreadBadgeLabel.hidden = (unread <= 0);
    if (unread > 0) {
        NSString *badge = unread > 99 ? @" 99+ " : [NSString stringWithFormat:@" %ld ", (long)unread];
        self.dmUnreadBadgeLabel.text = badge;
        self.dmSubtitleLabel.hidden = NO;
        self.dmSubtitleLabel.text = [NSString stringWithFormat:NSLocalizedString(@"%ld 条未读", nil), (long)unread];
        self.dmSubtitleLabel.textColor = SPTheme.socialVioletColor;
    } else {
        self.dmSubtitleLabel.hidden = YES;
        self.dmSubtitleLabel.text = nil;
    }

    SPSocialRoom *room = mgr.activeRoom;
    self.roomLiveBadgeLabel.hidden = (room == nil);
    if (room) {
        self.roomsSubtitleLabel.hidden = NO;
        self.roomsSubtitleLabel.text = [NSString stringWithFormat:NSLocalizedString(@"%@ · %lu 人", nil), room.name, (unsigned long)room.members.count];
        self.roomsSubtitleLabel.textColor = SPTheme.socialBlueColor;
    } else {
        self.roomsSubtitleLabel.hidden = YES;
        self.roomsSubtitleLabel.text = nil;
    }
}

- (void)reloadSleepTimerBadge {
    SPPlayerService *player = [SPPlayerService shared];
    if (!player.isSleepTimerActive) {
        self.sleepSubtitleLabel.hidden = YES;
        self.sleepSubtitleLabel.text = nil;
        return;
    }
    NSInteger sec = (NSInteger)ceil(player.sleepTimerRemaining);
    NSInteger m = sec / 60;
    NSInteger s = sec % 60;
    self.sleepSubtitleLabel.hidden = NO;
    self.sleepSubtitleLabel.text = [NSString stringWithFormat:NSLocalizedString(@"剩余 %02ld:%02ld", nil), (long)m, (long)s];
    self.sleepSubtitleLabel.textColor = SPTheme.socialAmberColor;
}

- (void)themeDidChange {
    [self.themeSwitch setOn:SPTheme.isDarkMode animated:YES];
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    self.statsCard.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    [self reloadSocialState];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
        self.statsCard.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
        [self reloadSocialState];
    }
}

#pragma mark - Actions

- (void)profileTapped {
    [SPHaptics light];
    SPDrawerMenuAction action;
    if (![SPAuthService shared].isLoggedIn) {
        action = SPDrawerMenuActionAuth;
    } else if ([SPSocialManager shared].isCloudSessionActive) {
        action = SPDrawerMenuActionMyProfile;
    } else {
        action = SPDrawerMenuActionSettings;
    }
    if (self.menuSelectionHandler) self.menuSelectionHandler(action);
}

- (void)statusPillTapped {
    [SPHaptics light];
    if (![SPSocialManager shared].isCloudSessionActive) {
        if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionAuth);
        return;
    }
    __weak typeof(self) weakSelf = self;
    UIViewController *presenter = self.view.window.rootViewController ?: self;
    while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    [SPStatusEditorSheet presentFrom:presenter
                       currentStatus:[SPSocialManager shared].meProfile.status
                          completion:^(SPSocialStatus *status) {
        [weakSelf reloadSocialState];
    }];
}

- (void)myProfileTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionMyProfile);
}

- (void)friendsTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionFriends);
}

- (void)messagesTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionMessages);
}

- (void)roomsTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionRooms);
}

- (void)likedStatTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionLikedSongs);
}

- (void)libraryStatTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionLibrary);
}

- (void)activityTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionActivity);
}

- (void)historyTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionHistory);
}

- (void)settingsTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionSettings);
}

- (void)switchAccountTapped {
    [SPHaptics light];
    if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionSwitchAccount);
}

- (void)themeSwitchChanged:(SPToggleSwitch *)sender {
    [SPHaptics light];
    [SPTheme applyInterfaceStyle:(sender.isOn ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight) animated:YES];
}

- (void)sleepTimerTapped {
    [SPHaptics light];
    NSMutableArray<SPBottomSheetOption *> *opts = [NSMutableArray array];
    NSArray<NSNumber *> *durations = @[@15, @30, @45, @60];
    for (NSNumber *mins in durations) {
        NSInteger m = mins.integerValue;
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"moon.zzz.fill"
                                                  iconColor:SPTheme.socialAmberColor
                                                      title:[NSString stringWithFormat:NSLocalizedString(@"%ld 分钟后暂停", nil), (long)m]
                                                   subtitle:nil
                                                   selected:NO
                                                     action:^{
            [[SPPlayerService shared] setSleepTimerMinutes:m];
            [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"已开启睡眠定时：%ld 分钟后暂停", nil), (long)m]];
        }]];
    }
    if ([SPPlayerService shared].isSleepTimerActive) {
        SPBottomSheetOption *stop = [SPBottomSheetOption optionWithIcon:@"xmark.circle.fill"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:NSLocalizedString(@"关闭当前定时", nil)
                                                               subtitle:nil
                                                               selected:NO
                                                                 action:^{
            [[SPPlayerService shared] setSleepTimerMinutes:0];
            [SPToast showMessage:NSLocalizedString(@"已取消睡眠定时", nil)];
        }];
        stop.destructive = YES;
        [opts addObject:stop];
    }
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"睡眠定时", nil)
                                                                           subtitle:nil
                                                                         headerIcon:@"moon.zzz.fill"
                                                                    headerIconColor:SPTheme.socialAmberColor
                                                                            options:opts];
    [sheet presentFrom:self];
}

- (void)authActionTapped {
    [SPHaptics medium];
    if ([SPAuthService shared].isLoggedIn) {
        SPBottomSheetController *sheet = [SPBottomSheetController confirmSheetWithTitle:NSLocalizedString(@"退出登录", nil)
                                                                               subtitle:NSLocalizedString(@"退出后将返回登录页", nil)
                                                                             headerIcon:@"rectangle.portrait.and.arrow.right"
                                                                        headerIconColor:SPTheme.dangerColor
                                                                          highlightCode:nil
                                                                           primaryTitle:NSLocalizedString(@"退出登录", nil)
                                                                            destructive:YES
                                                                                 action:^{
            [[SPAuthService shared] logout];
            [SceneDelegate setHasEnteredGuestMode:NO];
            [[SceneDelegate shared] transitionToAuthWelcomeAnimated:YES];
        }];
        [sheet presentFrom:self];
    } else {
        if (self.menuSelectionHandler) self.menuSelectionHandler(SPDrawerMenuActionAuth);
    }
}

#pragma mark - SPAuthObserver

- (void)authServiceDidChangeUser:(SPAuthService *)authService {
    [self refreshContent];
}

@end
