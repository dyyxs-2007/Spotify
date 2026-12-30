//
//  SPFriendsHubViewController.m
//  Spotify
//

#import "SPFriendsHubViewController.h"
#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPUserProfileViewController.h"
#import "SPChatViewController.h"
#import "SPListenRoomViewController.h"
#import "SPBottomSheetController.h"
#import "SPPlayerService.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"
#import "SPToast.h"
#import <SDWebImage/UIImageView+WebCache.h>

#pragma mark - Social User Cell

@interface SPSocialUserCell : UITableViewCell
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UIView *avatarCircle;
@property (nonatomic, strong) UILabel *avatarInitialLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UIView *onlineDot;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIView *nowPlayingStrip;
@property (nonatomic, strong) UIImageView *npCover;
@property (nonatomic, strong) UILabel *npText;
@property (nonatomic, strong) UIImageView *npPlayIcon;
@property (nonatomic, strong) SPScaleButton *actionButton;
@property (nonatomic, copy, nullable) void (^onActionTap)(void);
@property (nonatomic, copy, nullable) void (^onNowPlayingTap)(void);
+ (NSString *)reuseId;
- (void)configureWithUser:(SPSocialUser *)user showActivity:(BOOL)showActivity;
@end

@implementation SPSocialUserCell

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _cardView = [UIView new];
        _cardView.backgroundColor = SPTheme.elevatedColor;
        _cardView.layer.cornerRadius = SPRadiusMD;
        _cardView.layer.cornerCurve = kCACornerCurveContinuous;
        [self.contentView addSubview:_cardView];

        _avatarCircle = [UIView new];
        _avatarCircle.backgroundColor = [SPTheme avatarColorForSeed:@"friend"];
        _avatarCircle.layer.cornerRadius = 22.0;
        _avatarCircle.clipsToBounds = YES;
        [_cardView addSubview:_avatarCircle];

        _avatarInitialLabel = [UILabel new];
        _avatarInitialLabel.font = SPTheme.title2Font;
        _avatarInitialLabel.textColor = UIColor.whiteColor;
        _avatarInitialLabel.textAlignment = NSTextAlignmentCenter;
        [_avatarCircle addSubview:_avatarInitialLabel];

        _avatarImageView = [UIImageView new];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.clipsToBounds = YES;
        _avatarImageView.hidden = YES;
        [_avatarCircle addSubview:_avatarImageView];
        [_avatarImageView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.avatarCircle);
        }];

        _onlineDot = [UIView new];
        _onlineDot.layer.cornerRadius = 5.5;
        _onlineDot.layer.borderWidth = 2.0;
        _onlineDot.layer.borderColor = [SPTheme.elevatedColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
        [_cardView addSubview:_onlineDot];

        _nameLabel = [UILabel new];
        _nameLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
        _nameLabel.textColor = SPTheme.textPrimaryColor;
        [_cardView addSubview:_nameLabel];

        _statusLabel = [UILabel new];
        _statusLabel.font = SPTheme.captionFont;
        _statusLabel.textColor = SPTheme.textSecondaryColor;
        [_cardView addSubview:_statusLabel];

        _actionButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
        _actionButton.layer.cornerRadius = 15.0;
        _actionButton.layer.cornerCurve = kCACornerCurveContinuous;
        UIButtonConfiguration *actCfg = [UIButtonConfiguration plainButtonConfiguration];
        actCfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 12, 0, 12);
        actCfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
            NSMutableDictionary *d = [incoming mutableCopy];
            d[NSFontAttributeName] = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
            return d;
        };
        _actionButton.configuration = actCfg;
        [_actionButton addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
        [_cardView addSubview:_actionButton];

        _nowPlayingStrip = [UIView new];
        _nowPlayingStrip.backgroundColor = SPTheme.highlightColor;
        _nowPlayingStrip.layer.cornerRadius = SPRadiusSM;
        _nowPlayingStrip.layer.cornerCurve = kCACornerCurveContinuous;
        [_nowPlayingStrip addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(npTapped)]];
        [_cardView addSubview:_nowPlayingStrip];

        _npCover = [UIImageView new];
        _npCover.contentMode = UIViewContentModeScaleAspectFill;
        _npCover.clipsToBounds = YES;
        _npCover.layer.cornerRadius = SPRadiusXS;
        [_npCover sp_applyCoverChrome];
        [_nowPlayingStrip addSubview:_npCover];

        _npText = [UILabel new];
        _npText.font = SPTheme.captionFont;
        _npText.textColor = SPTheme.accentColor;
        [_nowPlayingStrip addSubview:_npText];

        _npPlayIcon = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"play.fill" size:11 weight:UIImageSymbolWeightBold]];
        _npPlayIcon.tintColor = SPTheme.textSecondaryColor;
        _npPlayIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_nowPlayingStrip addSubview:_npPlayIcon];

        [_cardView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.contentView).insets(UIEdgeInsetsMake(5, SPMarginHorizontal, 5, SPMarginHorizontal));
        }];
        [_avatarCircle mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.top.equalTo(self.cardView).offset(12);
            make.size.mas_equalTo(CGSizeMake(44, 44));
        }];
        [_avatarInitialLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.avatarCircle);
        }];
        [_onlineDot mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.bottom.equalTo(self.avatarCircle);
            make.size.mas_equalTo(CGSizeMake(11, 11));
        }];
        [_actionButton mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.cardView).offset(-12);
            make.centerY.equalTo(self.avatarCircle);
            make.height.mas_equalTo(30);
        }];
        [_actionButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_actionButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        [_nameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarCircle).offset(2);
            make.left.equalTo(self.avatarCircle.mas_right).offset(12);
            make.right.equalTo(self.actionButton.mas_left).offset(-8);
        }];
        [_statusLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.nameLabel.mas_bottom).offset(3);
            make.left.right.equalTo(self.nameLabel);
        }];
        [_nowPlayingStrip mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarCircle.mas_bottom).offset(10);
            make.left.equalTo(self.cardView).offset(12);
            make.right.equalTo(self.cardView).offset(-12);
            make.bottom.equalTo(self.cardView).offset(-12);
        }];
        [_npCover mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.nowPlayingStrip).offset(7);
            make.top.equalTo(self.nowPlayingStrip).offset(6);
            make.bottom.equalTo(self.nowPlayingStrip).offset(-6);
            make.size.mas_equalTo(CGSizeMake(24, 24));
        }];
        [_npPlayIcon mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.nowPlayingStrip).offset(-10);
            make.centerY.equalTo(self.nowPlayingStrip);
            make.size.mas_equalTo(CGSizeMake(14, 14));
        }];
        [_npText mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.npCover.mas_right).offset(8);
            make.right.equalTo(self.npPlayIcon.mas_left).offset(-8);
            make.centerY.equalTo(self.nowPlayingStrip);
        }];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshDynamicBorders];
    }
}

- (void)refreshDynamicBorders {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.cardView.layer.borderWidth = isLight ? (1.0 / UIScreen.mainScreen.scale) : 0;
    self.cardView.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.onlineDot.layer.borderColor = [SPTheme.elevatedColor resolvedColorWithTraitCollection:tc].CGColor;
    if (self.actionButton.layer.borderWidth > 0) {
        self.actionButton.layer.borderColor = [[SPTheme.textPrimaryColor colorWithAlphaComponent:0.22] resolvedColorWithTraitCollection:tc].CGColor;
    }
}

- (void)configureWithUser:(SPSocialUser *)user showActivity:(BOOL)showActivity {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    self.avatarCircle.backgroundColor = [SPTheme avatarColorForSeed:(user.userId ?: user.username ?: @"friend")];
    self.avatarInitialLabel.text = user.avatarInitial;
    NSString *absAvatar = [SPSocialAPIClient resolvedAbsoluteURLString:user.avatarURL];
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
    self.onlineDot.backgroundColor = user.online ? SPTheme.socialBlueColor : SPTheme.textTertiaryColor;
    [self refreshDynamicBorders];

    self.nameLabel.text = user.nickname;
    if (showActivity) {
        if (user.status.displayText.length > 0) {
            self.statusLabel.text = [NSString stringWithFormat:@"%@%@ · @%@",
                                     user.status.displayText,
                                     user.status.isBusy ? SPText(@" (忙碌)") : @"",
                                     user.username];
        } else if (user.nowPlaying && user.nowPlaying.isPlaying && user.nowPlaying.track.name.length > 0) {
            self.statusLabel.text = [NSString stringWithFormat:SPText(@"🎧 正在听 %@ · @%@"),
                                     user.nowPlaying.track.name,
                                     user.username];
        } else {
            self.statusLabel.text = [NSString stringWithFormat:@"@%@ · %@", user.username, user.online ? SPText(@"在线") : SPText(@"离线")];
        }
    } else {
        // 互关好友 / 关注 / 粉丝 / 搜索结果保持清爽联系人样式，仅在「好友动态」展示心情状态与当前听歌
        NSString *relTag = user.isFriend ? SPText(@"互关好友") : (user.isFollowedBy ? SPText(@"关注了你") : (user.online ? SPText(@"在线") : SPText(@"离线")));
        self.statusLabel.text = [NSString stringWithFormat:@"@%@ · %@", user.username, relTag];
    }

    if (user.isFriend) {
        self.actionButton.backgroundColor = UIColor.clearColor;
        self.actionButton.layer.borderWidth = 1.0;
        self.actionButton.layer.borderColor = [[SPTheme.textPrimaryColor colorWithAlphaComponent:0.22] resolvedColorWithTraitCollection:tc].CGColor;
        [self.actionButton setTitle:SPText(@"私聊") forState:UIControlStateNormal];
        [self.actionButton setTitleColor:SPTheme.textPrimaryColor forState:UIControlStateNormal];
    } else if (user.isFollowing) {
        self.actionButton.backgroundColor = SPTheme.highlightColor;
        self.actionButton.layer.borderWidth = 0;
        [self.actionButton setTitle:SPText(@"已关注") forState:UIControlStateNormal];
        [self.actionButton setTitleColor:SPTheme.textSecondaryColor forState:UIControlStateNormal];
    } else {
        self.actionButton.backgroundColor = SPTheme.selectedChipBackgroundColor;
        self.actionButton.layer.borderWidth = 0;
        [self.actionButton setTitle:(user.isFollowedBy ? SPText(@"回关") : SPText(@"关注")) forState:UIControlStateNormal];
        [self.actionButton setTitleColor:SPTheme.selectedChipTextColor forState:UIControlStateNormal];
    }

    BOOL hasRoom = showActivity && user.activeRoomId.length > 0;
    BOOL hasNP = showActivity && (user.nowPlaying != nil && user.nowPlaying.track != nil);
    if (hasRoom) {
        self.nowPlayingStrip.hidden = NO;
        self.nowPlayingStrip.backgroundColor = [SPTheme.socialBlueColor colorWithAlphaComponent:0.12];
        [self.npCover sp_setImageWithURLString:user.nowPlaying.track.coverURL placeholderColor:SPTheme.highlightColor];
        self.npText.textColor = SPTheme.socialBlueColor;
        self.npText.text = [NSString stringWithFormat:SPText(@"一起听「%@」"), user.activeRoomName ?: SPText(@"房间")];
        self.npPlayIcon.image = [SPTheme symbol:@"headphones" size:12 weight:UIImageSymbolWeightSemibold];
        self.npPlayIcon.tintColor = SPTheme.socialBlueColor;
        [self.nowPlayingStrip mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarCircle.mas_bottom).offset(10);
            make.left.equalTo(self.cardView).offset(12);
            make.right.equalTo(self.cardView).offset(-12);
            make.bottom.equalTo(self.cardView).offset(-12);
            make.height.mas_equalTo(36);
        }];
    } else if (hasNP) {
        self.nowPlayingStrip.hidden = NO;
        self.nowPlayingStrip.backgroundColor = SPTheme.highlightColor;
        [self.npCover sp_setImageWithURLString:user.nowPlaying.track.coverURL placeholderColor:SPTheme.highlightColor];
        NSString *glyph = user.nowPlaying.isPlaying ? @"♪ " : @"⏸ ";
        NSString *trackTitle = user.nowPlaying.track.name ?: @"";
        NSString *artist = [user.nowPlaying.track artistNames] ?: @"";
        NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:glyph attributes:@{
            NSForegroundColorAttributeName: SPTheme.accentColor,
            NSFontAttributeName: [SPTheme fontOfSize:12 weight:UIFontWeightBold],
        }];
        [attr appendAttributedString:[[NSAttributedString alloc] initWithString:trackTitle attributes:@{
            NSForegroundColorAttributeName: SPTheme.textPrimaryColor,
            NSFontAttributeName: [SPTheme fontOfSize:12 weight:UIFontWeightSemibold],
        }]];
        if (artist.length > 0) {
            [attr appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" · %@", artist] attributes:@{
                NSForegroundColorAttributeName: SPTheme.textSecondaryColor,
                NSFontAttributeName: [SPTheme fontOfSize:12 weight:UIFontWeightRegular],
            }]];
        }
        self.npText.attributedText = attr;
        self.npPlayIcon.image = [SPTheme symbol:@"play.fill" size:11 weight:UIImageSymbolWeightBold];
        self.npPlayIcon.tintColor = SPTheme.textSecondaryColor;
        [self.nowPlayingStrip mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarCircle.mas_bottom).offset(10);
            make.left.equalTo(self.cardView).offset(12);
            make.right.equalTo(self.cardView).offset(-12);
            make.bottom.equalTo(self.cardView).offset(-12);
            make.height.mas_equalTo(36);
        }];
    } else {
        self.nowPlayingStrip.hidden = YES;
        [self.nowPlayingStrip mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarCircle.mas_bottom).offset(0);
            make.left.right.equalTo(self.cardView);
            make.bottom.equalTo(self.cardView).offset(-12);
            make.height.mas_equalTo(0);
        }];
    }
}

- (void)actionTapped {
    if (self.onActionTap) self.onActionTap();
}

- (void)npTapped {
    if (self.onNowPlayingTap) self.onNowPlayingTap();
}

@end

#pragma mark - SPFriendsHubViewController

@interface SPFriendsHubViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIView *navHairline;
@property (nonatomic, strong) UIView *searchBox;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UIScrollView *chipScroll;
@property (nonatomic, copy) NSArray<UIButton *> *chipButtons;
@property (nonatomic, assign) NSInteger selectedTab; // 0:动态 1:好友 2:关注 3:粉丝
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray<SPSocialUser *> *searchResults;
@property (nonatomic, assign) BOOL isSearching;
@property (nonatomic, assign) NSInteger searchToken;
@end

@implementation SPFriendsHubViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    _searchResults = @[];
    _selectedTab = MAX(0, MIN(3, self.initialTab));
    [self setupViews];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadDisplay)
                                                 name:SPSocialStateDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyThemeRefresh)
                                                 name:SPThemeDidChangeNotification
                                               object:nil];
    [[SPSocialManager shared] refreshFriendsAndActivity:nil];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applyThemeRefresh];
    }
}

- (void)applyThemeRefresh {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL focused = self.searchField.isFirstResponder;
    self.searchBox.layer.borderWidth = focused ? 1.5 : (1.0 / UIScreen.mainScreen.scale);
    self.searchBox.layer.borderColor = [(focused ? SPTheme.socialBlueColor : SPTheme.separatorColor) resolvedColorWithTraitCollection:tc].CGColor;
    [self updateChipStyles];
    [self.tableView reloadData];
}

- (void)setupViews {
    UIView *navBar = [UIView new];
    [self.view addSubview:navBar];

    SPScaleButton *backBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [backBtn sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    backBtn.tintColor = SPTheme.textPrimaryColor;
    [backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:backBtn];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = SPText(@"好友与动态");
    titleLabel.font = SPTheme.title1Font;
    titleLabel.textColor = SPTheme.textPrimaryColor;
    [navBar addSubview:titleLabel];

    _navHairline = [UIView new];
    _navHairline.backgroundColor = SPTheme.separatorColor;
    _navHairline.alpha = 0.0;
    [navBar addSubview:_navHairline];

    // Search bar
    UIView *searchBox = [UIView new];
    searchBox.backgroundColor = SPTheme.elevatedColor;
    searchBox.layer.cornerRadius = SPRadiusSM;
    searchBox.layer.cornerCurve = kCACornerCurveContinuous;
    searchBox.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    searchBox.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _searchBox = searchBox;
    [self.view addSubview:searchBox];

    UIImageView *sIcon = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"magnifyingglass" size:15 weight:UIImageSymbolWeightMedium]];
    sIcon.tintColor = SPTheme.textSecondaryColor;
    [searchBox addSubview:sIcon];

    _searchField = [UITextField new];
    _searchField.placeholder = SPText(@"搜索用户名或昵称");
    _searchField.font = SPTheme.subheadFont;
    _searchField.textColor = SPTheme.textPrimaryColor;
    _searchField.tintColor = SPTheme.socialBlueColor;
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchField.delegate = self;
    [_searchField addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
    [searchBox addSubview:_searchField];

    // Filter chips
    NSArray<NSString *> *titles = @[SPText(@"好友动态"), SPText(@"互关好友"), SPText(@"关注"), SPText(@"粉丝")];
    NSMutableArray<UIButton *> *btns = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
        cfg.title = titles[i];
        cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 13, 6, 13);
        cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *inAttrs) {
            NSMutableDictionary *d = [inAttrs mutableCopy];
            d[NSFontAttributeName] = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
            return d;
        };
        SPScaleButton *b = [SPScaleButton buttonWithConfiguration:cfg primaryAction:nil];
        b.tag = i;
        [b addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [btns addObject:b];
    }
    _chipButtons = btns;
    [self updateChipStyles];

    UIStackView *chipStack = [[UIStackView alloc] initWithArrangedSubviews:btns];
    chipStack.axis = UILayoutConstraintAxisHorizontal;
    chipStack.spacing = 8;
    UIScrollView *chipScroll = [UIScrollView new];
    self.chipScroll = chipScroll;
    chipScroll.showsHorizontalScrollIndicator = NO;
    chipScroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:chipScroll];
    [chipScroll addSubview:chipStack];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    if (@available(iOS 15.0, *)) {
        _tableView.sectionHeaderTopPadding = 0;
    }
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 96;
    _tableView.contentInset = UIEdgeInsetsMake(4, 0, 24, 0);
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPSocialUserCell.class forCellReuseIdentifier:[SPSocialUserCell reuseId]];
    UIRefreshControl *rc = [UIRefreshControl new];
    rc.tintColor = SPTheme.socialBlueColor;
    [rc addTarget:self action:@selector(pullRefresh:) forControlEvents:UIControlEventValueChanged];
    _tableView.refreshControl = rc;
    [self.view addSubview:_tableView];

    _emptyLabel = [UILabel new];
    _emptyLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
    _emptyLabel.textColor = SPTheme.textSecondaryColor;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];

    [navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(48);
    }];
    [backBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(navBar).offset(8);
        make.bottom.equalTo(navBar).offset(-2);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(backBtn.mas_right).offset(4);
        make.centerY.equalTo(backBtn);
    }];
    [_navHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(navBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [searchBox mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom).offset(6);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
        make.height.mas_equalTo(40);
    }];
    [sIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(searchBox).offset(12);
        make.centerY.equalTo(searchBox);
        make.size.mas_equalTo(CGSizeMake(16, 16));
    }];
    [_searchField mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(sIcon.mas_right).offset(8);
        make.right.equalTo(searchBox).offset(-8);
        make.top.bottom.equalTo(searchBox);
    }];
    [chipScroll mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(searchBox.mas_bottom).offset(12);
        make.left.right.equalTo(self.view);
        make.height.mas_equalTo(36);
    }];
    chipStack.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *content = chipScroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [chipStack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:SPMarginHorizontal],
        [chipStack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-SPMarginHorizontal],
        [chipStack.topAnchor constraintEqualToAnchor:content.topAnchor],
        [chipStack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [chipStack.heightAnchor constraintEqualToAnchor:chipScroll.frameLayoutGuide.heightAnchor]
    ]];
    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(chipScroll.mas_bottom).offset(8);
        make.left.right.bottom.equalTo(self.view);
    }];
    [_emptyLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.tableView);
        make.left.equalTo(self.view).offset(32);
        make.right.equalTo(self.view).offset(-32);
    }];
}

- (void)updateChipStyles {
    for (UIButton *b in self.chipButtons) {
        BOOL sel = (b.tag == self.selectedTab);
        UIButtonConfiguration *cfg = [b.configuration copy];
        cfg.baseBackgroundColor = sel ? SPTheme.selectedChipBackgroundColor : SPTheme.highlightColor;
        cfg.baseForegroundColor = sel ? SPTheme.selectedChipTextColor : SPTheme.textPrimaryColor;
        b.configuration = cfg;
    }
}

- (NSArray<SPSocialUser *> *)currentItems {
    if (self.isSearching) return self.searchResults;
    SPSocialManager *mgr = [SPSocialManager shared];
    switch (self.selectedTab) {
        case 1: return mgr.friends;
        case 2: return mgr.following;
        case 3: return mgr.followers;
        default: return mgr.activityFeed;
    }
}

- (void)reloadDisplay {
    NSArray *items = [self currentItems];
    self.emptyLabel.hidden = (items.count > 0);
    if (![SPSocialManager shared].isCloudSessionActive) {
        self.emptyLabel.text = SPText(@"请先登录云端社交账号以查看好友与动态");
    } else if (self.isSearching) {
        self.emptyLabel.text = SPText(@"未找到匹配的用户");
    } else if (self.selectedTab == 1) {
        self.emptyLabel.text = SPText(@"还没有互关好友\n在上方搜索用户名，双方互相关注即自动成为好友");
    } else {
        self.emptyLabel.text = SPText(@"暂无内容，去上方搜索栏关注你的第一个好友吧");
    }
    [self.tableView reloadData];
}

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)chipTapped:(UIButton *)sender {
    [SPHaptics light];
    if (self.isSearching || self.searchField.text.length > 0) {
        self.searchToken += 1;
        self.isSearching = NO;
        self.searchField.text = @"";
        self.searchResults = @[];
        [self.searchField resignFirstResponder];
    }
    UIScrollView *scroll = self.chipScroll;
    CGRect frame = [sender convertRect:sender.bounds toView:scroll];
    [scroll scrollRectToVisible:CGRectInset(frame, -SPMarginHorizontal, 0) animated:!UIAccessibilityIsReduceMotionEnabled()];
    self.selectedTab = sender.tag;
    [self updateChipStyles];
    [self reloadDisplay];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    CGFloat offsetY = scrollView.contentOffset.y + scrollView.adjustedContentInset.top;
    self.navHairline.alpha = MIN(MAX(offsetY / 24.0, 0.0), 1.0);
}

- (void)pullRefresh:(UIRefreshControl *)rc {
    __weak typeof(self) weakSelf = self;
    [[SPSocialManager shared] refreshFriendsAndActivity:^{
        [rc endRefreshing];
        [weakSelf reloadDisplay];
    }];
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    self.searchBox.layer.borderWidth = 1.5;
    self.searchBox.layer.borderColor = [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc].CGColor;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    self.searchBox.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.searchBox.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
}

- (void)searchChanged {
    NSString *q = [self.searchField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    self.isSearching = (q.length > 0);
    self.searchToken += 1;
    NSInteger myToken = self.searchToken;
    if (!self.isSearching) {
        self.searchResults = @[];
        [self reloadDisplay];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.searchToken != myToken) return;
        [[SPSocialAPIClient shared] searchUsersWithQuery:q completion:^(NSArray<SPSocialUser *> *users, NSError *error) {
            if (strongSelf.searchToken != myToken) return;
            if (!error && users) {
                strongSelf.searchResults = users;
                [strongSelf reloadDisplay];
            }
        }];
    });
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self searchChanged];
    return YES;
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self currentItems].count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SPSocialUserCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPSocialUserCell reuseId] forIndexPath:indexPath];
    SPSocialUser *user = [self currentItems][indexPath.row];
    BOOL showActivity = (!self.isSearching && self.selectedTab == 0);
    [cell configureWithUser:user showActivity:showActivity];

    __weak typeof(self) weakSelf = self;
    cell.onActionTap = ^{
        [SPHaptics light];
        if (user.isFriend) {
            [[SPSocialAPIClient shared] openConversationWithPeerId:user.userId completion:^(SPSocialConversation *conv, NSError *err) {
                if (conv && !err) {
                    [weakSelf.navigationController pushViewController:[[SPChatViewController alloc] initWithConversation:conv] animated:YES];
                } else {
                    [SPToast showMessage:err.localizedDescription ?: SPText(@"无法打开私聊")];
                }
            }];
        } else if (user.isFollowing) {
            [[SPSocialAPIClient shared] unfollowUserId:user.userId completion:^(BOOL ok, NSError *err) {
                if (!err) {
                    [SPToast showMessage:SPText(@"已取消关注")];
                    [[SPSocialManager shared] refreshFriendsAndActivity:nil];
                    [[SPSocialManager shared] refreshProfileAndCounts:nil];
                    if (weakSelf.isSearching) [weakSelf searchChanged];
                }
            }];
        } else {
            [[SPSocialAPIClient shared] followUserId:user.userId completion:^(BOOL following, BOOL isFriend, NSString *msg, NSError *err) {
                if (err) { [SPToast showMessage:err.localizedDescription]; return; }
                [SPToast showMessage:msg ?: (isFriend ? SPText(@"已互关成为好友") : SPText(@"关注成功"))];
                [[SPSocialManager shared] refreshFriendsAndActivity:nil];
                [[SPSocialManager shared] refreshProfileAndCounts:nil];
                if (weakSelf.isSearching) [weakSelf searchChanged];
            }];
        }
    };

    cell.onNowPlayingTap = ^{
        [SPHaptics medium];
        if (user.activeRoomId.length > 0) {
            [[SPSocialManager shared] joinRoomWithId:user.activeRoomId inviteCode:nil completion:^(SPSocialRoom *room, NSError *err) {
                if (room && !err) {
                    [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
                } else {
                    [SPToast showMessage:err.localizedDescription ?: SPText(@"加入房间失败")];
                }
            }];
        } else if (user.nowPlaying.track) {
            [[SPPlayerService shared] playTracks:@[user.nowPlaying.track]
                                      startIndex:0
                                    contextTitle:[NSString stringWithFormat:SPText(@"%@ 正在听"), user.nickname]];
            [SPToast showMessage:[NSString stringWithFormat:SPText(@"正在播放「%@」"), user.nowPlaying.track.name]];
        }
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    SPSocialUser *user = [self currentItems][indexPath.row];
    [self.navigationController pushViewController:[[SPUserProfileViewController alloc] initWithUser:user] animated:YES];
}

- (nullable UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
  trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray<SPSocialUser *> *items = [self currentItems];
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)items.count) return nil;
    SPSocialUser *user = items[indexPath.row];
    if (!user.isFriend) return nil;

    __weak typeof(self) weakSelf = self;
    UIContextualAction *removeAct = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                            title:SPText(@"删除好友")
                                                                          handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        completionHandler(YES);
        [weakSelf confirmRemoveFriend:user];
    }];
    removeAct.backgroundColor = SPTheme.dangerColor;
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[removeAct]];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}

- (void)confirmRemoveFriend:(SPSocialUser *)user {
    if (!user || user.userId.length == 0) return;
    [SPHaptics medium];
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController confirmSheetWithTitle:SPText(@"删除好友")
                                                                           subtitle:[NSString stringWithFormat:SPText(@"删除 %@ 后将解除双方互关好友关系，不会拉黑对方，后续仍可重新关注。"), user.nickname ?: user.username ?: SPText(@"该好友")]
                                                                         headerIcon:@"person.badge.minus"
                                                                    headerIconColor:SPTheme.dangerColor
                                                                      highlightCode:nil
                                                                       primaryTitle:SPText(@"确认删除好友")
                                                                        destructive:YES
                                                                             action:^{
        [[SPSocialAPIClient shared] removeFriendUserId:user.userId completion:^(BOOL success, NSError *error) {
            if (error) { [SPToast showMessage:error.localizedDescription ?: SPText(@"删除失败")]; return; }
            [SPToast showMessage:SPText(@"已删除好友")];
            [[SPSocialManager shared] refreshFriendsAndActivity:nil];
            [[SPSocialManager shared] refreshProfileAndCounts:nil];
            if (weakSelf.isSearching) [weakSelf searchChanged];
        }];
    }];
    [sheet presentFrom:self];
}

@end
