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
#import "SPChatViewController.h"
#import "SPFriendsHubViewController.h"
#import "SPListenRoomViewController.h"
#import "SPAuthService.h"
#import "SPPlayerService.h"
#import "SPGradientView.h"
#import "SPScaleButton.h"
#import "SPToggleSwitch.h"
#import "SPHaptics.h"
#import "SPToast.h"
#import <PhotosUI/PhotosUI.h>
#import <SDWebImage/UIImageView+WebCache.h>

@interface SPUserProfileViewController () <PHPickerViewControllerDelegate>
@property (nonatomic, copy, nullable) NSString *targetUserId;
@property (nonatomic, strong, nullable) SPSocialUser *user;

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIControl *avatarButton;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UIView *avatarStatusBadge;
@property (nonatomic, strong) UILabel *avatarStatusEmojiLabel;
@property (nonatomic, strong) UIView *onlineDot;

@property (nonatomic, strong) UILabel *nicknameLabel;
@property (nonatomic, strong) UILabel *usernameLabel;
@property (nonatomic, strong) UILabel *bioLabel;
@property (nonatomic, strong) UILabel *statusCaptionLabel;

@property (nonatomic, strong) UILabel *friendsValLabel;
@property (nonatomic, strong) UILabel *followingValLabel;
@property (nonatomic, strong) UILabel *followersValLabel;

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

@property (nonatomic, strong) UIView *privacyCard;
@property (nonatomic, strong) UISegmentedControl *visibilitySegment;
@property (nonatomic, strong) SPToggleSwitch *incognitoSwitch;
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
    self.avatarStatusBadge.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc].CGColor;
    self.onlineDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc].CGColor;
    self.secondaryActionBtn.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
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

    UIView *navBar = [UIView new];
    [self.view addSubview:navBar];

    SPScaleButton *backBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [backBtn sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    backBtn.tintColor = SPTheme.textPrimaryColor;
    [backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:backBtn];

    UILabel *navTitle = [UILabel new];
    navTitle.text = self.isSelfProfile ? @"我的主页" : @"个人主页";
    navTitle.font = [SPTheme fontOfSize:17 weight:UIFontWeightBold];
    navTitle.textColor = SPTheme.textPrimaryColor;
    [navBar addSubview:navTitle];

    _moreButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_moreButton sp_setSymbol:(self.isSelfProfile ? @"pencil" : @"ellipsis") size:18 weight:UIImageSymbolWeightMedium animated:NO];
    _moreButton.tintColor = SPTheme.textPrimaryColor;
    [_moreButton addTarget:self action:@selector(moreTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:_moreButton];

    _statusNavButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_statusNavButton sp_setSymbol:@"face.smiling" size:18 weight:UIImageSymbolWeightMedium animated:NO];
    _statusNavButton.tintColor = SPTheme.textPrimaryColor;
    _statusNavButton.hidden = !self.isSelfProfile;
    _statusNavButton.accessibilityLabel = @"设置个人状态";
    [_statusNavButton addTarget:self action:@selector(statusBadgeTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:_statusNavButton];

    _scrollView = [UIScrollView new];
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:_scrollView];

    UIView *content = [UIView new];
    [_scrollView addSubview:content];

    // Avatar + GitHub-style bottom-right status badge
    UIView *avatarWrap = [UIView new];
    [content addSubview:avatarWrap];

    _avatarButton = [UIControl new];
    _avatarButton.backgroundColor = SPTheme.accentColor;
    _avatarButton.layer.cornerRadius = 42.0;
    _avatarButton.layer.cornerCurve = kCACornerCurveCircular;
    _avatarButton.clipsToBounds = YES;
    if (self.isSelfProfile) {
        [_avatarButton addTarget:self action:@selector(avatarTapped) forControlEvents:UIControlEventTouchUpInside];
    }
    [avatarWrap addSubview:_avatarButton];

    _avatarLabel = [UILabel new];
    _avatarLabel.font = [SPTheme fontOfSize:34 weight:UIFontWeightBold];
    _avatarLabel.textAlignment = NSTextAlignmentCenter;
    _avatarLabel.textColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return (tc.userInterfaceStyle == UIUserInterfaceStyleLight) ? UIColor.whiteColor : [UIColor sp_colorWithHex:0x0B0B0C];
    }];
    _avatarLabel.userInteractionEnabled = NO;
    [_avatarButton addSubview:_avatarLabel];

    _avatarImageView = [UIImageView new];
    _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
    _avatarImageView.clipsToBounds = YES;
    _avatarImageView.userInteractionEnabled = NO;
    _avatarImageView.hidden = YES;
    [_avatarButton addSubview:_avatarImageView];

    // 头像右下角状态徽标：纯展示，不拦截点击，避免换头像时误触
    _avatarStatusBadge = [UIView new];
    _avatarStatusBadge.backgroundColor = SPTheme.elevatedColor;
    _avatarStatusBadge.layer.cornerRadius = 14.0;
    _avatarStatusBadge.layer.cornerCurve = kCACornerCurveCircular;
    _avatarStatusBadge.layer.borderWidth = 2.5;
    _avatarStatusBadge.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _avatarStatusBadge.userInteractionEnabled = NO;
    _avatarStatusBadge.hidden = YES;
    [avatarWrap addSubview:_avatarStatusBadge];

    _avatarStatusEmojiLabel = [UILabel new];
    _avatarStatusEmojiLabel.font = [UIFont systemFontOfSize:14];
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
    _nicknameLabel.font = [SPTheme fontOfSize:24 weight:UIFontWeightBold];
    _nicknameLabel.textColor = SPTheme.textPrimaryColor;
    _nicknameLabel.textAlignment = NSTextAlignmentCenter;
    [content addSubview:_nicknameLabel];

    _usernameLabel = [UILabel new];
    _usernameLabel.font = [SPTheme monospacedDigitFontOfSize:13.5 weight:UIFontWeightMedium];
    _usernameLabel.textColor = SPTheme.textSecondaryColor;
    _usernameLabel.textAlignment = NSTextAlignmentCenter;
    [content addSubview:_usernameLabel];

    _bioLabel = [UILabel new];
    _bioLabel.font = [SPTheme fontOfSize:13.5 weight:UIFontWeightRegular];
    _bioLabel.textColor = SPTheme.textSecondaryColor;
    _bioLabel.textAlignment = NSTextAlignmentCenter;
    _bioLabel.numberOfLines = 0;
    [content addSubview:_bioLabel];

    // Subtle status caption (tappable for self; no redundant green button)
    _statusCaptionLabel = [UILabel new];
    _statusCaptionLabel.font = [SPTheme fontOfSize:12.5 weight:UIFontWeightMedium];
    _statusCaptionLabel.textColor = SPTheme.accentColor;
    _statusCaptionLabel.textAlignment = NSTextAlignmentCenter;
    _statusCaptionLabel.numberOfLines = 1;
    _statusCaptionLabel.userInteractionEnabled = self.isSelfProfile;
    if (self.isSelfProfile) {
        [_statusCaptionLabel addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(statusBadgeTapped)]];
    }

    // 3-column metrics
    UIView *metricsCard = [UIView new];
    metricsCard.backgroundColor = SPTheme.elevatedColor;
    metricsCard.layer.cornerRadius = 16.0;
    metricsCard.layer.cornerCurve = kCACornerCurveContinuous;

    UILabel *fVal = nil, *ingVal = nil, *erVal = nil;
    UIView *c1 = [self metricCol:@"互关好友" valueLabel:&fVal tag:1];
    UIView *c2 = [self metricCol:@"关注" valueLabel:&ingVal tag:2];
    UIView *c3 = [self metricCol:@"粉丝" valueLabel:&erVal tag:3];
    _friendsValLabel = fVal;
    _followingValLabel = ingVal;
    _followersValLabel = erVal;

    UIStackView *metricStack = [[UIStackView alloc] initWithArrangedSubviews:@[c1, c2, c3]];
    metricStack.axis = UILayoutConstraintAxisHorizontal;
    metricStack.distribution = UIStackViewDistributionFillEqually;
    [metricsCard addSubview:metricStack];
    [metricStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(metricsCard).insets(UIEdgeInsetsMake(12, 8, 12, 8));
    }];

    // Action row (ONLY for viewing other users — hidden on self profile to eliminate duplicate buttons!)
    _primaryActionBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _primaryActionBtn.layer.cornerRadius = 22.0;
    _primaryActionBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _primaryActionBtn.titleLabel.font = [SPTheme fontOfSize:14.5 weight:UIFontWeightBold];
    [_primaryActionBtn addTarget:self action:@selector(primaryActionTapped) forControlEvents:UIControlEventTouchUpInside];

    _secondaryActionBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _secondaryActionBtn.backgroundColor = SPTheme.elevatedColor;
    _secondaryActionBtn.layer.cornerRadius = 22.0;
    _secondaryActionBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _secondaryActionBtn.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _secondaryActionBtn.layer.borderColor = SPTheme.separatorColor.CGColor;
    [_secondaryActionBtn setTitleColor:SPTheme.textPrimaryColor forState:UIControlStateNormal];
    _secondaryActionBtn.titleLabel.font = [SPTheme fontOfSize:14.5 weight:UIFontWeightSemibold];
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
    _nowPlayingCard.layer.cornerRadius = 16.0;
    _nowPlayingCard.layer.cornerCurve = kCACornerCurveContinuous;
    _nowPlayingCard.hidden = YES;

    _npCoverView = [UIImageView new];
    _npCoverView.contentMode = UIViewContentModeScaleAspectFill;
    _npCoverView.clipsToBounds = YES;
    _npCoverView.layer.cornerRadius = 10.0;
    [_nowPlayingCard addSubview:_npCoverView];

    _npBadgeLabel = [UILabel new];
    _npBadgeLabel.font = [SPTheme fontOfSize:11.5 weight:UIFontWeightBold];
    _npBadgeLabel.textColor = SPTheme.accentColor;
    [_nowPlayingCard addSubview:_npBadgeLabel];

    _npTrackLabel = [UILabel new];
    _npTrackLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    _npTrackLabel.textColor = SPTheme.textPrimaryColor;
    [_nowPlayingCard addSubview:_npTrackLabel];

    _npArtistLabel = [UILabel new];
    _npArtistLabel.font = [SPTheme fontOfSize:12.5 weight:UIFontWeightRegular];
    _npArtistLabel.textColor = SPTheme.textSecondaryColor;
    [_nowPlayingCard addSubview:_npArtistLabel];

    _npPlayBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_npPlayBtn sp_setSymbol:@"play.circle.fill" size:32 weight:UIImageSymbolWeightRegular animated:NO];
    _npPlayBtn.tintColor = SPTheme.accentColor;
    [_npPlayBtn addTarget:self action:@selector(playSameTrackTapped) forControlEvents:UIControlEventTouchUpInside];
    [_nowPlayingCard addSubview:_npPlayBtn];

    [_npCoverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.equalTo(self.nowPlayingCard).offset(14);
        make.bottom.equalTo(self.nowPlayingCard).offset(-14);
        make.size.mas_equalTo(CGSizeMake(56, 56));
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
    _roomBannerCard.layer.cornerRadius = 14.0;
    _roomBannerCard.layer.cornerCurve = kCACornerCurveContinuous;
    _roomBannerCard.layer.borderWidth = 1.0;
    _roomBannerCard.layer.borderColor = [SPTheme.socialBlueColor colorWithAlphaComponent:0.38].CGColor;
    _roomBannerCard.hidden = YES;
    [_roomBannerCard addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(joinUserRoomTapped)]];

    _roomBannerLabel = [UILabel new];
    _roomBannerLabel.font = [SPTheme fontOfSize:14 weight:UIFontWeightSemibold];
    _roomBannerLabel.textColor = SPTheme.socialBlueColor;
    [_roomBannerCard addSubview:_roomBannerLabel];
    [_roomBannerLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.roomBannerCard).insets(UIEdgeInsetsMake(12, 14, 12, 14));
    }];

    // Self-only Now Playing Privacy Card
    _privacyCard = [UIView new];
    _privacyCard.backgroundColor = SPTheme.elevatedColor;
    _privacyCard.layer.cornerRadius = 16.0;
    _privacyCard.layer.cornerCurve = kCACornerCurveContinuous;
    _privacyCard.hidden = !self.isSelfProfile;

    UILabel *privTitle = [UILabel new];
    privTitle.text = @"正在播放可见范围";
    privTitle.font = [SPTheme fontOfSize:14 weight:UIFontWeightBold];
    privTitle.textColor = SPTheme.textPrimaryColor;

    _visibilitySegment = [[UISegmentedControl alloc] initWithItems:@[@"所有人", @"仅互关好友", @"仅自己"]];
    _visibilitySegment.selectedSegmentTintColor = SPTheme.socialVioletFillColor;
    [_visibilitySegment setTitleTextAttributes:@{
        NSFontAttributeName: [SPTheme fontOfSize:13 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: SPTheme.textSecondaryColor
    } forState:UIControlStateNormal];
    [_visibilitySegment setTitleTextAttributes:@{
        NSFontAttributeName: [SPTheme fontOfSize:13 weight:UIFontWeightBold],
        NSForegroundColorAttributeName: UIColor.whiteColor
    } forState:UIControlStateSelected];
    [_visibilitySegment addTarget:self action:@selector(privacyChanged) forControlEvents:UIControlEventValueChanged];
    [_visibilitySegment mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(36);
    }];

    UILabel *incogLabel = [UILabel new];
    incogLabel.text = @"隐身听歌（暂停共享播放状态）";
    incogLabel.font = [SPTheme fontOfSize:13.5 weight:UIFontWeightMedium];
    incogLabel.textColor = SPTheme.textPrimaryColor;

    _incognitoSwitch = [SPToggleSwitch new];
    _incognitoSwitch.onTintColor = SPTheme.socialVioletFillColor;
    [_incognitoSwitch addTarget:self action:@selector(privacyChanged) forControlEvents:UIControlEventValueChanged];

    UIView *incogRow = [UIView new];
    [incogRow addSubview:incogLabel];
    [incogRow addSubview:_incognitoSwitch];
    [incogLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.centerY.equalTo(incogRow);
        make.right.equalTo(self.incognitoSwitch.mas_left).offset(-8);
    }];
    [_incognitoSwitch mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.top.bottom.equalTo(incogRow);
        make.size.mas_equalTo(CGSizeMake(51, 31));
    }];

    UIStackView *privStack = [[UIStackView alloc] initWithArrangedSubviews:@[privTitle, _visibilitySegment, incogRow]];
    privStack.axis = UILayoutConstraintAxisVertical;
    privStack.spacing = 12;
    [_privacyCard addSubview:privStack];
    [privStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.privacyCard).insets(UIEdgeInsetsMake(16, 16, 16, 16));
    }];

    _mainStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        _statusCaptionLabel, metricsCard, _actionRow, _nowPlayingCard, _roomBannerCard, _privacyCard
    ]];
    _mainStack.axis = UILayoutConstraintAxisVertical;
    _mainStack.spacing = 14;
    [content addSubview:_mainStack];

    // Layout
    [ambient mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(260);
    }];
    [navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(48);
    }];
    [backBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(navBar).offset(8);
        make.bottom.equalTo(navBar).offset(-2);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [navTitle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(navBar);
        make.centerY.equalTo(backBtn);
    }];
    [_moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(navBar).offset(-8);
        make.centerY.equalTo(backBtn);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_statusNavButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.moreButton.mas_left).offset(-2);
        make.centerY.equalTo(backBtn);
        make.size.mas_equalTo(CGSizeMake(40, 44));
    }];
    [_scrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
    [content mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.scrollView);
        make.width.equalTo(self.scrollView);
    }];
    [avatarWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(content).offset(16);
        make.centerX.equalTo(content);
        make.size.mas_equalTo(CGSizeMake(84, 84));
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
        make.right.equalTo(avatarWrap).offset(2);
        make.bottom.equalTo(avatarWrap).offset(2);
        make.size.mas_equalTo(CGSizeMake(28, 28));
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
        make.top.equalTo(avatarWrap.mas_bottom).offset(12);
        make.left.equalTo(content).offset(20);
        make.right.equalTo(content).offset(-20);
    }];
    [_usernameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.nicknameLabel.mas_bottom).offset(3);
        make.left.right.equalTo(self.nicknameLabel);
    }];
    [_bioLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.usernameLabel.mas_bottom).offset(6);
        make.left.equalTo(content).offset(28);
        make.right.equalTo(content).offset(-28);
    }];
    [_mainStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.bioLabel.mas_bottom).offset(14);
        make.left.equalTo(content).offset(SPMarginHorizontal);
        make.right.equalTo(content).offset(-SPMarginHorizontal);
        make.bottom.equalTo(content).offset(-32);
    }];
}

- (UIView *)metricCol:(NSString *)title valueLabel:(UILabel * __strong *)outVal tag:(NSInteger)tabTag {
    SPScaleButton *v = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    v.tag = tabTag;
    if (self.isSelfProfile) {
        [v addTarget:self action:@selector(metricTapped:) forControlEvents:UIControlEventTouchUpInside];
    } else {
        v.userInteractionEnabled = NO;
    }

    UILabel *val = [UILabel new];
    val.font = [SPTheme monospacedDigitFontOfSize:19 weight:UIFontWeightBold];
    val.textColor = SPTheme.textPrimaryColor;
    val.textAlignment = NSTextAlignmentCenter;
    val.text = @"0";
    val.userInteractionEnabled = NO;

    UILabel *lbl = [UILabel new];
    lbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
    lbl.textColor = SPTheme.textSecondaryColor;
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.text = title;
    lbl.userInteractionEnabled = NO;

    [v addSubview:val];
    [v addSubview:lbl];
    [val mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(v);
    }];
    [lbl mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(val.mas_bottom).offset(3);
        make.left.right.bottom.equalTo(v);
    }];
    if (outVal) *outVal = val;
    return v;
}

- (void)metricTapped:(UIButton *)sender {
    if (!self.isSelfProfile) return;
    [SPHaptics light];
    SPFriendsHubViewController *vc = [SPFriendsHubViewController new];
    vc.initialTab = sender.tag;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)renderUser {
    SPSocialUser *u = self.user;
    SPUser *authUser = [SPAuthService shared].currentUser;
    NSString *nick = u.nickname.length > 0 ? u.nickname : (self.isSelfProfile ? authUser.nickname : @"用户");
    NSString *handle = u.username.length > 0 ? u.username : (self.isSelfProfile ? authUser.account : @"");
    self.avatarButton.backgroundColor = SPTheme.accentColor;
    self.avatarLabel.text = u ? u.avatarInitial : (authUser.avatarInitial ?: @"U");
    self.nicknameLabel.text = nick;
    self.usernameLabel.text = handle.length > 0 ? [@"@" stringByAppendingString:handle] : @"";
    self.bioLabel.text = u.bio.length > 0 ? u.bio : (self.isSelfProfile ? @"轻触头像可更换照片 · 右上角编辑简介" : @"这个人很懒，什么都没写");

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

    // Online dot & GitHub-style avatar corner status badge
    BOOL online = self.isSelfProfile ? [SPSocialManager shared].isRealtimeConnected : u.online;
    self.onlineDot.backgroundColor = online ? SPTheme.brandGreenColor : SPTheme.textTertiaryColor;

    SPSocialStatus *st = u.status;
    BOOL hasStatus = (st && (st.emoji.length > 0 || st.text.length > 0 || st.isBusy));
    self.avatarStatusBadge.hidden = !hasStatus;
    if (hasStatus) {
        self.avatarStatusEmojiLabel.text = st.emoji.length > 0 ? st.emoji : (st.isBusy ? @"🔕" : @"💬");
        self.avatarStatusBadge.backgroundColor = st.isBusy ? SPTheme.socialAmberColor : SPTheme.elevatedColor;
        NSString *busySuffix = st.isBusy ? @" · 忙碌" : @"";
        self.statusCaptionLabel.text = [NSString stringWithFormat:@"%@%@", st.displayText, busySuffix];
        self.statusCaptionLabel.textColor = st.isBusy ? SPTheme.socialAmberColor : SPTheme.socialVioletColor;
        self.statusCaptionLabel.hidden = NO;
        self.statusNavButton.tintColor = st.isBusy ? SPTheme.socialAmberColor : SPTheme.socialVioletColor;
    } else {
        self.statusCaptionLabel.hidden = YES;
        self.statusNavButton.tintColor = SPTheme.textPrimaryColor;
    }

    self.friendsValLabel.text = [NSString stringWithFormat:@"%ld", (long)u.friendsCount];
    self.followingValLabel.text = [NSString stringWithFormat:@"%ld", (long)u.followingCount];
    self.followersValLabel.text = [NSString stringWithFormat:@"%ld", (long)u.followersCount];

    if (self.isSelfProfile) {
        self.actionRow.hidden = YES;
        NSString *vis = [SPSocialManager shared].nowPlayingVisibility ?: u.nowPlayingVisibility ?: @"friends";
        if ([vis isEqualToString:@"public"]) self.visibilitySegment.selectedSegmentIndex = 0;
        else if ([vis isEqualToString:@"private"]) self.visibilitySegment.selectedSegmentIndex = 2;
        else self.visibilitySegment.selectedSegmentIndex = 1;
        [self.incognitoSwitch setOn:[SPSocialManager shared].incognitoListening animated:NO];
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
    // 未上传自定义头像时，点头像直达相册选图；已有头像时仅提供「更换照片 / 恢复默认」，与状态设置彻底分离
    if (self.user.avatarURL.length == 0) {
        [self openPhotoPicker];
        return;
    }
    __weak typeof(self) weakSelf = self;
    SPBottomSheetOption *pickOpt = [SPBottomSheetOption optionWithIcon:@"photo.on.rectangle.angled"
                                                             iconColor:SPTheme.accentColor
                                                                 title:@"从相册更换头像"
                                                              subtitle:nil
                                                              selected:NO
                                                                action:^{
        [weakSelf openPhotoPicker];
    }];
    SPBottomSheetOption *resetOpt = [SPBottomSheetOption optionWithIcon:@"arrow.counterclockwise"
                                                              iconColor:[UIColor sp_colorWithHex:0xEF4444]
                                                                  title:@"恢复默认首字母头像"
                                                               subtitle:nil
                                                               selected:NO
                                                                 action:^{
        [[SPSocialAPIClient shared] deleteAvatarWithCompletion:^(SPSocialUser *updated, NSError *err) {
            if (err) { [SPToast showMessage:err.localizedDescription]; return; }
            weakSelf.user = updated;
            [weakSelf renderUser];
            [[SPSocialManager shared] refreshProfileAndCounts:nil];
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

- (void)openPhotoPicker {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.selectionLimit = 1;
    config.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *first = results.firstObject;
    if (!first || ![first.itemProvider canLoadObjectOfClass:UIImage.class]) return;
    __weak typeof(self) weakSelf = self;
    [first.itemProvider loadObjectOfClass:UIImage.class completionHandler:^(__kindof id<NSItemProviderReading> object, NSError *error) {
        UIImage *img = [object isKindOfClass:UIImage.class] ? (UIImage *)object : nil;
        if (!img) return;
        NSData *jpegData = [weakSelf squareJPEGDataFromImage:img targetSide:320.0];
        if (!jpegData) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            [SPToast showMessage:@"正在上传头像..."];
            [[SPSocialAPIClient shared] uploadAvatarImageData:jpegData mimeType:@"image/jpeg" completion:^(SPSocialUser *updated, NSError *upErr) {
                if (upErr || !updated) {
                    [SPToast showMessage:upErr.localizedDescription ?: @"头像上传失败"];
                    return;
                }
                weakSelf.user = updated;
                [weakSelf renderUser];
                [[SPSocialManager shared] refreshProfileAndCounts:nil];
                [SPToast showMessage:@"头像已更新"];
            }];
        });
    }];
}

- (nullable NSData *)squareJPEGDataFromImage:(UIImage *)image targetSide:(CGFloat)side {
    CGSize src = image.size;
    if (src.width <= 0 || src.height <= 0) return nil;
    CGFloat minSide = MIN(src.width, src.height);
    CGFloat scale = side / minSide;
    CGSize drawSize = CGSizeMake(src.width * scale, src.height * scale);
    CGRect drawRect = CGRectMake((side - drawSize.width) * 0.5, (side - drawSize.height) * 0.5, drawSize.width, drawSize.height);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:fmt];
    UIImage *resized = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:drawRect];
    }];
    return UIImageJPEGRepresentation(resized, 0.82);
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
                                                                    headerIconColor:[UIColor sp_colorWithHex:0xEF4444]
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
        [self promptEditProfile];
        return;
    }
    if (!self.user) return;
    __weak typeof(self) weakSelf = self;
    SPBottomSheetOption *blockOpt = [SPBottomSheetOption optionWithIcon:@"hand.raised.fill"
                                                              iconColor:[UIColor sp_colorWithHex:0xEF4444]
                                                                  title:@"拉黑该用户"
                                                               subtitle:@"拉黑后自动清除双向关注且彼此不可见"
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
            [[SPSocialManager shared] refreshProfileAndCounts:nil];
            [SPToast showMessage:@"资料已更新"];
        }];
    }];
    [sheet presentFrom:self];
}

- (void)privacyChanged {
    [SPHaptics selection];
    NSArray<NSString *> *keys = @[@"public", @"friends", @"private"];
    NSInteger idx = self.visibilitySegment.selectedSegmentIndex;
    NSString *vis = (idx >= 0 && idx < 3) ? keys[idx] : @"friends";
    [[SPSocialManager shared] setNowPlayingVisibility:vis incognito:self.incognitoSwitch.isOn completion:^(NSError *err) {
        if (err) {
            [SPToast showMessage:err.localizedDescription ?: @"保存失败"];
        } else {
            [SPToast showMessage:@"播放隐私设置已保存"];
        }
    }];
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
