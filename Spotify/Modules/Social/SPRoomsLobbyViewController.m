//
//  SPRoomsLobbyViewController.m
//  Spotify
//

#import "SPRoomsLobbyViewController.h"
#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPListenRoomViewController.h"
#import "SPPlayerService.h"
#import "SPBottomSheetController.h"
#import "SPGradientView.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"
#import "SPToast.h"

static UIColor *SPLobbyInversePrimaryColor(void) {
    return SPTheme.selectedChipTextColor;
}

@interface SPRoomLobbyCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
+ (NSString *)reuseId;
- (void)configureWithRoom:(SPSocialRoom *)room;
@end

@implementation SPRoomLobbyCell

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [UIView new];
        _card.backgroundColor = SPTheme.elevatedColor;
        _card.layer.cornerRadius = SPRadiusMD;
        _card.layer.cornerCurve = kCACornerCurveContinuous;
        [self.contentView addSubview:_card];

        _coverView = [UIImageView new];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 10.0;
        _coverView.backgroundColor = SPTheme.highlightColor;
        [_coverView sp_applyCoverChrome];
        [_card addSubview:_coverView];

        _nameLabel = [UILabel new];
        _nameLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
        _nameLabel.textColor = SPTheme.textPrimaryColor;
        [_card addSubview:_nameLabel];

        _subLabel = [UILabel new];
        _subLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        _subLabel.textColor = SPTheme.textSecondaryColor;
        [_card addSubview:_subLabel];

        _badgeLabel = [UILabel new];
        _badgeLabel.font = [SPTheme monospacedDigitFontOfSize:11 weight:UIFontWeightBold];
        _badgeLabel.textColor = SPTheme.socialBlueColor;
        _badgeLabel.backgroundColor = [SPTheme.socialBlueColor colorWithAlphaComponent:0.14];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.layer.cornerRadius = 11.0;
        _badgeLabel.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        _badgeLabel.clipsToBounds = YES;
        [_badgeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_badgeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_card addSubview:_badgeLabel];

        [_card mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.contentView).insets(UIEdgeInsetsMake(5, SPMarginHorizontal, 5, SPMarginHorizontal));
        }];
        [_coverView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.top.equalTo(self.card).offset(12);
            make.bottom.equalTo(self.card).offset(-12);
            make.size.mas_equalTo(CGSizeMake(52, 52));
        }];
        [_badgeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.card).offset(-12);
            make.centerY.equalTo(self.card);
            make.height.mas_equalTo(22);
            make.width.mas_greaterThanOrEqualTo(54);
        }];
        [_nameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.coverView).offset(4);
            make.left.equalTo(self.coverView.mas_right).offset(12);
            make.right.equalTo(self.badgeLabel.mas_left).offset(-8);
        }];
        [_subLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.nameLabel.mas_bottom).offset(4);
            make.left.right.equalTo(self.nameLabel);
        }];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshCardBorders];
    }
}

- (void)refreshCardBorders {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.card.backgroundColor = SPTheme.roomCardSurfaceColor;
    self.card.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.card.layer.borderColor = isLight
        ? [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
    self.badgeLabel.layer.borderColor = [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.32].CGColor;
}

- (void)configureWithRoom:(SPSocialRoom *)room {
    [self refreshCardBorders];
    self.nameLabel.text = room.name;
    if (room.currentTrack) {
        [self.coverView sp_setImageWithURLString:room.currentTrack.coverURL placeholderColor:SPTheme.highlightColor];
        self.subLabel.text = [NSString stringWithFormat:@"♪ %@ · %@", room.currentTrack.name, [room.currentTrack artistNames]];
    } else {
        self.coverView.image = [SPTheme symbol:@"headphones" size:24 weight:UIImageSymbolWeightMedium];
        self.coverView.tintColor = SPTheme.socialBlueColor;
        self.subLabel.text = [NSString stringWithFormat:NSLocalizedString(@"等待点歌 · 邀请码 %@", nil), room.inviteCode];
    }
    self.badgeLabel.text = [NSString stringWithFormat:NSLocalizedString(@" %lu 人 ", nil), (unsigned long)room.members.count];
}

@end

@interface SPRoomsLobbyViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) SPGradientView *ambientBg;
@property (nonatomic, strong) UIView *decorRingOuter;
@property (nonatomic, strong) UIView *decorRingInner;
@property (nonatomic, strong) SPScaleButton *createBtn;
@property (nonatomic, strong) UIView *inviteBar;
@property (nonatomic, strong) UITextField *inviteField;
@property (nonatomic, strong) SPScaleButton *joinCodeBtn;
@property (nonatomic, strong) UIView *activeBanner;
@property (nonatomic, strong) UILabel *activeBannerLabel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray<SPSocialRoom *> *rooms;
@end

@implementation SPRoomsLobbyViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    _rooms = @[];
    [self setupViews];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(updateActiveBanner)
                                                 name:SPSocialRoomDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyThemeRefresh)
                                                 name:SPThemeDidChangeNotification
                                               object:nil];
    [self applyThemeRefresh];
    [self updateActiveBanner];
    [self fetchRooms];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applyThemeRefresh];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateActiveBanner];
    [self fetchRooms];
}

- (void)setupViews {
    // 顶部星海蓝氛围渐层（呼应启动页 Slide 3 的深邃静谧层次）
    _ambientBg = [SPGradientView new];
    _ambientBg.locations = @[@0.0, @0.58, @1.0];
    [self.view addSubview:_ambientBg];

    _decorRingOuter = [UIView new];
    _decorRingOuter.userInteractionEnabled = NO;
    _decorRingOuter.layer.cornerRadius = 116.0;
    _decorRingOuter.layer.borderWidth = 1.0;
    [self.view addSubview:_decorRingOuter];

    _decorRingInner = [UIView new];
    _decorRingInner.userInteractionEnabled = NO;
    _decorRingInner.layer.cornerRadius = 78.0;
    _decorRingInner.layer.borderWidth = 1.0;
    [self.view addSubview:_decorRingInner];

    UIView *navBar = [UIView new];
    [self.view addSubview:navBar];

    SPScaleButton *backBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [backBtn sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    backBtn.tintColor = SPTheme.textPrimaryColor;
    [backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:backBtn];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = NSLocalizedString(@"一起听房间", nil);
    titleLabel.font = SPTheme.title1Font;
    titleLabel.textColor = SPTheme.textPrimaryColor;
    [navBar addSubview:titleLabel];

    // 主行动按钮：沿用启动页/Spotify 标志性高对比中性胶囊（深色纯白 / 浅色曜石黑），告别刺眼绿条
    SPScaleButton *createBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    createBtn.backgroundColor = SPTheme.selectedChipBackgroundColor;
    createBtn.layer.cornerRadius = 24.0;
    createBtn.layer.cornerCurve = kCACornerCurveContinuous;
    createBtn.layer.shadowColor = UIColor.blackColor.CGColor;
    createBtn.layer.shadowOffset = CGSizeMake(0, 6);
    createBtn.layer.shadowRadius = 16.0;
    UIButtonConfiguration *createCfg = [UIButtonConfiguration plainButtonConfiguration];
    createCfg.title = NSLocalizedString(@"创建一起听房间", nil);
    createCfg.image = [SPTheme symbol:@"plus.circle.fill" size:16 weight:UIImageSymbolWeightBold];
    createCfg.imagePadding = 8.0;
    createCfg.baseForegroundColor = SPLobbyInversePrimaryColor();
    createCfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *d = [incoming mutableCopy];
        d[NSFontAttributeName] = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
        return d;
    };
    createBtn.configuration = createCfg;
    [createBtn addTarget:self action:@selector(createRoomTapped) forControlEvents:UIControlEventTouchUpInside];
    _createBtn = createBtn;
    [self.view addSubview:createBtn];

    // 次级内联输入栏：输入 6 位邀请码直接加入（磨砂边框，聚焦星海蓝）
    _inviteBar = [UIView new];
    _inviteBar.layer.cornerRadius = SPRadiusMD;
    _inviteBar.layer.cornerCurve = kCACornerCurveContinuous;
    _inviteBar.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    [self.view addSubview:_inviteBar];

    UIImageView *keyIcon = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"key.horizontal" size:15 weight:UIImageSymbolWeightMedium]];
    keyIcon.tintColor = SPTheme.textSecondaryColor;
    keyIcon.contentMode = UIViewContentModeScaleAspectFit;
    [_inviteBar addSubview:keyIcon];

    _inviteField = [UITextField new];
    _inviteField.placeholder = NSLocalizedString(@"输入 6 位好友邀请码加入...", nil);
    _inviteField.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
    _inviteField.textColor = SPTheme.textPrimaryColor;
    _inviteField.tintColor = SPTheme.socialBlueColor;
    _inviteField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    _inviteField.autocorrectionType = UITextAutocorrectionTypeNo;
    _inviteField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _inviteField.returnKeyType = UIReturnKeyJoin;
    _inviteField.delegate = self;
    [_inviteField addTarget:self action:@selector(inviteCodeChanged) forControlEvents:UIControlEventEditingChanged];
    [_inviteBar addSubview:_inviteField];

    _joinCodeBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _joinCodeBtn.backgroundColor = SPTheme.highlightColor;
    _joinCodeBtn.layer.cornerRadius = 15.0;
    _joinCodeBtn.layer.cornerCurve = kCACornerCurveContinuous;
    [_joinCodeBtn setTitle:NSLocalizedString(@"加入", nil) forState:UIControlStateNormal];
    [_joinCodeBtn setTitleColor:SPTheme.textSecondaryColor forState:UIControlStateNormal];
    _joinCodeBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightBold];
    [_joinCodeBtn addTarget:self action:@selector(joinByCodeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_inviteBar addSubview:_joinCodeBtn];

    [keyIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.inviteBar).offset(14);
        make.centerY.equalTo(self.inviteBar);
        make.size.mas_equalTo(CGSizeMake(18, 18));
    }];
    [_joinCodeBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.inviteBar).offset(-7);
        make.centerY.equalTo(self.inviteBar);
        make.size.mas_equalTo(CGSizeMake(58, 30));
    }];
    [_inviteField mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(keyIcon.mas_right).offset(10);
        make.right.equalTo(self.joinCodeBtn.mas_left).offset(-8);
        make.top.bottom.equalTo(self.inviteBar);
    }];

    _activeBanner = [UIView new];
    _activeBanner.backgroundColor = [SPTheme.socialBlueColor colorWithAlphaComponent:0.14];
    _activeBanner.layer.cornerRadius = SPRadiusMD;
    _activeBanner.layer.cornerCurve = kCACornerCurveContinuous;
    _activeBanner.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _activeBanner.clipsToBounds = YES;
    _activeBanner.hidden = YES;
    [_activeBanner addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(returnToActiveRoom)]];
    [self.view addSubview:_activeBanner];

    _activeBannerLabel = [UILabel new];
    _activeBannerLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    _activeBannerLabel.textColor = SPTheme.socialBlueColor;
    [_activeBanner addSubview:_activeBannerLabel];
    [_activeBannerLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.activeBanner).offset(14);
        make.right.equalTo(self.activeBanner).offset(-14);
        make.top.equalTo(self.activeBanner).offset(12).priorityMedium();
        make.bottom.equalTo(self.activeBanner).offset(-12).priorityMedium();
    }];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    if (@available(iOS 15.0, *)) {
        _tableView.sectionHeaderTopPadding = 0;
    }
    _tableView.contentInset = UIEdgeInsetsMake(0, 0, 20, 0);
    _tableView.rowHeight = 86.0;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPRoomLobbyCell.class forCellReuseIdentifier:[SPRoomLobbyCell reuseId]];
    UIRefreshControl *rc = [UIRefreshControl new];
    rc.tintColor = SPTheme.socialBlueColor;
    [rc addTarget:self action:@selector(fetchRooms) forControlEvents:UIControlEventValueChanged];
    _tableView.refreshControl = rc;
    [self.view addSubview:_tableView];

    _emptyLabel = [UILabel new];
    _emptyLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
    _emptyLabel.textColor = SPTheme.textSecondaryColor;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];

    [_ambientBg mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(260);
    }];
    [_decorRingOuter mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.view).offset(120);
        make.top.equalTo(self.view).offset(-44);
        make.size.mas_equalTo(CGSizeMake(232, 232));
    }];
    [_decorRingInner mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.decorRingOuter);
        make.size.mas_equalTo(CGSizeMake(156, 156));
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
    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(backBtn.mas_right).offset(4);
        make.centerY.equalTo(backBtn);
    }];
    [createBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom).offset(10);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
        make.height.mas_equalTo(48);
    }];
    [_inviteBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(createBtn.mas_bottom).offset(10);
        make.left.right.equalTo(createBtn);
        make.height.mas_equalTo(44);
    }];
    [_activeBanner mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.inviteBar.mas_bottom).offset(12);
        make.left.right.equalTo(createBtn);
    }];
    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.activeBanner.mas_bottom).offset(10);
        make.left.right.bottom.equalTo(self.view);
    }];
    [_emptyLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.tableView);
        make.left.equalTo(self.view).offset(32);
        make.right.equalTo(self.view).offset(-32);
    }];
}

- (void)applyThemeRefresh {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *ocean = [SPTheme.oceanTopColor resolvedColorWithTraitCollection:tc];
    UIColor *bg = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc];
    self.ambientBg.colors = @[
        ocean,
        [ocean colorWithAlphaComponent:(isLight ? 0.35 : 0.30)],
        bg
    ];

    UIColor *ringOuterCol = isLight
        ? [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.10]
        : [UIColor colorWithWhite:1.0 alpha:0.055];
    UIColor *ringInnerCol = isLight
        ? [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.16]
        : [UIColor colorWithWhite:1.0 alpha:0.085];
    self.decorRingOuter.layer.borderColor = ringOuterCol.CGColor;
    self.decorRingInner.layer.borderColor = ringInnerCol.CGColor;

    self.createBtn.layer.shadowOpacity = isLight ? 0.14f : 0.28f;
    self.inviteBar.backgroundColor = SPTheme.roomCardSurfaceColor;
    BOOL focused = self.inviteField.isFirstResponder;
    self.inviteBar.layer.borderWidth = focused ? 1.5 : (1.0 / UIScreen.mainScreen.scale);
    self.inviteBar.layer.borderColor = focused
        ? [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc].CGColor
        : (isLight ? [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor
                   : [UIColor colorWithWhite:1.0 alpha:0.10].CGColor);

    self.activeBanner.layer.borderColor = [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.38].CGColor;
    [self.tableView reloadData];
}

- (void)updateActiveBanner {
    SPSocialRoom *r = [SPSocialManager shared].activeRoom;
    self.activeBanner.hidden = (r == nil);
    if (r) {
        self.activeBannerLabel.text = [NSString stringWithFormat:NSLocalizedString(@"🎧 正在房间「%@」中（%lu 人）· 点击返回 →", nil),
                                       r.name, (unsigned long)r.members.count];
    }
    [self.activeBanner mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.inviteBar.mas_bottom).offset(r ? 12 : 0);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
        if (!r) make.height.mas_equalTo(0);
    }];
}

- (void)fetchRooms {
    if (![SPSocialManager shared].isCloudSessionActive) {
        [self.tableView.refreshControl endRefreshing];
        self.emptyLabel.hidden = NO;
        self.emptyLabel.text = NSLocalizedString(@"请先登录云端社交账号使用一起听房间", nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchRoomsWithCompletion:^(NSArray<SPSocialRoom *> *rooms, NSError *error) {
        [weakSelf.tableView.refreshControl endRefreshing];
        if (!error && rooms) {
            weakSelf.rooms = rooms;
            weakSelf.emptyLabel.hidden = (rooms.count > 0);
            weakSelf.emptyLabel.text = NSLocalizedString(@"当前还没有活跃房间\n点击上方「创建一起听房间」，邀请好友同步听歌聊天吧", nil);
            [weakSelf.tableView reloadData];
        }
    }];
}

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)returnToActiveRoom {
    [SPHaptics light];
    [self.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self applyThemeRefresh];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [self applyThemeRefresh];
}

- (void)inviteCodeChanged {
    NSString *code = [self.inviteField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL ready = code.length >= 4;
    self.joinCodeBtn.backgroundColor = ready ? SPTheme.socialBlueColor : SPTheme.highlightColor;
    [self.joinCodeBtn setTitleColor:(ready ? SPLobbyInversePrimaryColor() : SPTheme.textSecondaryColor) forState:UIControlStateNormal];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self joinByCodeTapped];
    return YES;
}

- (void)createRoomTapped {
    [SPHaptics light];
    [self.view endEditing:YES];
    SPBottomSheetField *nameField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"房间名称", nil)
                                                           initialText:NSLocalizedString(@"深夜一起听", nil)
                                                           placeholder:NSLocalizedString(@"例如：深夜写代码电台", nil)];
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"创建一起听房间", nil)
                                                                        subtitle:NSLocalizedString(@"与好友实时同步播放进度、共享点歌队列与聊天", nil)
                                                                      headerIcon:@"headphones"
                                                                 headerIconColor:SPTheme.socialBlueColor
                                                                          fields:@[nameField]
                                                                    primaryTitle:NSLocalizedString(@"立即创建", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *raw = values.firstObject ?: @"";
        NSString *name = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (name.length == 0) name = NSLocalizedString(@"深夜一起听", nil);
        NSString *mode = (segIdx == 1) ? @"host_only" : @"everyone";
        [[SPSocialManager shared] createAndJoinRoomNamed:name
                                                 privacy:@"friends"
                                             controlMode:mode
                                            initialTrack:[SPPlayerService shared].currentTrack
                                              completion:^(SPSocialRoom *room, NSError *err) {
            if (err || !room) { [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"创建失败", nil)]; return; }
            [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
        }];
    }];
    sheet.segmentTitle = NSLocalizedString(@"切歌与控播权限", nil);
    sheet.segmentItems = @[NSLocalizedString(@"所有人均可切歌", nil), NSLocalizedString(@"仅房主控播", nil)];
    sheet.initialSegmentIndex = 0;
    [sheet presentFrom:self];
}

- (void)joinByCodeTapped {
    [SPHaptics light];
    [self.view endEditing:YES];
    NSString *code = [[self.inviteField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] uppercaseString];
    if (code.length < 4) {
        [SPToast showMessage:NSLocalizedString(@"请输入好友分享的 6 位房间邀请码", nil)];
        [self.inviteField becomeFirstResponder];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialManager shared] joinRoomWithId:nil inviteCode:code completion:^(SPSocialRoom *room, NSError *err) {
        if (err || !room) { [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"邀请码无效或房间已关闭", nil)]; return; }
        weakSelf.inviteField.text = @"";
        [weakSelf inviteCodeChanged];
        [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
    }];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.rooms.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SPRoomLobbyCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPRoomLobbyCell reuseId] forIndexPath:indexPath];
    [cell configureWithRoom:self.rooms[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    SPSocialRoom *room = self.rooms[indexPath.row];
    [SPHaptics medium];
    __weak typeof(self) weakSelf = self;
    [[SPSocialManager shared] joinRoomWithId:room.roomId inviteCode:nil completion:^(SPSocialRoom *joined, NSError *err) {
        if (err || !joined) { [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"加入失败", nil)]; return; }
        [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
    }];
}

@end
