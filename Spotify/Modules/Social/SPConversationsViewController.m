//
//  SPConversationsViewController.m
//  Spotify
//

#import "SPConversationsViewController.h"
#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPChatViewController.h"
#import "SPBottomSheetController.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"
#import "SPToast.h"
#import <SDWebImage/UIImageView+WebCache.h>

@interface SPConversationCell : UITableViewCell
@property (nonatomic, strong) UIView *avatarCircle;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UIView *onlineDot;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *previewLabel;
@property (nonatomic, strong) UIView *unreadPill;
@property (nonatomic, strong) UILabel *unreadBadge;
@property (nonatomic, strong) MASConstraint *nameRightConstraint;
+ (NSString *)reuseId;
- (void)configureWithConversation:(SPSocialConversation *)conv;
@end

@implementation SPConversationCell

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = UIColor.clearColor;
        UIView *selBg = [UIView new];
        selBg.backgroundColor = SPTheme.highlightColor;
        self.selectedBackgroundView = selBg;

        _avatarCircle = [UIView new];
        _avatarCircle.backgroundColor = [SPTheme avatarColorForSeed:@"default"];
        _avatarCircle.layer.cornerRadius = 24.0;
        _avatarCircle.clipsToBounds = YES;
        [self.contentView addSubview:_avatarCircle];

        _avatarLabel = [UILabel new];
        _avatarLabel.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
        _avatarLabel.textColor = UIColor.whiteColor;
        _avatarLabel.textAlignment = NSTextAlignmentCenter;
        [_avatarCircle addSubview:_avatarLabel];

        _avatarImageView = [UIImageView new];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.clipsToBounds = YES;
        _avatarImageView.hidden = YES;
        [_avatarCircle addSubview:_avatarImageView];

        _onlineDot = [UIView new];
        _onlineDot.layer.cornerRadius = 6.0;
        _onlineDot.layer.borderWidth = 2.0;
        _onlineDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
        [self.contentView addSubview:_onlineDot];

        _nameLabel = [UILabel new];
        _nameLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
        _nameLabel.textColor = SPTheme.textPrimaryColor;
        [_nameLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [_nameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_nameLabel];

        _previewLabel = [UILabel new];
        _previewLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightRegular];
        _previewLabel.textColor = SPTheme.textSecondaryColor;
        [_previewLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [_previewLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_previewLabel];

        _unreadPill = [UIView new];
        _unreadPill.backgroundColor = SPTheme.socialVioletFillColor;
        _unreadPill.layer.cornerRadius = 10.0;
        _unreadPill.layer.cornerCurve = kCACornerCurveContinuous;
        _unreadPill.clipsToBounds = YES;
        [_unreadPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_unreadPill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_unreadPill];

        _unreadBadge = [UILabel new];
        _unreadBadge.font = [SPTheme monospacedDigitFontOfSize:11 weight:UIFontWeightBold];
        _unreadBadge.textColor = UIColor.whiteColor;
        _unreadBadge.textAlignment = NSTextAlignmentCenter;
        [_unreadBadge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_unreadBadge setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_unreadPill addSubview:_unreadBadge];

        [_avatarCircle mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.contentView).offset(SPMarginHorizontal);
            make.centerY.equalTo(self.contentView);
            make.size.mas_equalTo(CGSizeMake(48, 48));
        }];
        [_avatarLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.avatarCircle);
        }];
        [_avatarImageView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.avatarCircle);
        }];
        [_onlineDot mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.bottom.equalTo(self.avatarCircle);
            make.size.mas_equalTo(CGSizeMake(12, 12));
        }];
        [_unreadPill mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.contentView).offset(-SPMarginHorizontal);
            make.centerY.equalTo(self.contentView);
            make.height.mas_equalTo(20);
            make.width.mas_greaterThanOrEqualTo(20);
            make.width.mas_lessThanOrEqualTo(44);
        }];
        [_unreadBadge mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.unreadPill).offset(6);
            make.right.equalTo(self.unreadPill).offset(-6);
            make.centerY.equalTo(self.unreadPill);
        }];
        [_nameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.avatarCircle).offset(3);
            make.left.equalTo(self.avatarCircle.mas_right).offset(12);
            self.nameRightConstraint = make.right.equalTo(self.contentView).offset(-SPMarginHorizontal);
        }];
        [_previewLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.nameLabel.mas_bottom).offset(4);
            make.left.right.equalTo(self.nameLabel);
        }];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        self.onlineDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
    }
}

- (void)configureWithConversation:(SPSocialConversation *)conv {
    SPSocialUser *peer = conv.peer;
    self.avatarCircle.backgroundColor = [SPTheme avatarColorForSeed:(peer.userId ?: peer.username ?: @"peer")];
    self.avatarLabel.text = peer ? peer.avatarInitial : @"U";
    NSString *absAvatar = [SPSocialAPIClient resolvedAbsoluteURLString:peer.avatarURL];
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
    self.onlineDot.backgroundColor = peer.online ? SPTheme.socialBlueColor : SPTheme.textTertiaryColor;
    self.onlineDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;

    NSString *busyTag = peer.status.isBusy ? @" 🌙" : @"";
    self.nameLabel.text = [NSString stringWithFormat:@"%@%@", peer.nickname ?: NSLocalizedString(@"好友", nil), busyTag];

    if (conv.lastMessage) {
        if (conv.lastMessage.recalled || [conv.lastMessage.type isEqualToString:@"recalled"]) {
            self.previewLabel.text = NSLocalizedString(@"撤回了一条消息", nil);
        } else if ([conv.lastMessage.type isEqualToString:@"track"]) {
            self.previewLabel.text = [NSString stringWithFormat:NSLocalizedString(@"[歌曲] %@", nil), conv.lastMessage.sharedTrack.name ?: conv.lastMessage.body];
        } else if ([conv.lastMessage.type isEqualToString:@"room_invite"]) {
            self.previewLabel.text = [NSString stringWithFormat:NSLocalizedString(@"[一起听邀请] %@", nil), conv.lastMessage.body];
        } else {
            self.previewLabel.text = conv.lastMessage.body;
        }
    } else {
        self.previewLabel.text = NSLocalizedString(@"暂无消息，打个招呼吧", nil);
    }

    if (conv.unreadCount > 0) {
        self.unreadPill.hidden = NO;
        self.unreadBadge.text = conv.unreadCount > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)conv.unreadCount];
        [self.nameRightConstraint uninstall];
        [self.nameLabel mas_updateConstraints:^(MASConstraintMaker *make) {
            self.nameRightConstraint = make.right.equalTo(self.unreadPill.mas_left).offset(-10);
        }];
    } else {
        self.unreadPill.hidden = YES;
        self.unreadBadge.text = nil;
        [self.nameRightConstraint uninstall];
        [self.nameLabel mas_updateConstraints:^(MASConstraintMaker *make) {
            self.nameRightConstraint = make.right.equalTo(self.contentView).offset(-SPMarginHorizontal);
        }];
    }
}

@end

@interface SPConversationsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UIView *navHairline;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@end

@implementation SPConversationsViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    [self setupViews];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadList)
                                                 name:SPSocialStateDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadList)
                                                 name:SPThemeDidChangeNotification
                                               object:nil];
    [self reloadList];
    [[SPSocialManager shared] refreshConversations:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[SPSocialManager shared] refreshConversations:nil];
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
    titleLabel.text = NSLocalizedString(@"私聊消息", nil);
    titleLabel.font = SPTheme.title1Font;
    titleLabel.textColor = SPTheme.textPrimaryColor;
    [navBar addSubview:titleLabel];

    SPScaleButton *composeBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [composeBtn sp_setSymbol:@"square.and.pencil" size:18 weight:UIImageSymbolWeightMedium animated:NO];
    composeBtn.tintColor = SPTheme.textPrimaryColor;
    [composeBtn addTarget:self action:@selector(newChatTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:composeBtn];

    _navHairline = [UIView new];
    _navHairline.backgroundColor = SPTheme.separatorColor;
    _navHairline.alpha = 0.0;
    [navBar addSubview:_navHairline];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorColor = SPTheme.separatorColor;
    _tableView.separatorInset = UIEdgeInsetsMake(0, 76, 0, SPMarginHorizontal);
    if (@available(iOS 15.0, *)) {
        _tableView.sectionHeaderTopPadding = 0;
    }
    _tableView.contentInset = UIEdgeInsetsMake(0, 0, 20, 0);
    _tableView.rowHeight = 72.0;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPConversationCell.class forCellReuseIdentifier:[SPConversationCell reuseId]];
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
    [composeBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(navBar).offset(-8);
        make.centerY.equalTo(backBtn);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_navHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(navBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
    [_emptyLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.tableView);
        make.left.equalTo(self.view).offset(32);
        make.right.equalTo(self.view).offset(-32);
    }];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    CGFloat offsetY = scrollView.contentOffset.y + scrollView.adjustedContentInset.top;
    self.navHairline.alpha = MIN(MAX(offsetY / 24.0, 0.0), 1.0);
}

- (void)pullRefresh:(UIRefreshControl *)rc {
    __weak typeof(self) weakSelf = self;
    [[SPSocialManager shared] refreshConversations:^{
        [rc endRefreshing];
        [weakSelf reloadList];
    }];
}

- (void)reloadList {
    NSArray *convs = [SPSocialManager shared].conversations;
    self.emptyLabel.hidden = (convs.count > 0);
    self.emptyLabel.text = [SPSocialManager shared].isCloudSessionActive
        ? NSLocalizedString(@"还没有私聊记录\n点击右上角选择互关好友开始聊天", nil)
        : NSLocalizedString(@"请先登录云端社交账号使用私聊功能", nil);
    [self.tableView reloadData];
}

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)newChatTapped {
    [SPHaptics light];
    NSArray<SPSocialUser *> *friends = [SPSocialManager shared].friends;
    if (friends.count == 0) {
        [SPToast showMessage:NSLocalizedString(@"暂无互关好友，先去「好友与动态」互相关注吧", nil)];
        return;
    }
    __weak typeof(self) weakSelf = self;
    NSMutableArray<SPBottomSheetOption *> *opts = [NSMutableArray array];
    for (SPSocialUser *f in friends) {
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"bubble.left.and.bubble.right.fill"
                                                  iconColor:SPTheme.socialBlueColor
                                                      title:f.nickname
                                                   subtitle:[NSString stringWithFormat:@"@%@", f.username]
                                                   selected:NO
                                                     action:^{
            [[SPSocialAPIClient shared] openConversationWithPeerId:f.userId completion:^(SPSocialConversation *conv, NSError *err) {
                if (conv && !err) {
                    [weakSelf.navigationController pushViewController:[[SPChatViewController alloc] initWithConversation:conv] animated:YES];
                } else {
                    [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"打开私聊失败", nil)];
                }
            }];
        }]];
    }
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"发起私聊", nil)
                                                                           subtitle:NSLocalizedString(@"选择一位互关好友开始聊天", nil)
                                                                         headerIcon:@"square.and.pencil"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:opts];
    [sheet presentFrom:self];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [SPSocialManager shared].conversations.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SPConversationCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPConversationCell reuseId] forIndexPath:indexPath];
    [cell configureWithConversation:[SPSocialManager shared].conversations[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SPSocialConversation *conv = [SPSocialManager shared].conversations[indexPath.row];
    [self.navigationController pushViewController:[[SPChatViewController alloc] initWithConversation:conv] animated:YES];
}

@end
