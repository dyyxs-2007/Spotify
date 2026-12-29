//
//  SPChatViewController.m
//  Spotify
//

#import "SPChatViewController.h"
#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPRealtimeClient.h"
#import "SPSocialDatabase.h"
#import "SPAuthService.h"
#import "SPPlayerService.h"
#import "SPListenRoomViewController.h"
#import "SPUserProfileViewController.h"
#import "SPBottomSheetController.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"
#import "SPToast.h"

@interface SPChatMessageCell : UITableViewCell
@property (nonatomic, strong) UIView *bubbleView;
@property (nonatomic, strong) UILabel *bodyLabel;
@property (nonatomic, strong) UIImageView *cardCover;
@property (nonatomic, strong) UILabel *cardTitle;
@property (nonatomic, strong) UILabel *cardSub;
@property (nonatomic, strong) SPScaleButton *queueNextBtn;
@property (nonatomic, strong) UILabel *receiptLabel;
@property (nonatomic, assign) BOOL boundIsMe;
@property (nonatomic, assign) BOOL boundIsRecalled;
@property (nonatomic, copy, nullable) void (^onCardTap)(void);
@property (nonatomic, copy, nullable) void (^onQueueNextTap)(void);
@property (nonatomic, copy, nullable) void (^onLongPress)(void);
+ (NSString *)reuseId;
- (void)configureWithMessage:(SPSocialMessage *)message isMe:(BOOL)isMe showReadReceipt:(BOOL)showRead;
@end

@implementation SPChatMessageCell

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _bubbleView = [UIView new];
        _bubbleView.layer.cornerRadius = SPRadiusMD;
        _bubbleView.layer.cornerCurve = kCACornerCurveContinuous;
        [_bubbleView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bubbleTapped)]];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(bubbleLongPressed:)];
        lp.minimumPressDuration = 0.42;
        [_bubbleView addGestureRecognizer:lp];
        [self.contentView addSubview:_bubbleView];

        _bodyLabel = [UILabel new];
        _bodyLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightRegular];
        _bodyLabel.numberOfLines = 0;
        [_bubbleView addSubview:_bodyLabel];

        _cardCover = [UIImageView new];
        _cardCover.contentMode = UIViewContentModeScaleAspectFill;
        _cardCover.clipsToBounds = YES;
        _cardCover.layer.cornerRadius = SPRadiusXS;
        [_cardCover sp_applyCoverChrome];
        [_bubbleView addSubview:_cardCover];

        _cardTitle = [UILabel new];
        _cardTitle.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
        _cardTitle.numberOfLines = 1;
        [_bubbleView addSubview:_cardTitle];

        _cardSub = [UILabel new];
        _cardSub.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        _cardSub.numberOfLines = 1;
        [_bubbleView addSubview:_cardSub];

        _queueNextBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
        [_queueNextBtn sp_setSymbol:@"text.insert" size:15 weight:UIImageSymbolWeightSemibold animated:NO];
        _queueNextBtn.accessibilityLabel = NSLocalizedString(@"下一首播放", nil);
        _queueNextBtn.hidden = YES;
        [_queueNextBtn addTarget:self action:@selector(queueNextTapped) forControlEvents:UIControlEventTouchUpInside];
        [_bubbleView addSubview:_queueNextBtn];

        _receiptLabel = [UILabel new];
        _receiptLabel.font = [SPTheme fontOfSize:11 weight:UIFontWeightMedium];
        _receiptLabel.textColor = SPTheme.textTertiaryColor;
        [self.contentView addSubview:_receiptLabel];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self updateBubbleBorder];
    }
}

- (void)updateBubbleBorder {
    if (self.boundIsRecalled) {
        self.bubbleView.layer.borderWidth = 0;
        return;
    }
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    if (self.boundIsMe && !isLight) {
        self.bubbleView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.bubbleView.layer.borderColor = [SPTheme.chatBubbleSelfBorderColor resolvedColorWithTraitCollection:tc].CGColor;
    } else if (!self.boundIsMe && isLight) {
        self.bubbleView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.bubbleView.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    } else {
        self.bubbleView.layer.borderWidth = 0;
    }
}

- (void)configureWithMessage:(SPSocialMessage *)message isMe:(BOOL)isMe showReadReceipt:(BOOL)showRead {
    BOOL isRecalled = message.recalled || [message.type isEqualToString:@"recalled"];
    self.boundIsMe = isMe;
    self.boundIsRecalled = isRecalled;
    if (isRecalled) {
        self.bodyLabel.hidden = NO;
        self.cardCover.hidden = YES;
        self.cardTitle.hidden = YES;
        self.cardSub.hidden = YES;
        self.queueNextBtn.hidden = YES;
        self.receiptLabel.hidden = YES;
        self.bubbleView.backgroundColor = [SPTheme.highlightColor colorWithAlphaComponent:0.75];
        self.bubbleView.layer.borderWidth = 0;
        self.bubbleView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
        self.bodyLabel.font = SPTheme.captionFont;
        self.bodyLabel.textColor = SPTheme.textSecondaryColor;
        self.bodyLabel.textAlignment = NSTextAlignmentCenter;
        self.bodyLabel.text = isMe ? NSLocalizedString(@"你撤回了一条消息", nil) : NSLocalizedString(@"对方撤回了一条消息", nil);
        [self.bubbleView mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.contentView).offset(6);
            make.bottom.equalTo(self.contentView).offset(-6);
            make.centerX.equalTo(self.contentView);
        }];
        [self.bodyLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.bubbleView).insets(UIEdgeInsetsMake(5, 12, 5, 12));
        }];
        return;
    }
    self.bodyLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightRegular];
    self.bodyLabel.textAlignment = NSTextAlignmentNatural;
    BOOL isTrack = [message.type isEqualToString:@"track"] && message.sharedTrack != nil;
    BOOL isRoom = [message.type isEqualToString:@"room_invite"];

    // 发送气泡统一采用私聊暮紫色系
    UIColor *sentBg = SPTheme.chatBubbleSelfColor;
    UIColor *meFg = UIColor.whiteColor;

    self.bubbleView.backgroundColor = isMe ? sentBg : SPTheme.elevatedColor;
    [self updateBubbleBorder];
    self.bubbleView.layer.maskedCorners = isMe
        ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner)
        : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner);
    self.receiptLabel.hidden = !showRead;
    self.receiptLabel.text = showRead ? NSLocalizedString(@"已读", nil) : nil;

    [self.bubbleView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.contentView).offset(5);
        if (isMe) {
            make.right.equalTo(self.contentView).offset(-14);
            make.left.greaterThanOrEqualTo(self.contentView).offset(72);
        } else {
            make.left.equalTo(self.contentView).offset(14);
            make.right.lessThanOrEqualTo(self.contentView).offset(-72);
        }
        make.bottom.equalTo(self.contentView).offset(showRead ? -18 : -5);
    }];

    if (showRead) {
        [self.receiptLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.bubbleView.mas_bottom).offset(2);
            make.right.equalTo(self.bubbleView).offset(-4);
        }];
    }

    if (isTrack) {
        SPTrack *t = message.sharedTrack;
        self.bodyLabel.hidden = YES;
        self.cardCover.hidden = NO;
        self.cardTitle.hidden = NO;
        self.cardSub.hidden = NO;
        self.queueNextBtn.hidden = NO;
        self.queueNextBtn.tintColor = isMe ? [meFg colorWithAlphaComponent:0.9] : SPTheme.accentColor;
        [self.cardCover sp_setImageWithURLString:t.coverURL placeholderColor:SPTheme.highlightColor];
        self.cardTitle.text = t.name;
        self.cardTitle.textColor = isMe ? meFg : SPTheme.textPrimaryColor;
        self.cardSub.text = [NSString stringWithFormat:NSLocalizedString(@"♪ %@ · 点此播放", nil), [t artistNames]];
        self.cardSub.textColor = isMe ? [meFg colorWithAlphaComponent:0.8] : SPTheme.textSecondaryColor;

        [self.cardCover mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.left.top.equalTo(self.bubbleView).offset(10);
            make.bottom.equalTo(self.bubbleView).offset(-10);
            make.size.mas_equalTo(CGSizeMake(44, 44));
        }];
        [self.queueNextBtn mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.bubbleView).offset(-8);
            make.centerY.equalTo(self.bubbleView);
            make.size.mas_equalTo(CGSizeMake(32, 32));
        }];
        [self.cardTitle mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.cardCover).offset(3);
            make.left.equalTo(self.cardCover.mas_right).offset(10);
            make.right.equalTo(self.queueNextBtn.mas_left).offset(-6);
            make.width.mas_greaterThanOrEqualTo(128);
        }];
        [self.cardSub mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.cardTitle.mas_bottom).offset(3);
            make.left.right.equalTo(self.cardTitle);
        }];
    } else if (isRoom) {
        self.bodyLabel.hidden = YES;
        self.cardCover.hidden = NO;
        self.cardTitle.hidden = NO;
        self.cardSub.hidden = NO;
        self.queueNextBtn.hidden = YES;
        self.cardCover.image = [SPTheme symbol:@"headphones.circle.fill" size:36 weight:UIImageSymbolWeightRegular];
        self.cardCover.tintColor = isMe ? meFg : SPTheme.socialBlueColor;
        NSString *rName = [message.payload[@"roomName"] isKindOfClass:NSString.class] ? message.payload[@"roomName"] : NSLocalizedString(@"一起听房间", nil);
        NSString *code = [message.payload[@"inviteCode"] isKindOfClass:NSString.class] ? message.payload[@"inviteCode"] : @"";
        self.cardTitle.text = [NSString stringWithFormat:NSLocalizedString(@"一起听 · %@", nil), rName];
        self.cardTitle.textColor = isMe ? meFg : SPTheme.textPrimaryColor;
        self.cardSub.text = [NSString stringWithFormat:NSLocalizedString(@"邀请码 %@ · 点击立即加入", nil), code];
        self.cardSub.textColor = isMe ? [meFg colorWithAlphaComponent:0.85] : SPTheme.socialBlueColor;

        [self.cardCover mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.left.top.equalTo(self.bubbleView).offset(10);
            make.bottom.equalTo(self.bubbleView).offset(-10);
            make.size.mas_equalTo(CGSizeMake(40, 40));
        }];
        [self.cardTitle mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.cardCover).offset(2);
            make.left.equalTo(self.cardCover.mas_right).offset(10);
            make.right.equalTo(self.bubbleView).offset(-12);
            make.width.mas_greaterThanOrEqualTo(160);
        }];
        [self.cardSub mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.cardTitle.mas_bottom).offset(3);
            make.left.right.equalTo(self.cardTitle);
        }];
    } else {
        self.bodyLabel.hidden = NO;
        self.cardCover.hidden = YES;
        self.cardTitle.hidden = YES;
        self.cardSub.hidden = YES;
        self.queueNextBtn.hidden = YES;
        self.bodyLabel.text = message.body;
        self.bodyLabel.textColor = isMe ? meFg : SPTheme.textPrimaryColor;
        [self.bodyLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.bubbleView).insets(UIEdgeInsetsMake(10, 14, 10, 14));
        }];
    }
}

- (void)bubbleTapped {
    if (self.onCardTap) self.onCardTap();
}

- (void)queueNextTapped {
    if (self.onQueueNextTap) self.onQueueNextTap();
}

- (void)bubbleLongPressed:(UILongPressGestureRecognizer *)lp {
    if (lp.state == UIGestureRecognizerStateBegan && self.onLongPress) {
        self.onLongPress();
    }
}

@end

@interface SPChatViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) SPSocialConversation *conversation;
@property (nonatomic, strong) NSMutableArray<SPSocialMessage *> *messages;
@property (nonatomic, copy, nullable) NSString *peerLastReadId;

@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIView *composerBar;
@property (nonatomic, strong) MASConstraint *composerBottomConstraint;
@property (nonatomic, strong) UITextField *inputField;
@property (nonatomic, strong) SPScaleButton *sendBtn;
@property (nonatomic, strong, nullable) NSTimer *typingExpireTimer;
@property (nonatomic, assign) BOOL loadingOlder;
@property (nonatomic, assign) BOOL hasMoreOlder;
@end

@implementation SPChatViewController

- (instancetype)initWithConversation:(SPSocialConversation *)conversation {
    if (self = [super initWithNibName:nil bundle:nil]) {
        self.hidesBottomBarWhenPushed = YES;
        _conversation = conversation;
        _messages = [NSMutableArray array];
        _peerLastReadId = conversation.peerLastReadMessageId;
        _hasMoreOlder = YES;
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [self.typingExpireTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.typingExpireTimer invalidate];
    self.typingExpireTimer = nil;
    if (self.conversation.conversationId.length > 0) {
        [[SPRealtimeClient shared] sendTypingForConversationId:self.conversation.conversationId isTyping:NO];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    [self setupViews];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(messageNotification:) name:SPSocialMessageDidReceiveNotification object:nil];
    [nc addObserver:self selector:@selector(typingNotification:) name:SPSocialTypingDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(recallNotification:) name:SPSocialMessageDidRecallNotification object:nil];
    [nc addObserver:self selector:@selector(keyboardWillChange:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [nc addObserver:self selector:@selector(themeDidChange) name:SPThemeDidChangeNotification object:nil];

    // 先从本地 SQLite 秒开展示缓存
    NSArray<SPSocialMessage *> *cached = [[SPSocialManager shared] cachedMessagesForConversationId:self.conversation.conversationId];
    [self.messages setArray:cached];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:NO];

    // 增量同步服务端新消息
    __weak typeof(self) weakSelf = self;
    [[SPSocialManager shared] syncMessagesForConversationId:self.conversation.conversationId completion:^(NSArray<SPSocialMessage *> *msgs, NSError *err) {
        if (!err && msgs) {
            [weakSelf.messages setArray:msgs];
            [weakSelf.tableView reloadData];
            [weakSelf scrollToBottomAnimated:NO];
            [weakSelf markLatestRead];
        }
    }];
}

- (void)setupViews {
    UIView *navBar = [UIView new];
    navBar.backgroundColor = SPTheme.elevatedColor;
    [self.view addSubview:navBar];

    SPScaleButton *backBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [backBtn sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    backBtn.tintColor = SPTheme.textPrimaryColor;
    [backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:backBtn];

    _titleLabel = [UILabel new];
    _titleLabel.text = self.conversation.peer.nickname ?: NSLocalizedString(@"好友私聊", nil);
    _titleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    _titleLabel.textColor = SPTheme.textPrimaryColor;
    _titleLabel.textAlignment = NSTextAlignmentCenter;

    _subtitleLabel = [UILabel new];
    _subtitleLabel.font = [SPTheme fontOfSize:11 weight:UIFontWeightMedium];
    _subtitleLabel.textColor = SPTheme.textSecondaryColor;
    _subtitleLabel.textAlignment = NSTextAlignmentCenter;
    [self updateHeaderSubtitleTyping:NO];

    UIStackView *titleStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _subtitleLabel]];
    titleStack.axis = UILayoutConstraintAxisVertical;
    titleStack.spacing = 1;
    titleStack.userInteractionEnabled = YES;
    [titleStack addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openPeerProfile)]];
    [navBar addSubview:titleStack];

    UIView *navHairline = [UIView new];
    navHairline.backgroundColor = SPTheme.separatorColor;
    [navBar addSubview:navHairline];
    [navHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(navBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];

    SPScaleButton *shareTrackBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [shareTrackBtn sp_setSymbol:@"music.note" size:17 weight:UIImageSymbolWeightMedium animated:NO];
    shareTrackBtn.tintColor = SPTheme.socialBlueColor;
    shareTrackBtn.accessibilityLabel = NSLocalizedString(@"分享当前歌曲或一起听", nil);
    [shareTrackBtn addTarget:self action:@selector(plusActionTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:shareTrackBtn];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    if (@available(iOS 15.0, *)) {
        _tableView.sectionHeaderTopPadding = 0;
    }
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 60;
    _tableView.contentInset = UIEdgeInsetsMake(10, 0, 12, 0);
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPChatMessageCell.class forCellReuseIdentifier:[SPChatMessageCell reuseId]];
    UIRefreshControl *loadOlder = [UIRefreshControl new];
    loadOlder.tintColor = SPTheme.socialBlueColor;
    [loadOlder addTarget:self action:@selector(loadOlderMessages:) forControlEvents:UIControlEventValueChanged];
    _tableView.refreshControl = loadOlder;
    [self.view addSubview:_tableView];

    UIView *composerSafeFill = [UIView new];
    composerSafeFill.backgroundColor = SPTheme.elevatedColor;
    [self.view addSubview:composerSafeFill];

    _composerBar = [UIView new];
    _composerBar.backgroundColor = SPTheme.elevatedColor;
    [self.view addSubview:_composerBar];

    [composerSafeFill mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.composerBar.mas_top);
        make.left.right.bottom.equalTo(self.view);
    }];

    UIView *composerHairline = [UIView new];
    composerHairline.backgroundColor = SPTheme.separatorColor;
    [_composerBar addSubview:composerHairline];
    [composerHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.composerBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];

    _emptyLabel = [UILabel new];
    _emptyLabel.text = NSLocalizedString(@"暂无聊天记录\n打个招呼，或点左下角 + 分享一首喜欢的歌", nil);
    _emptyLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    _emptyLabel.textColor = SPTheme.textSecondaryColor;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];

    SPScaleButton *plusBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [plusBtn sp_setSymbol:@"plus.circle.fill" size:24 weight:UIImageSymbolWeightRegular animated:NO];
    plusBtn.tintColor = SPTheme.textSecondaryColor;
    [plusBtn addTarget:self action:@selector(plusActionTapped) forControlEvents:UIControlEventTouchUpInside];
    [_composerBar addSubview:plusBtn];

    UIView *fieldWrap = [UIView new];
    fieldWrap.backgroundColor = SPTheme.highlightColor;
    fieldWrap.layer.cornerRadius = 20.0;
    fieldWrap.layer.cornerCurve = kCACornerCurveContinuous;
    [_composerBar addSubview:fieldWrap];

    _inputField = [UITextField new];
    _inputField.placeholder = self.conversation.peer.status.isBusy ? NSLocalizedString(@"对方忙碌中，消息将静音送达...", nil) : NSLocalizedString(@"发一条消息...", nil);
    _inputField.font = [SPTheme fontOfSize:15 weight:UIFontWeightRegular];
    _inputField.textColor = SPTheme.textPrimaryColor;
    _inputField.tintColor = SPTheme.socialBlueColor;
    _inputField.returnKeyType = UIReturnKeySend;
    _inputField.delegate = self;
    [_inputField addTarget:self action:@selector(inputChanged) forControlEvents:UIControlEventEditingChanged];
    [fieldWrap addSubview:_inputField];

    _sendBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_sendBtn sp_setSymbol:@"arrow.up.circle.fill" size:28 weight:UIImageSymbolWeightRegular animated:NO];
    _sendBtn.tintColor = SPTheme.socialBlueColor;
    _sendBtn.alpha = 0.35;
    _sendBtn.enabled = NO;
    [_sendBtn addTarget:self action:@selector(sendTapped) forControlEvents:UIControlEventTouchUpInside];
    [_composerBar addSubview:_sendBtn];

    [navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(52);
    }];
    [backBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(navBar).offset(8);
        make.bottom.equalTo(navBar).offset(-4);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [shareTrackBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(navBar).offset(-8);
        make.centerY.equalTo(backBtn);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [titleStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(backBtn);
        make.left.equalTo(backBtn.mas_right).offset(6);
        make.right.equalTo(shareTrackBtn.mas_left).offset(-6);
    }];
    [_composerBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.equalTo(self.view);
        self.composerBottomConstraint = make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideBottom);
    }];
    [plusBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.composerBar).offset(10);
        make.top.equalTo(self.composerBar).offset(8);
        make.bottom.equalTo(self.composerBar).offset(-8);
        make.size.mas_equalTo(CGSizeMake(38, 38));
    }];
    [_sendBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.composerBar).offset(-10);
        make.centerY.equalTo(plusBtn);
        make.size.mas_equalTo(CGSizeMake(38, 38));
    }];
    [fieldWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(plusBtn.mas_right).offset(6);
        make.right.equalTo(self.sendBtn.mas_left).offset(-6);
        make.centerY.equalTo(plusBtn);
        make.height.mas_equalTo(40);
    }];
    [_inputField mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(fieldWrap).insets(UIEdgeInsetsMake(0, 14, 0, 14));
    }];
    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom);
        make.left.right.equalTo(self.view);
        make.bottom.equalTo(self.composerBar.mas_top);
    }];
    [_emptyLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.tableView);
        make.left.equalTo(self.view).offset(36);
        make.right.equalTo(self.view).offset(-36);
    }];
}

- (void)themeDidChange {
    [self.tableView reloadData];
}

- (void)updateHeaderSubtitleTyping:(BOOL)typing {
    if (typing) {
        self.subtitleLabel.text = NSLocalizedString(@"对方正在输入...", nil);
        self.subtitleLabel.textColor = SPTheme.socialBlueColor;
    } else if (self.conversation.peer.status.displayText.length > 0) {
        self.subtitleLabel.text = self.conversation.peer.status.displayText;
        self.subtitleLabel.textColor = SPTheme.textSecondaryColor;
    } else {
        self.subtitleLabel.text = self.conversation.peer.online ? NSLocalizedString(@"在线", nil) : NSLocalizedString(@"离线", nil);
        self.subtitleLabel.textColor = self.conversation.peer.online ? SPTheme.socialBlueColor : SPTheme.textSecondaryColor;
    }
}

- (void)scrollToBottomAnimated:(BOOL)animated {
    if (self.messages.count == 0) return;
    NSIndexPath *last = [NSIndexPath indexPathForRow:self.messages.count - 1 inSection:0];
    [self.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:animated];
}

- (void)markLatestRead {
    SPSocialMessage *last = self.messages.lastObject;
    if (!last || last.messageId.length == 0) return;
    [[SPSocialAPIClient shared] markConversationRead:self.conversation.conversationId
                                   lastReadMessageId:last.messageId
                                          completion:^(NSError *err) {
        if (!err) [[SPSocialManager shared] refreshConversations:nil];
    }];
}

- (void)loadOlderMessages:(UIRefreshControl *)rc {
    if (self.loadingOlder || !self.hasMoreOlder || self.messages.count == 0) {
        [rc endRefreshing];
        return;
    }
    self.loadingOlder = YES;
    NSString *firstId = self.messages.firstObject.messageId;
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchMessagesForConversationId:self.conversation.conversationId
                                                      beforeId:firstId
                                                       afterId:nil
                                                         limit:40
                                                    completion:^(NSArray<SPSocialMessage *> *older, BOOL hasMore, NSError *err) {
        weakSelf.loadingOlder = NO;
        [rc endRefreshing];
        if (!err) {
            weakSelf.hasMoreOlder = hasMore;
            if (older.count > 0) {
                [[SPSocialDatabase shared] saveMessages:older forConversationId:weakSelf.conversation.conversationId];
                NSIndexSet *idxSet = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, older.count)];
                [weakSelf.messages insertObjects:older atIndexes:idxSet];
                [weakSelf.tableView reloadData];
            }
        }
    }];
}

#pragma mark - Notifications & Actions

- (BOOL)upsertMessage:(SPSocialMessage *)incoming scrollAnimated:(BOOL)animated {
    if (!incoming) return NO;
    for (NSUInteger i = 0; i < self.messages.count; i++) {
        SPSocialMessage *m = self.messages[i];
        BOOL sameId = (incoming.messageId.length > 0 && [m.messageId isEqualToString:incoming.messageId]);
        BOOL sameClientId = (incoming.clientMsgId.length > 0 && [m.clientMsgId isEqualToString:incoming.clientMsgId]);
        if (sameId || sameClientId) {
            self.messages[i] = incoming;
            [self.tableView reloadData];
            return NO;
        }
    }
    [self.messages addObject:incoming];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:animated];
    return YES;
}

- (void)messageNotification:(NSNotification *)note {
    SPSocialMessage *incoming = note.userInfo[@"message"];
    if (incoming && [incoming.conversationId isEqualToString:self.conversation.conversationId]) {
        if ([self upsertMessage:incoming scrollAnimated:YES]) {
            [self markLatestRead];
        }
    }
    NSDictionary *receipt = note.userInfo[@"readReceipt"];
    if (receipt && [receipt[@"conversationId"] isEqualToString:self.conversation.conversationId]) {
        self.peerLastReadId = [NSString stringWithFormat:@"%@", receipt[@"lastReadMessageId"] ?: @""];
        [self.tableView reloadData];
    }
}

- (void)typingNotification:(NSNotification *)note {
    NSDictionary *d = note.userInfo;
    if ([d[@"conversationId"] isEqualToString:self.conversation.conversationId]) {
        BOOL typing = [d[@"isTyping"] boolValue];
        [self.typingExpireTimer invalidate];
        self.typingExpireTimer = nil;
        [self updateHeaderSubtitleTyping:typing];
        if (typing) {
            __weak typeof(self) weakSelf = self;
            self.typingExpireTimer = [NSTimer scheduledTimerWithTimeInterval:6.0 repeats:NO block:^(NSTimer *timer) {
                [weakSelf updateHeaderSubtitleTyping:NO];
            }];
        }
    }
}

- (void)recallNotification:(NSNotification *)note {
    NSDictionary *d = note.userInfo;
    if (![d[@"conversationId"] isEqualToString:self.conversation.conversationId]) return;
    NSString *mid = [NSString stringWithFormat:@"%@", d[@"messageId"] ?: @""];
    [[SPSocialDatabase shared] markMessageRecalledWithId:mid inConversationId:self.conversation.conversationId];
    for (SPSocialMessage *m in self.messages) {
        if ([m.messageId isEqualToString:mid]) {
            m.recalled = YES;
            m.type = @"recalled";
            m.body = NSLocalizedString(@"撤回了一条消息", nil);
            m.payload = nil;
            break;
        }
    }
    [self.tableView reloadData];
}

- (void)keyboardWillChange:(NSNotification *)note {
    CGRect endFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    NSTimeInterval dur = [note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    CGRect local = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0.0, CGRectGetHeight(self.view.bounds) - CGRectGetMinY(local));
    CGFloat offset = overlap > self.view.safeAreaInsets.bottom ? -(overlap - self.view.safeAreaInsets.bottom) : 0.0;
    [self.composerBottomConstraint setOffset:offset];
    [UIView animateWithDuration:(dur > 0 ? dur : 0.25) animations:^{
        [self.view layoutIfNeeded];
    } completion:^(BOOL finished) {
        if (overlap > 0) [self scrollToBottomAnimated:NO];
    }];
}

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)openPeerProfile {
    if (self.conversation.peer.userId.length == 0) return;
    [SPHaptics light];
    SPUserProfileViewController *vc = [[SPUserProfileViewController alloc] initWithUserId:self.conversation.peer.userId];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)inputChanged {
    NSString *trimmed = [self.inputField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL hasText = trimmed.length > 0;
    self.sendBtn.enabled = hasText;
    self.sendBtn.alpha = hasText ? 1.0 : 0.35;
    [[SPRealtimeClient shared] sendTypingForConversationId:self.conversation.conversationId isTyping:(self.inputField.text.length > 0)];
}

- (void)sendTapped {
    NSString *text = [self.inputField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0) return;
    [SPHaptics light];
    self.inputField.text = @"";
    [self inputChanged];
    [[SPRealtimeClient shared] sendTypingForConversationId:self.conversation.conversationId isTyping:NO];

    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] sendMessageToConversationId:self.conversation.conversationId
                                                clientMsgId:NSUUID.UUID.UUIDString
                                                       type:@"text"
                                                       body:text
                                                    payload:nil
                                                 completion:^(SPSocialMessage *message, NSError *error) {
        if (error) { [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"发送失败", nil)]; return; }
        if (message) {
            [[SPSocialDatabase shared] saveMessages:@[message] forConversationId:weakSelf.conversation.conversationId];
            [weakSelf upsertMessage:message scrollAnimated:YES];
            [[SPSocialManager shared] refreshConversations:nil];
        }
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self sendTapped];
    return YES;
}

- (void)plusActionTapped {
    [SPHaptics light];
    [self.view endEditing:YES];
    __weak typeof(self) weakSelf = self;
    NSMutableArray<SPBottomSheetOption *> *opts = [NSMutableArray array];

    SPTrack *curTrack = [SPPlayerService shared].currentTrack;
    if (curTrack) {
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"music.note"
                                                  iconColor:SPTheme.accentColor
                                                      title:NSLocalizedString(@"分享当前正在播放的歌曲", nil)
                                                   subtitle:[NSString stringWithFormat:@"《%@》 · %@", curTrack.name, [curTrack artistNames]]
                                                   selected:NO
                                                     action:^{
            [[SPSocialAPIClient shared] sendMessageToConversationId:weakSelf.conversation.conversationId
                                                        clientMsgId:NSUUID.UUID.UUIDString
                                                               type:@"track"
                                                               body:[NSString stringWithFormat:NSLocalizedString(@"分享歌曲：%@", nil), curTrack.name]
                                                            payload:SPSocialTrackToDictionary(curTrack)
                                                         completion:^(SPSocialMessage *message, NSError *err) {
                if (err) { [SPToast showMessage:err.localizedDescription]; return; }
                if (message) {
                    [[SPSocialDatabase shared] saveMessages:@[message] forConversationId:weakSelf.conversation.conversationId];
                    [weakSelf upsertMessage:message scrollAnimated:YES];
                    [[SPSocialManager shared] refreshConversations:nil];
                }
            }];
        }]];
    }

    SPSocialRoom *activeRoom = [SPSocialManager shared].activeRoom;
    if (activeRoom) {
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"headphones"
                                                  iconColor:SPTheme.socialBlueColor
                                                      title:[NSString stringWithFormat:NSLocalizedString(@"邀请加入房间「%@」", nil), activeRoom.name]
                                                   subtitle:[NSString stringWithFormat:NSLocalizedString(@"发送邀请卡片（邀请码 %@）", nil), activeRoom.inviteCode]
                                                   selected:NO
                                                     action:^{
            [[SPSocialManager shared] inviteFriendId:weakSelf.conversation.peer.userId toActiveRoom:^(BOOL ok, NSError *err) {
                [SPToast showMessage:ok ? NSLocalizedString(@"已发送一起听房间邀请", nil) : (err.localizedDescription ?: NSLocalizedString(@"发送邀请失败", nil))];
            }];
        }]];
    } else {
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"headphones"
                                                  iconColor:SPTheme.socialBlueColor
                                                      title:NSLocalizedString(@"新建一起听房间并邀请 TA", nil)
                                                   subtitle:NSLocalizedString(@"自动创建房间并向对方发送私聊邀请卡片", nil)
                                                   selected:NO
                                                     action:^{
            NSString *rName = [NSString stringWithFormat:NSLocalizedString(@"和 %@ 一起听", nil), weakSelf.conversation.peer.nickname ?: NSLocalizedString(@"好友", nil)];
            [[SPSocialManager shared] createAndJoinRoomNamed:rName
                                                     privacy:@"friends"
                                                 controlMode:@"everyone"
                                                initialTrack:[SPPlayerService shared].currentTrack
                                                  completion:^(SPSocialRoom *room, NSError *err) {
                if (err || !room) { [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"建房失败", nil)]; return; }
                [[SPSocialManager shared] inviteFriendId:weakSelf.conversation.peer.userId toActiveRoom:nil];
                [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
            }];
        }]];
    }

    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"分享给好友", nil)
                                                                           subtitle:NSLocalizedString(@"发送音乐卡片或邀请对方一起听歌", nil)
                                                                         headerIcon:@"paperplane.fill"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:opts];
    [sheet presentFrom:self];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    self.emptyLabel.hidden = (self.messages.count > 0);
    return self.messages.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SPChatMessageCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPChatMessageCell reuseId] forIndexPath:indexPath];
    SPSocialMessage *msg = self.messages[indexPath.row];
    NSString *meId = [SPAuthService shared].currentUser.userId ?: @"";
    BOOL isMe = [msg.senderId isEqualToString:meId];
    BOOL isLast = (indexPath.row == (NSInteger)self.messages.count - 1);
    BOOL showRead = isMe && isLast && self.peerLastReadId.length > 0 && [self.peerLastReadId longLongValue] >= [msg.messageId longLongValue];
    [cell configureWithMessage:msg isMe:isMe showReadReceipt:showRead];

    __weak typeof(self) weakSelf = self;
    cell.onCardTap = ^{
        if (msg.recalled) return;
        if (msg.sharedTrack) {
            [SPHaptics medium];
            [[SPPlayerService shared] playTracks:@[msg.sharedTrack] startIndex:0 contextTitle:NSLocalizedString(@"好友分享", nil)];
            [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"正在播放「%@」", nil), msg.sharedTrack.name]];
        } else if ([msg.type isEqualToString:@"room_invite"]) {
            NSString *rid = [msg.payload[@"roomId"] isKindOfClass:NSString.class] ? msg.payload[@"roomId"] : nil;
            NSString *code = [msg.payload[@"inviteCode"] isKindOfClass:NSString.class] ? msg.payload[@"inviteCode"] : nil;
            [SPHaptics medium];
            [[SPSocialManager shared] joinRoomWithId:rid inviteCode:code completion:^(SPSocialRoom *room, NSError *err) {
                if (err || !room) { [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"房间已关闭或无效", nil)]; return; }
                [weakSelf.navigationController pushViewController:[SPListenRoomViewController new] animated:YES];
            }];
        }
    };
    cell.onQueueNextTap = ^{
        if (!msg.sharedTrack) return;
        [SPHaptics light];
        [[SPPlayerService shared] insertNextTrack:msg.sharedTrack];
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"已将「%@」设为下一首播放", nil), msg.sharedTrack.name]];
    };
    cell.onLongPress = ^{
        if (!isMe || msg.recalled || msg.messageId.length == 0) return;
        [SPHaptics medium];
        SPBottomSheetOption *recallOpt = [SPBottomSheetOption optionWithIcon:@"arrow.uturn.backward"
                                                                   iconColor:SPTheme.dangerColor
                                                                       title:NSLocalizedString(@"撤回这条消息", nil)
                                                                    subtitle:NSLocalizedString(@"2 分钟内发出的消息支持双方同步撤回", nil)
                                                                    selected:NO
                                                                      action:^{
            [[SPSocialAPIClient shared] recallDirectMessageId:msg.messageId completion:^(BOOL recalled, NSError *err) {
                if (err || !recalled) {
                    [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"撤回失败", nil)];
                    return;
                }
                msg.recalled = YES;
                msg.type = @"recalled";
                msg.body = NSLocalizedString(@"撤回了一条消息", nil);
                msg.payload = nil;
                [[SPSocialDatabase shared] markMessageRecalledWithId:msg.messageId inConversationId:weakSelf.conversation.conversationId];
                [[SPSocialManager shared] refreshConversations:nil];
                [weakSelf.tableView reloadData];
                [SPToast showMessage:NSLocalizedString(@"消息已撤回", nil)];
            }];
        }];
        recallOpt.destructive = YES;
        SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"消息操作", nil)
                                                                               subtitle:nil
                                                                             headerIcon:@"ellipsis.bubble"
                                                                        headerIconColor:SPTheme.textSecondaryColor
                                                                                options:@[recallOpt]];
        [sheet presentFrom:weakSelf];
    };
    return cell;
}

@end
