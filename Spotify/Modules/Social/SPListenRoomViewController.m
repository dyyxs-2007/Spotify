//
//  SPListenRoomViewController.m
//  Spotify
//
//  高定沉浸式一起听房间（对标启动页暮紫/星海氛围美学）：
//  - 柔和专辑封面高斯模糊底图 + 暮紫/星海/封面主色氛围渐层 + 呼吸同心声波光环
//  - 磨砂玻璃质感同步舞台卡片 + 标志性纯白/曜石圆钮 + 透明微光同步状态胶囊
//  - 可视化成员头像条（房主皇冠微标，点开成员列表直达主页）+ 星海蓝邀请码微光胶囊
//  - 悬浮磨砂胶囊双 Tab 切换条（房间聊天 / 共享队列）+ 静谧午夜靛蓝气泡与带封面队列 Cell
//

#import "SPListenRoomViewController.h"
#import "SPRoomSongPickerSheet.h"
#import "SPUserProfileViewController.h"
#import "SPCoverPreviewViewController.h"
#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPMusicRepository.h"
#import "SPLyricModel.h"
#import "SPChatViewController.h"
#import "SPPlayerService.h"
#import "SPAuthService.h"
#import "SPGradientView.h"
#import "SPBottomSheetController.h"
#import "SPScaleButton.h"
#import "SPFormatter.h"
#import "SPHaptics.h"
#import "SPToast.h"
#import "UIImage+SPDominantColor.h"
#import <SDWebImage/UIImageView+WebCache.h>

static UIColor *SPOnAccentColor(void) {
    return SPTheme.selectedChipTextColor;
}

static UIImage *SPMakeSliderThumbImage(CGFloat diameter, UIColor *color) {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(diameter, diameter)];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, diameter, diameter)] fill];
    }];
}

#pragma mark - Room Chat Message Cell

@interface SPRoomChatCell : UITableViewCell
@property (nonatomic, strong) UIView *avatarCircle;
@property (nonatomic, strong) UILabel *avatarInitial;
@property (nonatomic, strong) UIImageView *avatarImg;
@property (nonatomic, strong) UIView *bubbleView;
@property (nonatomic, strong) UILabel *senderLabel;
@property (nonatomic, strong) UILabel *bodyLabel;
+ (NSString *)reuseId;
- (void)configureWithMessage:(SPSocialMessage *)msg isMe:(BOOL)isMe;
@end

@implementation SPRoomChatCell

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _avatarCircle = [UIView new];
        _avatarCircle.backgroundColor = [SPTheme avatarColorForSeed:@"room"];
        _avatarCircle.layer.cornerRadius = 15.0;
        _avatarCircle.layer.cornerCurve = kCACornerCurveCircular;
        _avatarCircle.clipsToBounds = YES;
        [self.contentView addSubview:_avatarCircle];

        _avatarInitial = [UILabel new];
        _avatarInitial.font = [SPTheme fontOfSize:12 weight:UIFontWeightBold];
        _avatarInitial.textColor = UIColor.whiteColor;
        _avatarInitial.textAlignment = NSTextAlignmentCenter;
        [_avatarCircle addSubview:_avatarInitial];

        _avatarImg = [UIImageView new];
        _avatarImg.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImg.clipsToBounds = YES;
        _avatarImg.hidden = YES;
        [_avatarCircle addSubview:_avatarImg];

        _bubbleView = [UIView new];
        _bubbleView.layer.cornerRadius = SPRadiusMD;
        _bubbleView.layer.cornerCurve = kCACornerCurveContinuous;
        [self.contentView addSubview:_bubbleView];

        _senderLabel = [UILabel new];
        _senderLabel.font = [SPTheme fontOfSize:11 weight:UIFontWeightSemibold];
        [_bubbleView addSubview:_senderLabel];

        _bodyLabel = [UILabel new];
        _bodyLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightRegular];
        _bodyLabel.numberOfLines = 0;
        [_bubbleView addSubview:_bodyLabel];

        [_avatarInitial mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(self.avatarCircle); }];
        [_avatarImg mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(self.avatarCircle); }];
    }
    return self;
}

- (void)configureWithMessage:(SPSocialMessage *)msg isMe:(BOOL)isMe {
    NSString *nick = msg.senderNickname.length > 0 ? msg.senderNickname : (msg.senderUsername ?: @"听友");
    self.avatarCircle.backgroundColor = [SPTheme avatarColorForSeed:(msg.senderId ?: nick)];
    NSRange firstRange = nick.length > 0 ? [nick rangeOfComposedCharacterSequenceAtIndex:0] : NSMakeRange(0, 0);
    self.avatarInitial.text = firstRange.length > 0 ? [[nick substringWithRange:firstRange] uppercaseString] : @"U";

    // 查找房间成员头像
    NSString *avatarURL = nil;
    for (SPSocialRoomMember *m in [SPSocialManager shared].activeRoom.members) {
        if ([m.userId isEqualToString:msg.senderId]) {
            avatarURL = [SPSocialAPIClient resolvedAbsoluteURLString:m.avatarURL];
            break;
        }
    }
    if (avatarURL.length > 0) {
        __weak typeof(self) weakSelf = self;
        [self.avatarImg sd_setImageWithURL:[NSURL URLWithString:avatarURL]
                                 completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
            weakSelf.avatarImg.hidden = (image == nil);
        }];
    } else {
        self.avatarImg.image = nil;
        self.avatarImg.hidden = YES;
    }

    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    if ([msg.type isEqualToString:@"system"]) {
        self.avatarCircle.hidden = YES;
        self.senderLabel.hidden = YES;
        self.bubbleView.backgroundColor = [SPTheme.highlightColor colorWithAlphaComponent:(isLight ? 0.85 : 0.70)];
        self.bubbleView.layer.borderWidth = 0;
        self.bodyLabel.font = SPTheme.captionFont;
        self.bodyLabel.textColor = SPTheme.textSecondaryColor;
        self.bodyLabel.textAlignment = NSTextAlignmentCenter;
        self.bodyLabel.text = msg.body;

        [self.bubbleView mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.contentView).offset(5);
            make.bottom.equalTo(self.contentView).offset(-5);
            make.centerX.equalTo(self.contentView);
            make.left.greaterThanOrEqualTo(self.contentView).offset(36);
            make.right.lessThanOrEqualTo(self.contentView).offset(-36);
        }];
        [self.bodyLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.bubbleView).insets(UIEdgeInsetsMake(5, 12, 5, 12));
        }];
        return;
    }
    self.bodyLabel.font = SPTheme.bodyFont;
    self.bodyLabel.textAlignment = NSTextAlignmentNatural;
    if (isMe) {
        self.avatarCircle.hidden = YES;
        self.senderLabel.hidden = YES;
        self.bubbleView.backgroundColor = SPTheme.chatBubbleSelfColor;
        self.bubbleView.layer.borderWidth = isLight ? 0 : (1.0 / UIScreen.mainScreen.scale);
        self.bubbleView.layer.borderColor = [SPTheme.chatBubbleSelfBorderColor resolvedColorWithTraitCollection:tc].CGColor;
        self.bodyLabel.textColor = UIColor.whiteColor;
        self.bodyLabel.text = msg.body;

        [self.bubbleView mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.contentView).offset(4);
            make.bottom.equalTo(self.contentView).offset(-4);
            make.right.equalTo(self.contentView).offset(-SPMarginHorizontal);
            make.left.greaterThanOrEqualTo(self.contentView).offset(68);
        }];
        [self.bodyLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.bubbleView).insets(UIEdgeInsetsMake(9, 13, 9, 13));
        }];
    } else {
        self.avatarCircle.hidden = NO;
        self.senderLabel.hidden = NO;
        self.bubbleView.backgroundColor = isLight
            ? [UIColor colorWithWhite:1.0 alpha:0.96]
            : [UIColor colorWithRed:0.11 green:0.116 blue:0.145 alpha:0.90];
        self.bubbleView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.bubbleView.layer.borderColor = isLight
            ? [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
        self.senderLabel.text = nick;
        self.senderLabel.textColor = SPTheme.socialBlueColor;
        self.bodyLabel.textColor = SPTheme.textPrimaryColor;
        self.bodyLabel.text = msg.body;

        [self.avatarCircle mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.contentView).offset(SPMarginHorizontal);
            make.top.equalTo(self.contentView).offset(6);
            make.size.mas_equalTo(CGSizeMake(30, 30));
        }];
        [self.bubbleView mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.contentView).offset(4);
            make.bottom.equalTo(self.contentView).offset(-4);
            make.left.equalTo(self.avatarCircle.mas_right).offset(9);
            make.right.lessThanOrEqualTo(self.contentView).offset(-56);
        }];
        [self.senderLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.bubbleView).offset(8);
            make.left.equalTo(self.bubbleView).offset(12);
            make.right.equalTo(self.bubbleView).offset(-12);
        }];
        [self.bodyLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.senderLabel.mas_bottom).offset(2);
            make.left.right.equalTo(self.senderLabel);
            make.bottom.equalTo(self.bubbleView).offset(-9);
        }];
    }
}

@end

#pragma mark - Room Shared Queue Cell

@interface SPRoomQueueCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *indexLabel;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) SPScaleButton *removeBtn;
@property (nonatomic, copy, nullable) void (^onRemoveTap)(void);
+ (NSString *)reuseId;
- (void)configureWithItem:(SPSocialRoomQueueItem *)item index:(NSInteger)idx canControl:(BOOL)canControl;
@end

@implementation SPRoomQueueCell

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

        _indexLabel = [UILabel new];
        _indexLabel.font = [SPTheme monospacedDigitFontOfSize:12 weight:UIFontWeightSemibold];
        _indexLabel.textColor = SPTheme.textTertiaryColor;
        _indexLabel.textAlignment = NSTextAlignmentCenter;
        [_card addSubview:_indexLabel];

        _coverView = [UIImageView new];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 7.0;
        [_coverView sp_applyCoverChrome];
        [_card addSubview:_coverView];

        _titleLabel = [UILabel new];
        _titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
        _titleLabel.textColor = SPTheme.textPrimaryColor;
        [_card addSubview:_titleLabel];

        _metaLabel = [UILabel new];
        _metaLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        _metaLabel.textColor = SPTheme.textSecondaryColor;
        [_card addSubview:_metaLabel];

        _removeBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
        [_removeBtn sp_setSymbol:@"xmark" size:13 weight:UIImageSymbolWeightSemibold animated:NO];
        _removeBtn.tintColor = SPTheme.textTertiaryColor;
        [_removeBtn addTarget:self action:@selector(removeTapped) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_removeBtn];

        [_card mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self.contentView).insets(UIEdgeInsetsMake(4, SPMarginHorizontal, 4, SPMarginHorizontal));
        }];
        [_indexLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.card).offset(8);
            make.centerY.equalTo(self.card);
            make.width.mas_equalTo(20);
        }];
        [_coverView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.indexLabel.mas_right).offset(4);
            make.top.equalTo(self.card).offset(9);
            make.bottom.equalTo(self.card).offset(-9);
            make.size.mas_equalTo(CGSizeMake(44, 44));
        }];
        [_removeBtn mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.card).offset(-6);
            make.centerY.equalTo(self.card);
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
        [_titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.coverView).offset(3);
            make.left.equalTo(self.coverView.mas_right).offset(11);
            make.right.equalTo(self.removeBtn.mas_left).offset(-6);
        }];
        [_metaLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.titleLabel.mas_bottom).offset(3);
            make.left.right.equalTo(self.titleLabel);
        }];
    }
    return self;
}

- (void)configureWithItem:(SPSocialRoomQueueItem *)item index:(NSInteger)idx canControl:(BOOL)canControl {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.card.backgroundColor = isLight
        ? [UIColor colorWithWhite:1.0 alpha:0.95]
        : [UIColor colorWithRed:0.11 green:0.116 blue:0.145 alpha:0.88];
    self.card.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.card.layer.borderColor = isLight
        ? [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;

    self.indexLabel.text = [NSString stringWithFormat:@"%ld", (long)(idx + 1)];
    [self.coverView sp_setImageWithURLString:item.track.coverURL placeholderColor:SPTheme.highlightColor];
    self.titleLabel.text = item.track.name;
    self.metaLabel.text = [NSString stringWithFormat:@"%@ · %@ 点歌", [item.track artistNames], item.addedByNickname ?: @"成员"];
    self.removeBtn.hidden = !canControl;
}

- (void)removeTapped {
    if (self.onRemoveTap) self.onRemoveTap();
}

@end

#pragma mark - SPListenRoomViewController

@interface SPListenRoomViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIImageView *backdropCoverView;
@property (nonatomic, strong) UIVisualEffectView *backdropBlurView;
@property (nonatomic, strong) SPGradientView *ambientBg;
@property (nonatomic, strong) UIView *decorRingOuter;
@property (nonatomic, strong) UIView *decorRingInner;
@property (nonatomic, strong) UIView *ambientGlowOrb;
@property (nonatomic, strong, nullable) UIColor *currentThemeColor;
@property (nonatomic, copy, nullable) NSString *lastCoverURL;
@property (nonatomic, assign) NSUInteger lastRenderedMemberCount;

@property (nonatomic, strong) UILabel *roomTitleLabel;
@property (nonatomic, strong) UILabel *roomModeSubtitleLabel;

@property (nonatomic, strong) UIStackView *memberAvatarsStack;
@property (nonatomic, strong) UILabel *memberSummaryLabel;
@property (nonatomic, strong) SPScaleButton *inviteCodePill;

@property (nonatomic, strong) UIView *stageCard;
@property (nonatomic, strong) UIView *coverShadowWrap;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UIView *syncPill;
@property (nonatomic, strong) UIView *livePulseDot;
@property (nonatomic, strong) UIView *livePulseRing;
@property (nonatomic, strong) UILabel *syncBadgeLabel;
@property (nonatomic, strong) UILabel *trackNameLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *stageLyricLabel;
@property (nonatomic, strong) SPScaleButton *stageReactBtn;
@property (nonatomic, strong) UILabel *warningLabel;
@property (nonatomic, strong, nullable) SPLyricDocument *roomLyricsDoc;
@property (nonatomic, copy, nullable) NSString *roomLyricsTrackId;
@property (nonatomic, strong) UISlider *progressSlider;
@property (nonatomic, strong) UILabel *currentTimeLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, strong) SPScaleButton *prevTrackBtn;
@property (nonatomic, strong) SPScaleButton *playPauseBtn;
@property (nonatomic, strong) SPScaleButton *nextQueueBtn;
@property (nonatomic, strong) SPScaleButton *pickSongBtn;

// 自定义精致双胶囊切换条
@property (nonatomic, strong) UIView *tabBarTrack;
@property (nonatomic, strong) UIView *tabIndicator;
@property (nonatomic, strong) MASConstraint *tabIndicatorCenterX;
@property (nonatomic, strong) SPScaleButton *chatTabBtn;
@property (nonatomic, strong) SPScaleButton *queueTabBtn;
@property (nonatomic, assign) NSInteger selectedTabIndex; // 0: 房间聊天, 1: 共享队列

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyStateWrap;
@property (nonatomic, strong) UIImageView *emptyIconView;
@property (nonatomic, strong) UILabel *emptyTitleLabel;
@property (nonatomic, strong) UIStackView *quickReactionsStack;
@property (nonatomic, strong) SPScaleButton *emptyQueuePickBtn;

@property (nonatomic, strong) UIView *chatBar;
@property (nonatomic, strong) UIView *chatBarSafeFill;
@property (nonatomic, strong) UIView *chatBarDivider;
@property (nonatomic, strong) MASConstraint *chatBarBottomConstraint;
@property (nonatomic, strong) MASConstraint *chatBarHeightConstraint;
@property (nonatomic, strong) SPScaleButton *chatPickBtn;
@property (nonatomic, strong) UITextField *chatField;
@property (nonatomic, strong) SPScaleButton *sendBtn;

@property (nonatomic, strong, nullable) NSTimer *uiTickTimer;
@property (nonatomic, copy, nullable) NSString *scrubRoomId;
@property (nonatomic, copy, nullable) NSString *scrubTrackId;
@property (nonatomic, assign) NSUInteger scrubGeneration;
@property (nonatomic, assign) BOOL isPulsing;
@end

@implementation SPListenRoomViewController

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    if (self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil]) {
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [self.uiTickTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    _currentThemeColor = nil;
    [self setupViews];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(roomDidUpdate) name:SPSocialRoomDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(chatDidUpdate) name:SPSocialRoomChatDidReceiveNotification object:nil];
    [nc addObserver:self selector:@selector(reactionDidReceive:) name:SPSocialRoomReactionDidReceiveNotification object:nil];
    [nc addObserver:self selector:@selector(keyboardWillChange:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [nc addObserver:self selector:@selector(applyThemeRefresh) name:SPThemeDidChangeNotification object:nil];

    __weak typeof(self) weakSelf = self;
    self.uiTickTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        [weakSelf updateProgressUI];
    }];

    [self renderRoom];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applyThemeRefresh];
    }
}

- (void)setupViews {
    // 0. 氛围底层：封面柔和模糊透底 + 暮紫/星海/封面主色氛围渐层 + 启动页同款同心声波光环
    _backdropCoverView = [UIImageView new];
    _backdropCoverView.contentMode = UIViewContentModeScaleAspectFill;
    _backdropCoverView.clipsToBounds = YES;
    _backdropCoverView.alpha = 0.0;
    [self.view addSubview:_backdropCoverView];

    _backdropBlurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    _backdropBlurView.userInteractionEnabled = NO;
    [_backdropCoverView addSubview:_backdropBlurView];
    [_backdropBlurView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.backdropCoverView);
    }];

    _ambientBg = [SPGradientView new];
    _ambientBg.locations = @[@0.0, @0.38, @0.74, @1.0];
    [self.view addSubview:_ambientBg];

    _ambientGlowOrb = [UIView new];
    _ambientGlowOrb.userInteractionEnabled = NO;
    _ambientGlowOrb.layer.cornerRadius = 150.0;
    _ambientGlowOrb.alpha = 0.24;
    [self.view addSubview:_ambientGlowOrb];

    _decorRingOuter = [UIView new];
    _decorRingOuter.userInteractionEnabled = NO;
    _decorRingOuter.layer.cornerRadius = 144.0;
    _decorRingOuter.layer.borderWidth = 1.0;
    [self.view addSubview:_decorRingOuter];

    _decorRingInner = [UIView new];
    _decorRingInner.userInteractionEnabled = NO;
    _decorRingInner.layer.cornerRadius = 98.0;
    _decorRingInner.layer.borderWidth = 1.0;
    [self.view addSubview:_decorRingInner];

    // 1. 顶部导航栏（返回 | 房间名 | 更多菜单）
    UIView *navBar = [UIView new];
    [self.view addSubview:navBar];

    SPScaleButton *backBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [backBtn sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    backBtn.tintColor = SPTheme.textPrimaryColor;
    [backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:backBtn];

    _roomTitleLabel = [UILabel new];
    _roomTitleLabel.font = SPTheme.headlineFont;
    _roomTitleLabel.textColor = SPTheme.textPrimaryColor;
    _roomTitleLabel.textAlignment = NSTextAlignmentCenter;

    _roomModeSubtitleLabel = [UILabel new];
    _roomModeSubtitleLabel.font = SPTheme.microFont;
    _roomModeSubtitleLabel.textColor = SPTheme.textSecondaryColor;
    _roomModeSubtitleLabel.textAlignment = NSTextAlignmentCenter;
    _roomModeSubtitleLabel.hidden = YES;

    UIStackView *navTitleStack = [[UIStackView alloc] initWithArrangedSubviews:@[_roomTitleLabel, _roomModeSubtitleLabel]];
    navTitleStack.axis = UILayoutConstraintAxisVertical;
    navTitleStack.spacing = 1;
    [navBar addSubview:navTitleStack];

    SPScaleButton *moreRoomBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [moreRoomBtn sp_setSymbol:@"ellipsis" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    moreRoomBtn.tintColor = SPTheme.textPrimaryColor;
    moreRoomBtn.accessibilityLabel = @"房间菜单";
    [moreRoomBtn addTarget:self action:@selector(roomMoreMenuTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:moreRoomBtn];

    // 2. 顶部同听成员头像堆叠（最多 5 个，重叠 -8pt）+ 星海蓝邀请码胶囊
    UIView *presenceStrip = [UIView new];
    [self.view addSubview:presenceStrip];

    UIControl *membersTapArea = [UIControl new];
    [membersTapArea addTarget:self action:@selector(membersTapped) forControlEvents:UIControlEventTouchUpInside];
    [presenceStrip addSubview:membersTapArea];

    _memberAvatarsStack = [UIStackView new];
    _memberAvatarsStack.axis = UILayoutConstraintAxisHorizontal;
    _memberAvatarsStack.spacing = -8;
    _memberAvatarsStack.userInteractionEnabled = NO;
    [membersTapArea addSubview:_memberAvatarsStack];

    _memberSummaryLabel = [UILabel new];
    _memberSummaryLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
    _memberSummaryLabel.textColor = SPTheme.textSecondaryColor;
    _memberSummaryLabel.userInteractionEnabled = NO;
    [membersTapArea addSubview:_memberSummaryLabel];

    _inviteCodePill = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _inviteCodePill.layer.cornerRadius = 14.0;
    _inviteCodePill.layer.cornerCurve = kCACornerCurveContinuous;
    _inviteCodePill.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    UIButtonConfiguration *invCfg = [UIButtonConfiguration plainButtonConfiguration];
    invCfg.image = [SPTheme symbol:@"person.badge.plus" size:12 weight:UIImageSymbolWeightSemibold];
    invCfg.imagePadding = 5;
    invCfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 11, 0, 11);
    invCfg.baseForegroundColor = SPTheme.socialBlueColor;
    invCfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *d = [incoming mutableCopy];
        d[NSFontAttributeName] = [SPTheme monospacedDigitFontOfSize:12 weight:UIFontWeightBold];
        return d;
    };
    _inviteCodePill.configuration = invCfg;
    [_inviteCodePill addTarget:self action:@selector(inviteTapped) forControlEvents:UIControlEventTouchUpInside];
    [presenceStrip addSubview:_inviteCodePill];

    // 3. 沉浸式磨砂玻璃同步舞台卡片（同心圆角：外 24pt / 边距 14pt / 封面 11pt）
    _stageCard = [UIView new];
    _stageCard.layer.cornerRadius = SPRadiusLG;
    _stageCard.layer.cornerCurve = kCACornerCurveContinuous;
    _stageCard.layer.shadowColor = UIColor.blackColor.CGColor;
    _stageCard.layer.shadowOffset = CGSizeMake(0, 10);
    _stageCard.layer.shadowRadius = 24.0;
    [self.view addSubview:_stageCard];

    _coverShadowWrap = [UIView new];
    _coverShadowWrap.layer.shadowColor = UIColor.blackColor.CGColor;
    _coverShadowWrap.layer.shadowOffset = CGSizeMake(0, 6);
    _coverShadowWrap.layer.shadowRadius = 12.0;
    _coverShadowWrap.layer.shadowOpacity = 0.28f;
    [_stageCard addSubview:_coverShadowWrap];

    _coverView = [UIImageView new];
    _coverView.contentMode = UIViewContentModeScaleAspectFill;
    _coverView.clipsToBounds = YES;
    _coverView.layer.cornerRadius = SPRadiusSM;
    _coverView.layer.cornerCurve = kCACornerCurveContinuous;
    _coverView.backgroundColor = SPTheme.highlightColor;
    _coverView.userInteractionEnabled = YES;
    [_coverView sp_applyCoverChrome];
    [_coverView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(coverTapped)]];
    [_coverShadowWrap addSubview:_coverView];

    _syncPill = [UIView new];
    _syncPill.layer.cornerRadius = 10.5;
    _syncPill.layer.cornerCurve = kCACornerCurveContinuous;
    _syncPill.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _syncPill.userInteractionEnabled = YES;
    [_syncPill addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(syncPillTapped)]];
    [_stageCard addSubview:_syncPill];

    _livePulseRing = [UIView new];
    _livePulseRing.backgroundColor = [SPTheme.accentColor colorWithAlphaComponent:0.35];
    _livePulseRing.layer.cornerRadius = 6.0;
    [_syncPill addSubview:_livePulseRing];

    _livePulseDot = [UIView new];
    _livePulseDot.backgroundColor = SPTheme.accentColor;
    _livePulseDot.layer.cornerRadius = 3.5;
    [_syncPill addSubview:_livePulseDot];

    _syncBadgeLabel = [UILabel new];
    _syncBadgeLabel.font = [SPTheme fontOfSize:11 weight:UIFontWeightSemibold];
    _syncBadgeLabel.textColor = SPTheme.accentColor;
    [_syncPill addSubview:_syncBadgeLabel];

    _trackNameLabel = [UILabel new];
    _trackNameLabel.font = SPTheme.title2Font;
    _trackNameLabel.textColor = SPTheme.textPrimaryColor;
    [_stageCard addSubview:_trackNameLabel];

    _artistLabel = [UILabel new];
    _artistLabel.font = SPTheme.subheadFont;
    _artistLabel.textColor = SPTheme.textSecondaryColor;
    [_stageCard addSubview:_artistLabel];

    // 实时同步歌词行 + 一键氛围表情弹幕按钮
    _stageLyricLabel = [UILabel new];
    _stageLyricLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
    _stageLyricLabel.textColor = SPTheme.textSecondaryColor;
    _stageLyricLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _stageLyricLabel.text = @"";
    [_stageCard addSubview:_stageLyricLabel];

    _stageReactBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    [_stageReactBtn setTitle:@"🔥" forState:UIControlStateNormal];
    _stageReactBtn.titleLabel.font = [UIFont systemFontOfSize:14];
    _stageReactBtn.backgroundColor = [SPTheme.highlightColor colorWithAlphaComponent:0.85];
    _stageReactBtn.layer.cornerRadius = 13.0;
    _stageReactBtn.layer.cornerCurve = kCACornerCurveCircular;
    _stageReactBtn.accessibilityLabel = @"发送氛围表情弹幕";
    [_stageReactBtn addTarget:self action:@selector(stageReactionTapped) forControlEvents:UIControlEventTouchUpInside];
    [_stageCard addSubview:_stageReactBtn];

    _warningLabel = [UILabel new];
    _warningLabel.font = SPTheme.captionFont;
    _warningLabel.textColor = SPTheme.dangerSoftColor;
    _warningLabel.numberOfLines = 0;
    _warningLabel.hidden = YES;
    [_stageCard addSubview:_warningLabel];

    _progressSlider = [UISlider new];
    _progressSlider.minimumTrackTintColor = SPTheme.textPrimaryColor;
    _progressSlider.maximumTrackTintColor = SPTheme.highlightColor;
    [_progressSlider setThumbImage:SPMakeSliderThumbImage(12, SPTheme.textPrimaryColor) forState:UIControlStateNormal];
    [_progressSlider setThumbImage:SPMakeSliderThumbImage(15, SPTheme.textPrimaryColor) forState:UIControlStateHighlighted];
    [_progressSlider addTarget:self action:@selector(sliderDown) forControlEvents:UIControlEventTouchDown];
    [_progressSlider addTarget:self action:@selector(sliderValueChanged) forControlEvents:UIControlEventValueChanged];
    [_progressSlider addTarget:self action:@selector(sliderUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [_progressSlider addTarget:self action:@selector(sliderCancelled) forControlEvents:UIControlEventTouchCancel];
    [_stageCard addSubview:_progressSlider];

    _currentTimeLabel = [UILabel new];
    _currentTimeLabel.font = [SPTheme monospacedDigitFontOfSize:11 weight:UIFontWeightMedium];
    _currentTimeLabel.textColor = SPTheme.textSecondaryColor;
    _currentTimeLabel.text = @"0:00";
    [_stageCard addSubview:_currentTimeLabel];

    _durationLabel = [UILabel new];
    _durationLabel.font = [SPTheme monospacedDigitFontOfSize:11 weight:UIFontWeightMedium];
    _durationLabel.textColor = SPTheme.textSecondaryColor;
    _durationLabel.textAlignment = NSTextAlignmentRight;
    _durationLabel.text = @"0:00";
    [_stageCard addSubview:_durationLabel];

    _prevTrackBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_prevTrackBtn sp_setSymbol:@"backward.end.fill" size:19 weight:UIImageSymbolWeightSemibold animated:NO];
    _prevTrackBtn.tintColor = SPTheme.textPrimaryColor;
    _prevTrackBtn.accessibilityLabel = @"重播本曲";
    [_prevTrackBtn addTarget:self action:@selector(restartTrackTapped) forControlEvents:UIControlEventTouchUpInside];

    // Spotify 高对比居中圆形播放按钮
    _playPauseBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    _playPauseBtn.backgroundColor = SPTheme.textPrimaryColor;
    _playPauseBtn.tintColor = SPOnAccentColor();
    _playPauseBtn.layer.cornerRadius = 23.0;
    _playPauseBtn.layer.cornerCurve = kCACornerCurveCircular;
    _playPauseBtn.layer.shadowColor = UIColor.blackColor.CGColor;
    _playPauseBtn.layer.shadowOffset = CGSizeMake(0, 4);
    _playPauseBtn.layer.shadowRadius = 10.0;
    _playPauseBtn.layer.shadowOpacity = 0.24f;
    [_playPauseBtn sp_setSymbol:@"play.fill" size:18 weight:UIImageSymbolWeightBold animated:NO];
    [_playPauseBtn addTarget:self action:@selector(playPauseTapped) forControlEvents:UIControlEventTouchUpInside];

    _nextQueueBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_nextQueueBtn sp_setSymbol:@"forward.end.fill" size:19 weight:UIImageSymbolWeightSemibold animated:NO];
    _nextQueueBtn.tintColor = SPTheme.textPrimaryColor;
    _nextQueueBtn.accessibilityLabel = @"下一首";
    [_nextQueueBtn addTarget:self action:@selector(playNextFromQueueTapped) forControlEvents:UIControlEventTouchUpInside];

    [_stageCard addSubview:_prevTrackBtn];
    [_stageCard addSubview:_playPauseBtn];
    [_stageCard addSubview:_nextQueueBtn];

    // 4. 悬浮磨砂胶囊双 Tab 切换条（沉静高定质感，告别大片刺眼绿条）
    _tabBarTrack = [UIView new];
    _tabBarTrack.layer.cornerRadius = 19.0;
    _tabBarTrack.layer.cornerCurve = kCACornerCurveContinuous;
    _tabBarTrack.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    [self.view addSubview:_tabBarTrack];

    _tabIndicator = [UIView new];
    _tabIndicator.layer.cornerRadius = 16.0;
    _tabIndicator.layer.cornerCurve = kCACornerCurveContinuous;
    _tabIndicator.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _tabIndicator.layer.shadowColor = UIColor.blackColor.CGColor;
    _tabIndicator.layer.shadowOffset = CGSizeMake(0, 2);
    _tabIndicator.layer.shadowRadius = 6.0;
    [_tabBarTrack addSubview:_tabIndicator];

    _chatTabBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _chatTabBtn.isStatic = YES;
    _chatTabBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightBold];
    [_chatTabBtn setTitle:@"房间聊天" forState:UIControlStateNormal];
    [_chatTabBtn addTarget:self action:@selector(selectChatTab) forControlEvents:UIControlEventTouchUpInside];
    [_tabBarTrack addSubview:_chatTabBtn];

    _queueTabBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _queueTabBtn.isStatic = YES;
    _queueTabBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
    [_queueTabBtn setTitle:@"共享队列" forState:UIControlStateNormal];
    [_queueTabBtn addTarget:self action:@selector(selectQueueTab) forControlEvents:UIControlEventTouchUpInside];
    [_tabBarTrack addSubview:_queueTabBtn];

    // 5. 列表 + 互动空态（聊天空态提供 3 个一键快捷表情，队列空态提供点歌主按钮）
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 60;
    _tableView.contentInset = UIEdgeInsetsMake(6, 0, 12, 0);
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPRoomChatCell.class forCellReuseIdentifier:[SPRoomChatCell reuseId]];
    [_tableView registerClass:SPRoomQueueCell.class forCellReuseIdentifier:[SPRoomQueueCell reuseId]];
    [self.view addSubview:_tableView];

    _emptyStateWrap = [UIView new];
    _emptyStateWrap.hidden = YES;
    [self.view addSubview:_emptyStateWrap];

    _emptyIconView = [UIImageView new];
    _emptyIconView.tintColor = SPTheme.textTertiaryColor;
    _emptyIconView.contentMode = UIViewContentModeScaleAspectFit;
    [_emptyStateWrap addSubview:_emptyIconView];

    _emptyTitleLabel = [UILabel new];
    _emptyTitleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    _emptyTitleLabel.textColor = SPTheme.textSecondaryColor;
    _emptyTitleLabel.textAlignment = NSTextAlignmentCenter;
    _emptyTitleLabel.numberOfLines = 0;
    [_emptyStateWrap addSubview:_emptyTitleLabel];

    NSArray<NSString *> *quickEmojis = @[@"🔥", @"🎧", @"👍"];
    NSMutableArray<UIView *> *reactionBtns = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)quickEmojis.count; i++) {
        SPScaleButton *rb = [SPScaleButton buttonWithType:UIButtonTypeCustom];
        rb.tag = i;
        [rb setTitle:quickEmojis[i] forState:UIControlStateNormal];
        rb.titleLabel.font = [UIFont systemFontOfSize:18];
        rb.backgroundColor = SPTheme.highlightColor;
        rb.layer.cornerRadius = 18.0;
        rb.layer.cornerCurve = kCACornerCurveContinuous;
        rb.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        rb.layer.borderColor = SPTheme.separatorColor.CGColor;
        [rb addTarget:self action:@selector(quickReactionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [rb mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(52, 36));
        }];
        [reactionBtns addObject:rb];
    }
    _quickReactionsStack = [[UIStackView alloc] initWithArrangedSubviews:reactionBtns];
    _quickReactionsStack.axis = UILayoutConstraintAxisHorizontal;
    _quickReactionsStack.spacing = 10;
    [_emptyStateWrap addSubview:_quickReactionsStack];

    _emptyQueuePickBtn = [SPScaleButton buttonWithStyle:SPButtonStyleSecondary title:@"点一首歌"];
    _emptyQueuePickBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
    _emptyQueuePickBtn.layer.cornerRadius = 18.0;
    _emptyQueuePickBtn.hidden = YES;
    [_emptyQueuePickBtn addTarget:self action:@selector(pickSongTapped) forControlEvents:UIControlEventTouchUpInside];
    [_emptyStateWrap addSubview:_emptyQueuePickBtn];

    // 6. 底部聊天输入框（左侧 + 点歌入口，右侧星海蓝发送按钮）
    _chatBarSafeFill = [UIView new];
    _chatBarSafeFill.backgroundColor = SPTheme.elevatedColor;
    [self.view addSubview:_chatBarSafeFill];

    _chatBar = [UIView new];
    _chatBar.backgroundColor = SPTheme.elevatedColor;
    _chatBar.clipsToBounds = YES;
    [self.view addSubview:_chatBar];

    _chatBarDivider = [UIView new];
    _chatBarDivider.backgroundColor = SPTheme.separatorColor;
    [_chatBar addSubview:_chatBarDivider];

    _chatPickBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_chatPickBtn sp_setSymbol:@"plus" size:17 weight:UIImageSymbolWeightSemibold animated:NO];
    _chatPickBtn.tintColor = SPTheme.textPrimaryColor;
    _chatPickBtn.backgroundColor = SPTheme.highlightColor;
    _chatPickBtn.layer.cornerRadius = 18.0;
    _chatPickBtn.layer.cornerCurve = kCACornerCurveCircular;
    _chatPickBtn.accessibilityLabel = @"点歌";
    [_chatPickBtn addTarget:self action:@selector(pickSongTapped) forControlEvents:UIControlEventTouchUpInside];
    [_chatBar addSubview:_chatPickBtn];

    UIView *fieldWrap = [UIView new];
    fieldWrap.backgroundColor = SPTheme.highlightColor;
    fieldWrap.layer.cornerRadius = 19.0;
    fieldWrap.layer.cornerCurve = kCACornerCurveContinuous;
    [_chatBar addSubview:fieldWrap];

    _chatField = [UITextField new];
    _chatField.placeholder = @"在房间里聊一句...";
    _chatField.font = [SPTheme fontOfSize:15 weight:UIFontWeightRegular];
    _chatField.textColor = SPTheme.textPrimaryColor;
    _chatField.tintColor = SPTheme.socialBlueColor;
    _chatField.returnKeyType = UIReturnKeySend;
    _chatField.delegate = self;
    [_chatField addTarget:self action:@selector(chatInputChanged) forControlEvents:UIControlEventEditingChanged];
    [fieldWrap addSubview:_chatField];

    _sendBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_sendBtn sp_setSymbol:@"arrow.up.circle.fill" size:28 weight:UIImageSymbolWeightRegular animated:NO];
    _sendBtn.tintColor = SPTheme.socialBlueColor;
    _sendBtn.alpha = 0.35;
    _sendBtn.enabled = NO;
    [_sendBtn addTarget:self action:@selector(sendChatTapped) forControlEvents:UIControlEventTouchUpInside];
    [_chatBar addSubview:_sendBtn];

    // Constraints
    [_backdropCoverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(420);
    }];
    [_ambientBg mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(460);
    }];
    [_ambientGlowOrb mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.view).offset(-40);
        make.top.equalTo(self.view).offset(40);
        make.size.mas_equalTo(CGSizeMake(300, 300));
    }];
    [navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(50);
    }];
    [backBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(navBar).offset(8);
        make.bottom.equalTo(navBar).offset(-3);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [moreRoomBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(navBar).offset(-8);
        make.centerY.equalTo(backBtn);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [navTitleStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(backBtn);
        make.left.equalTo(backBtn.mas_right).offset(6);
        make.right.equalTo(moreRoomBtn.mas_left).offset(-6);
    }];

    [presenceStrip mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom).offset(4);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
        make.height.mas_equalTo(32);
    }];
    [_inviteCodePill mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.centerY.equalTo(presenceStrip);
        make.height.mas_equalTo(28);
    }];
    [membersTapArea mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.bottom.equalTo(presenceStrip);
        make.right.lessThanOrEqualTo(self.inviteCodePill.mas_left).offset(-10);
    }];
    [_memberAvatarsStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.centerY.equalTo(membersTapArea);
        make.height.mas_equalTo(26);
    }];
    [_memberSummaryLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.memberAvatarsStack.mas_right).offset(8);
        make.right.centerY.equalTo(membersTapArea);
    }];

    [_stageCard mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(presenceStrip.mas_bottom).offset(10);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
    }];
    [_decorRingOuter mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.view);
        make.centerY.equalTo(self.stageCard.mas_top).offset(44);
        make.size.mas_equalTo(CGSizeMake(288, 288));
    }];
    [_decorRingInner mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.decorRingOuter);
        make.size.mas_equalTo(CGSizeMake(196, 196));
    }];
    [_coverShadowWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.equalTo(self.stageCard).offset(14);
        make.size.mas_equalTo(CGSizeMake(76, 76));
    }];
    [_coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.coverShadowWrap);
    }];
    [_syncPill mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.coverShadowWrap).offset(1);
        make.left.equalTo(self.coverShadowWrap.mas_right).offset(13);
        make.right.lessThanOrEqualTo(self.stageCard).offset(-14);
        make.height.mas_equalTo(21);
    }];
    [_livePulseRing mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.syncPill).offset(7);
        make.centerY.equalTo(self.syncPill);
        make.size.mas_equalTo(CGSizeMake(12, 12));
    }];
    [_livePulseDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.livePulseRing);
        make.size.mas_equalTo(CGSizeMake(6.5, 6.5));
    }];
    [_syncBadgeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.livePulseRing.mas_right).offset(4);
        make.right.equalTo(self.syncPill).offset(-9);
        make.centerY.equalTo(self.syncPill);
    }];
    [_trackNameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.syncPill.mas_bottom).offset(6);
        make.left.equalTo(self.syncPill);
        make.right.equalTo(self.stageCard).offset(-14);
    }];
    [_artistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.trackNameLabel.mas_bottom).offset(3);
        make.left.right.equalTo(self.trackNameLabel);
    }];
    [_stageReactBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.coverShadowWrap.mas_bottom).offset(9);
        make.right.equalTo(self.stageCard).offset(-14);
        make.size.mas_equalTo(CGSizeMake(26, 26));
    }];
    [_stageLyricLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.stageCard).offset(14);
        make.right.equalTo(self.stageReactBtn.mas_left).offset(-8);
        make.centerY.equalTo(self.stageReactBtn);
    }];
    [_warningLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.stageReactBtn.mas_bottom).offset(4);
        make.left.equalTo(self.stageCard).offset(14);
        make.right.equalTo(self.stageCard).offset(-14);
    }];
    [_progressSlider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.stageReactBtn.mas_bottom).offset(6);
        make.left.equalTo(self.stageCard).offset(14);
        make.right.equalTo(self.stageCard).offset(-14);
    }];
    [_currentTimeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.progressSlider.mas_bottom).offset(1);
        make.left.equalTo(self.progressSlider);
    }];
    [_durationLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.currentTimeLabel);
        make.right.equalTo(self.progressSlider);
    }];
    [_playPauseBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.currentTimeLabel.mas_bottom).offset(10);
        make.centerX.equalTo(self.stageCard);
        make.bottom.equalTo(self.stageCard).offset(-14);
        make.size.mas_equalTo(CGSizeMake(46, 46));
    }];
    [_prevTrackBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.playPauseBtn.mas_left).offset(-28);
        make.centerY.equalTo(self.playPauseBtn);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_nextQueueBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.playPauseBtn.mas_right).offset(28);
        make.centerY.equalTo(self.playPauseBtn);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];

    [_tabBarTrack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.stageCard.mas_bottom).offset(12);
        make.left.right.equalTo(self.stageCard);
        make.height.mas_equalTo(38);
    }];
    [_chatTabBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.bottom.equalTo(self.tabBarTrack);
        make.width.equalTo(self.tabBarTrack).multipliedBy(0.5);
    }];
    [_queueTabBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.top.bottom.equalTo(self.tabBarTrack);
        make.width.equalTo(self.tabBarTrack).multipliedBy(0.5);
    }];
    [_tabIndicator mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.tabBarTrack).offset(3);
        make.bottom.equalTo(self.tabBarTrack).offset(-3);
        make.width.equalTo(self.tabBarTrack).multipliedBy(0.5).offset(-6);
        self.tabIndicatorCenterX = make.centerX.equalTo(self.chatTabBtn);
    }];

    [_chatBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.equalTo(self.view);
        self.chatBarBottomConstraint = make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideBottom);
        self.chatBarHeightConstraint = make.height.mas_equalTo(54);
    }];
    [_chatBarSafeFill mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.chatBar.mas_top);
        make.left.right.bottom.equalTo(self.view);
    }];
    [_chatBarDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.chatBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [_chatPickBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.chatBar).offset(SPMarginHorizontal);
        make.centerY.equalTo(self.chatBar);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [_sendBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.chatBar).offset(-12);
        make.centerY.equalTo(self.chatBar);
        make.size.mas_equalTo(CGSizeMake(38, 38));
    }];
    [fieldWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.chatPickBtn.mas_right).offset(8);
        make.right.equalTo(self.sendBtn.mas_left).offset(-8);
        make.centerY.equalTo(self.chatBar);
        make.height.mas_equalTo(38);
    }];
    [_chatField mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(fieldWrap).insets(UIEdgeInsetsMake(0, 14, 0, 14));
    }];

    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.tabBarTrack.mas_bottom).offset(6);
        make.left.right.equalTo(self.view);
        make.bottom.equalTo(self.chatBar.mas_top);
    }];
    [_emptyStateWrap mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.tableView);
        make.left.equalTo(self.view).offset(32);
        make.right.equalTo(self.view).offset(-32);
    }];
    [_emptyIconView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.centerX.equalTo(self.emptyStateWrap);
        make.size.mas_equalTo(CGSizeMake(28, 28));
    }];
    [_emptyTitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.emptyIconView.mas_bottom).offset(8);
        make.left.right.equalTo(self.emptyStateWrap);
    }];
    [_quickReactionsStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.emptyTitleLabel.mas_bottom).offset(14);
        make.centerX.equalTo(self.emptyStateWrap);
        make.bottom.equalTo(self.emptyStateWrap);
    }];
    [_emptyQueuePickBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.emptyTitleLabel.mas_bottom).offset(14);
        make.centerX.equalTo(self.emptyStateWrap);
        make.width.mas_equalTo(124);
        make.height.mas_equalTo(36);
    }];

    [self applyTabSelectionAnimated:NO];
    [self applyThemeRefresh];
}

- (void)applyThemeRefresh {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *bg = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc];
    UIColor *twilight = [SPTheme.twilightTopColor resolvedColorWithTraitCollection:tc];
    UIColor *ocean = [SPTheme.oceanTopColor resolvedColorWithTraitCollection:tc];

    self.backdropBlurView.effect = [UIBlurEffect effectWithStyle:(isLight ? UIBlurEffectStyleSystemUltraThinMaterialLight
                                                                          : UIBlurEffectStyleSystemUltraThinMaterialDark)];
    BOOL hasBackdropImg = (self.backdropCoverView.image != nil);
    self.backdropCoverView.alpha = hasBackdropImg ? (isLight ? 0.14 : 0.30) : 0.0;

    if (self.currentThemeColor) {
        UIColor *rich = [self.currentThemeColor sp_clampedForDarkBackground];
        UIColor *topTint = [rich colorWithAlphaComponent:(isLight ? 0.24 : 0.62)];
        UIColor *midTint = [[rich sp_darkenedBy:0.35] colorWithAlphaComponent:(isLight ? 0.12 : 0.34)];
        [self.ambientBg setColors:@[topTint, midTint, [bg colorWithAlphaComponent:0.94], bg] animated:YES];
        self.ambientGlowOrb.backgroundColor = [rich colorWithAlphaComponent:(isLight ? 0.16 : 0.32)];
    } else {
        // 默认暮夜紫 → 星海蓝过渡
        [self.ambientBg setColors:@[
            twilight,
            [ocean colorWithAlphaComponent:(isLight ? 0.45 : 0.60)],
            [bg colorWithAlphaComponent:0.94],
            bg
        ] animated:YES];
        self.ambientGlowOrb.backgroundColor = [SPTheme.socialVioletFillColor colorWithAlphaComponent:(isLight ? 0.12 : 0.22)];
    }

    UIColor *outerRingColor = isLight
        ? [[SPTheme.socialVioletColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.10]
        : [UIColor colorWithWhite:1.0 alpha:0.06];
    UIColor *innerRingColor = isLight
        ? [[SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.13]
        : [UIColor colorWithWhite:1.0 alpha:0.10];
    self.decorRingOuter.layer.borderColor = outerRingColor.CGColor;
    self.decorRingInner.layer.borderColor = innerRingColor.CGColor;
    self.decorRingInner.backgroundColor = isLight ? UIColor.clearColor : [UIColor colorWithWhite:1.0 alpha:0.02];

    // 磨砂玻璃质感舞台卡片 + 1px 顶部微光描边
    self.stageCard.backgroundColor = isLight
        ? [UIColor colorWithWhite:1.0 alpha:0.88]
        : [UIColor colorWithRed:0.10 green:0.106 blue:0.138 alpha:0.82];
    self.stageCard.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.stageCard.layer.borderColor = isLight
        ? [UIColor colorWithWhite:0.0 alpha:0.07].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    self.stageCard.layer.shadowOpacity = isLight ? 0.09f : 0.36f;

    // 同步胶囊样式刷新
    SPSocialManager *mgr = [SPSocialManager shared];
    BOOL detached = mgr.roomLocallyDetached;
    BOOL isPlaying = mgr.activeRoom.isPlaying && (mgr.activeRoom.currentTrack != nil);
    if (detached) {
        UIColor *amber = [SPTheme.socialAmberColor resolvedColorWithTraitCollection:tc];
        self.syncPill.backgroundColor = [amber colorWithAlphaComponent:(isLight ? 0.13 : 0.18)];
        self.syncPill.layer.borderColor = [amber colorWithAlphaComponent:0.42].CGColor;
    } else if (isPlaying) {
        UIColor *emerald = [SPTheme.accentColor resolvedColorWithTraitCollection:tc];
        self.syncPill.backgroundColor = [emerald colorWithAlphaComponent:(isLight ? 0.10 : 0.14)];
        self.syncPill.layer.borderColor = [emerald colorWithAlphaComponent:0.32].CGColor;
    } else {
        UIColor *blue = [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc];
        self.syncPill.backgroundColor = isLight
            ? [blue colorWithAlphaComponent:0.09]
            : [UIColor colorWithWhite:1.0 alpha:0.07];
        self.syncPill.layer.borderColor = isLight
            ? [blue colorWithAlphaComponent:0.24].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    }

    // 邀请码星海蓝微光胶囊
    UIColor *blue = [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc];
    self.inviteCodePill.backgroundColor = [blue colorWithAlphaComponent:(isLight ? 0.11 : 0.15)];
    self.inviteCodePill.layer.borderColor = [blue colorWithAlphaComponent:0.35].CGColor;

    // 悬浮磨砂双 Tab 切换条
    self.tabBarTrack.backgroundColor = [SPTheme.roomTabTrackColor resolvedColorWithTraitCollection:tc];
    self.tabBarTrack.layer.borderColor = isLight
        ? [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;

    self.tabIndicator.backgroundColor = [SPTheme.roomTabIndicatorColor resolvedColorWithTraitCollection:tc];
    self.tabIndicator.layer.borderColor = isLight
        ? [UIColor colorWithWhite:0.0 alpha:0.06].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.13].CGColor;
    self.tabIndicator.layer.shadowOpacity = isLight ? 0.08f : 0.24f;

    // 进度条与滑块
    self.progressSlider.maximumTrackTintColor = isLight
        ? [UIColor colorWithWhite:0.0 alpha:0.10]
        : [UIColor colorWithWhite:1.0 alpha:0.16];
    UIColor *thumbCol = [SPTheme.textPrimaryColor resolvedColorWithTraitCollection:tc];
    [self.progressSlider setThumbImage:SPMakeSliderThumbImage(12, thumbCol) forState:UIControlStateNormal];
    [self.progressSlider setThumbImage:SPMakeSliderThumbImage(15, thumbCol) forState:UIControlStateHighlighted];

    if ([SPSocialManager shared].activeRoom) {
        [self rebuildMemberAvatars:[SPSocialManager shared].activeRoom.members];
    }
    [self applyTabSelectionAnimated:NO];
    [self.tableView reloadData];
}

- (void)updatePulseAnimationPlaying:(BOOL)playing {
    if (playing && !self.isPulsing && !UIAccessibilityIsReduceMotionEnabled()) {
        self.isPulsing = YES;
        self.livePulseRing.hidden = NO;
        CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        scale.fromValue = @(0.8);
        scale.toValue = @(1.75);
        CABasicAnimation *opacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
        opacity.fromValue = @(0.75);
        opacity.toValue = @(0.0);
        CAAnimationGroup *grp = [CAAnimationGroup animation];
        grp.animations = @[scale, opacity];
        grp.duration = 1.6;
        grp.repeatCount = HUGE_VALF;
        grp.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [self.livePulseRing.layer addAnimation:grp forKey:@"sp_live_pulse"];

        // 背景同心声波光环缓慢呼吸律动（营造安静的共同聆听空间感）
        CABasicAnimation *ringBreath = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        ringBreath.fromValue = @(1.0);
        ringBreath.toValue = @(1.055);
        ringBreath.duration = 4.2;
        ringBreath.autoreverses = YES;
        ringBreath.repeatCount = HUGE_VALF;
        ringBreath.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.decorRingOuter.layer addAnimation:ringBreath forKey:@"sp_ring_breath"];

        CABasicAnimation *innerBreath = [ringBreath copy];
        innerBreath.toValue = @(1.035);
        innerBreath.duration = 3.6;
        [self.decorRingInner.layer addAnimation:innerBreath forKey:@"sp_ring_breath"];

        // 封面轻微呼吸感 (1.0 <-> 1.015, 4s) + 背景柔光慢速流动 (20s)
        CABasicAnimation *coverBreath = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        coverBreath.fromValue = @(1.0);
        coverBreath.toValue = @(1.015);
        coverBreath.duration = 4.0;
        coverBreath.autoreverses = YES;
        coverBreath.repeatCount = HUGE_VALF;
        coverBreath.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.coverShadowWrap.layer addAnimation:coverBreath forKey:@"sp_cover_breath"];

        CABasicAnimation *orbDrift = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        orbDrift.fromValue = @(-24);
        orbDrift.toValue = @(84);
        orbDrift.duration = 20.0;
        orbDrift.autoreverses = YES;
        orbDrift.repeatCount = HUGE_VALF;
        orbDrift.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.ambientGlowOrb.layer addAnimation:orbDrift forKey:@"sp_orb_drift"];
    } else if (!playing) {
        self.isPulsing = NO;
        [self.livePulseRing.layer removeAllAnimations];
        [self.decorRingOuter.layer removeAllAnimations];
        [self.decorRingInner.layer removeAllAnimations];
        [self.coverShadowWrap.layer removeAnimationForKey:@"sp_cover_breath"];
        [self.ambientGlowOrb.layer removeAnimationForKey:@"sp_orb_drift"];
        self.livePulseRing.hidden = YES;
    }
}

- (void)rebuildMemberAvatars:(NSArray<SPSocialRoomMember *> *)members {
    for (UIView *v in [self.memberAvatarsStack.arrangedSubviews copy]) {
        [self.memberAvatarsStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    NSInteger shown = MIN((NSInteger)members.count, 5);
    for (NSInteger i = 0; i < shown; i++) {
        SPSocialRoomMember *m = members[i];
        UIView *slot = [UIView new];
        [slot mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(28, 28));
        }];

        UIView *wrap = [UIView new];
        wrap.backgroundColor = [SPTheme avatarColorForSeed:(m.userId ?: m.username ?: m.nickname)];
        wrap.layer.cornerRadius = 13.0;
        wrap.layer.cornerCurve = kCACornerCurveCircular;
        wrap.layer.borderWidth = 2.0;
        wrap.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc].CGColor;
        wrap.clipsToBounds = YES;
        [slot addSubview:wrap];
        [wrap mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(slot);
            make.size.mas_equalTo(CGSizeMake(26, 26));
        }];

        UILabel *lbl = [UILabel new];
        lbl.text = m.avatarInitial;
        lbl.font = SPTheme.microFont;
        lbl.textColor = UIColor.whiteColor;
        lbl.textAlignment = NSTextAlignmentCenter;
        [wrap addSubview:lbl];
        [lbl mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(wrap); }];

        NSString *absURL = [SPSocialAPIClient resolvedAbsoluteURLString:m.avatarURL];
        if (absURL.length > 0) {
            UIImageView *iv = [UIImageView new];
            iv.contentMode = UIViewContentModeScaleAspectFill;
            [wrap addSubview:iv];
            [iv mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(wrap); }];
            [iv sd_setImageWithURL:[NSURL URLWithString:absURL]];
        }

        // 每位成员头像旁实时同步状态点（同步中翡翠绿 / 暂离琥珀色）
        UIView *syncDot = [UIView new];
        syncDot.backgroundColor = m.locallyDetached ? SPTheme.socialAmberColor : SPTheme.accentColor;
        syncDot.layer.cornerRadius = 4.0;
        syncDot.layer.borderWidth = 1.5;
        syncDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:tc].CGColor;
        [slot addSubview:syncDot];
        [syncDot mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.bottom.equalTo(slot);
            make.size.mas_equalTo(CGSizeMake(8, 8));
        }];

        [self.memberAvatarsStack addArrangedSubview:slot];
    }

    if (members.count > self.lastRenderedMemberCount && self.lastRenderedMemberCount > 0 && !UIAccessibilityIsReduceMotionEnabled()) {
        self.memberAvatarsStack.transform = CGAffineTransformMakeScale(0.92, 0.92);
        [SPTheme animateStandard:^{
            self.memberAvatarsStack.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
    self.lastRenderedMemberCount = members.count;
    self.memberSummaryLabel.text = [NSString stringWithFormat:@"%lu 人正在一起听", (unsigned long)MAX((NSUInteger)1, members.count)];
}

- (void)renderRoom {
    SPSocialManager *mgr = [SPSocialManager shared];
    SPSocialRoom *room = mgr.activeRoom;
    if (!room) {
        self.roomTitleLabel.text = @"房间已关闭";
        [self updatePulseAnimationPlaying:NO];
        return;
    }

    self.roomTitleLabel.text = room.name;
    self.roomModeSubtitleLabel.hidden = YES;
    [self.inviteCodePill setTitle:room.inviteCode forState:UIControlStateNormal];
    [self rebuildMemberAvatars:room.members];

    if (room.currentTrack) {
        NSString *urlStr = room.currentTrack.coverURL ?: @"";
        if (![urlStr isEqualToString:(self.lastCoverURL ?: @"")]) {
            self.lastCoverURL = urlStr;
            __weak typeof(self) weakSelf = self;
            [self.coverView sp_setCoverWithItem:room.currentTrack dominantColorCompletion:^(UIColor *color) {
                weakSelf.backdropCoverView.image = weakSelf.coverView.image;
                if (color) {
                    weakSelf.currentThemeColor = color;
                }
                [weakSelf applyThemeRefresh];
            }];
        }
        self.trackNameLabel.text = room.currentTrack.name;
        self.artistLabel.text = [room.currentTrack artistNames];
        [self loadRoomLyricsIfNeededForTrack:room.currentTrack];
        if (mgr.roomLocallyDetached) {
            self.syncBadgeLabel.text = @"已暂离同步 · 点此恢复";
            self.syncBadgeLabel.textColor = SPTheme.socialAmberColor;
            self.livePulseDot.backgroundColor = SPTheme.socialAmberColor;
            [self updatePulseAnimationPlaying:NO];
        } else {
            self.syncBadgeLabel.text = room.isPlaying ? @"实时同步播放中" : @"房间已暂停";
            self.syncBadgeLabel.textColor = room.isPlaying ? SPTheme.accentColor : SPTheme.textSecondaryColor;
            self.livePulseDot.backgroundColor = room.isPlaying ? SPTheme.accentColor : SPTheme.socialBlueColor;
            [self updatePulseAnimationPlaying:room.isPlaying];
        }
    } else {
        self.lastCoverURL = nil;
        self.currentThemeColor = nil;
        self.backdropCoverView.image = nil;
        self.coverView.image = [SPTheme symbol:@"headphones" size:28 weight:UIImageSymbolWeightMedium];
        self.coverView.tintColor = SPTheme.socialBlueColor;
        self.trackNameLabel.text = @"等待选歌";
        self.artistLabel.text = @"点左下角 + 挑选第一首歌";
        self.syncBadgeLabel.text = @"已就绪";
        self.syncBadgeLabel.textColor = SPTheme.socialBlueColor;
        self.livePulseDot.backgroundColor = SPTheme.socialBlueColor;
        self.roomLyricsDoc = nil;
        self.roomLyricsTrackId = nil;
        self.stageLyricLabel.text = @"";
        [self updatePulseAnimationPlaying:NO];
    }

    self.warningLabel.text = mgr.roomPlaybackWarning;
    self.warningLabel.hidden = (mgr.roomPlaybackWarning.length == 0);

    NSString *playIcon = room.isPlaying ? @"pause.fill" : @"play.fill";
    [self.playPauseBtn sp_setSymbol:playIcon size:17 weight:UIImageSymbolWeightBold animated:YES];
    [self applyThemeRefresh];

    BOOL canCtrl = mgr.canControlActiveRoom;
    self.prevTrackBtn.alpha = canCtrl ? 1.0 : 0.42;
    self.playPauseBtn.alpha = canCtrl ? 1.0 : 0.42;
    self.nextQueueBtn.alpha = canCtrl ? 1.0 : 0.42;
    self.progressSlider.userInteractionEnabled = canCtrl;

    NSString *qTitle = room.queue.count > 0
        ? [NSString stringWithFormat:@"共享队列 (%lu)", (unsigned long)room.queue.count]
        : @"共享队列";
    [self.queueTabBtn setTitle:qTitle forState:UIControlStateNormal];

    [self updateProgressUI];
    [self reloadTableAndEmptyState];
}

- (void)reloadTableAndEmptyState {
    [self.tableView reloadData];
    NSInteger count = [self tableView:self.tableView numberOfRowsInSection:0];
    self.emptyStateWrap.hidden = (count > 0);
    if (self.selectedTabIndex == 0) {
        self.emptyIconView.image = [SPTheme symbol:@"bubble.left.and.bubble.right" size:26 weight:UIImageSymbolWeightLight];
        self.emptyTitleLabel.text = @"打个招呼吧";
        self.quickReactionsStack.hidden = NO;
        self.emptyQueuePickBtn.hidden = YES;
    } else {
        self.emptyIconView.image = [SPTheme symbol:@"music.note.list" size:26 weight:UIImageSymbolWeightLight];
        self.emptyTitleLabel.text = @"队列里还没有歌";
        self.quickReactionsStack.hidden = YES;
        self.emptyQueuePickBtn.hidden = NO;
    }
}

- (void)updateProgressUI {
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    // 拖动和等待 seek 确认期间，不让定时器或房间通知写回旧进度。
    if (self.scrubTrackId) {
        if ([self isScrubbingRoom:room]) return;
        [self clearScrub];
    }
    if (!room.currentTrack) return;
    NSTimeInterval dur = room.currentTrack.duration > 0 ? room.currentTrack.duration : [SPPlayerService shared].duration;
    NSTimeInterval cur = [[SPSocialManager shared] expectedActiveRoomPositionSeconds];
    if (dur > 0) {
        self.progressSlider.value = (float)MIN(MAX(cur / dur, 0.0), 1.0);
    } else {
        self.progressSlider.value = 0;
    }
    self.currentTimeLabel.text = [SPFormatter timeString:cur];
    self.durationLabel.text = [SPFormatter timeString:dur];
    if (self.roomLyricsDoc && self.roomLyricsDoc.lines.count > 0) {
        NSInteger idx = [self.roomLyricsDoc activeLineIndexForTime:cur];
        if (idx >= 0 && idx < (NSInteger)self.roomLyricsDoc.lines.count) {
            NSString *lineText = self.roomLyricsDoc.lines[idx].text ?: @"";
            if (![self.stageLyricLabel.text isEqualToString:lineText]) {
                self.stageLyricLabel.text = lineText;
            }
        }
    }
}

- (void)loadRoomLyricsIfNeededForTrack:(SPTrack *)track {
    if (!track || track.identifier.length == 0) return;
    if ([self.roomLyricsTrackId isEqualToString:track.identifier]) return;
    self.roomLyricsTrackId = track.identifier;
    self.roomLyricsDoc = nil;
    self.stageLyricLabel.text = @"♪ 同步歌词加载中…";
    __weak typeof(self) weakSelf = self;
    NSString *tid = track.identifier;
    [[SPMusicRepository shared] fetchLyricsForTrack:track completion:^(SPLyricDocument *lyrics, NSError *error) {
        if (!weakSelf || ![weakSelf.roomLyricsTrackId isEqualToString:tid]) return;
        weakSelf.roomLyricsDoc = lyrics;
        if (lyrics.lines.count > 0) {
            [weakSelf updateProgressUI];
        } else {
            weakSelf.stageLyricLabel.text = lyrics.isInstrumental ? @"纯音乐，请欣赏" : @"";
        }
    }];
}

- (void)stageReactionTapped {
    [SPHaptics light];
    NSArray<NSString *> *pool = @[@"🔥", @"🎧", @"✨", @"👍", @"❤️"];
    NSString *emoji = pool[arc4random_uniform((uint32_t)pool.count)];
    [[SPSocialManager shared] roomSendReactionEmoji:emoji];
    [self spawnFloatingReactionEmoji:emoji];
}

- (void)reactionDidReceive:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    NSString *uid = [info[@"userId"] isKindOfClass:NSString.class] ? info[@"userId"] : [info[@"userId"] stringValue];
    if ([uid isEqualToString:[SPAuthService shared].currentUser.userId]) return;
    NSString *emoji = [info[@"emoji"] isKindOfClass:NSString.class] ? info[@"emoji"] : nil;
    if (emoji.length > 0) {
        [self spawnFloatingReactionEmoji:emoji];
    }
}

- (void)spawnFloatingReactionEmoji:(NSString *)emoji {
    if (UIAccessibilityIsReduceMotionEnabled() || CGRectIsEmpty(self.stageCard.bounds)) return;
    UILabel *lbl = [UILabel new];
    lbl.text = emoji;
    lbl.font = [UIFont systemFontOfSize:24];
    [lbl sizeToFit];
    CGFloat startX = CGRectGetMaxX(self.stageCard.frame) - 28.0 - (CGFloat)arc4random_uniform(36);
    CGFloat startY = CGRectGetMinY(self.stageCard.frame) + 96.0;
    lbl.center = CGPointMake(startX, startY);
    lbl.alpha = 0.0;
    lbl.transform = CGAffineTransformMakeScale(0.6, 0.6);
    [self.view addSubview:lbl];

    CGFloat driftX = (CGFloat)((NSInteger)arc4random_uniform(48) - 24);
    [UIView animateWithDuration:1.45 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        lbl.alpha = 1.0;
        lbl.center = CGPointMake(startX + driftX, startY - 120.0);
        lbl.transform = CGAffineTransformMakeScale(1.18, 1.18);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.30 animations:^{
            lbl.alpha = 0.0;
        } completion:^(BOOL f2) {
            [lbl removeFromSuperview];
        }];
    }];
}

#pragma mark - Tab Switch

- (void)selectChatTab {
    if (self.selectedTabIndex == 0) return;
    [SPHaptics selection];
    self.selectedTabIndex = 0;
    [self applyTabSelectionAnimated:YES];
    [self reloadTableAndEmptyState];
}

- (void)selectQueueTab {
    if (self.selectedTabIndex == 1) return;
    [SPHaptics selection];
    [self.view endEditing:YES];
    self.selectedTabIndex = 1;
    [self applyTabSelectionAnimated:YES];
    [self reloadTableAndEmptyState];
}

- (void)applyTabSelectionAnimated:(BOOL)animated {
    BOOL isChat = (self.selectedTabIndex == 0);
    [self.chatTabBtn setTitleColor:(isChat ? SPTheme.textPrimaryColor : SPTheme.textSecondaryColor) forState:UIControlStateNormal];
    [self.queueTabBtn setTitleColor:(isChat ? SPTheme.textSecondaryColor : SPTheme.textPrimaryColor) forState:UIControlStateNormal];
    self.chatTabBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:(isChat ? UIFontWeightBold : UIFontWeightMedium)];
    self.queueTabBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:(isChat ? UIFontWeightMedium : UIFontWeightBold)];

    [self.tabIndicator mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.tabBarTrack).offset(3);
        make.bottom.equalTo(self.tabBarTrack).offset(-3);
        make.width.equalTo(self.tabBarTrack).multipliedBy(0.5).offset(-6);
        make.centerX.equalTo(isChat ? self.chatTabBtn : self.queueTabBtn);
    }];
    [self.chatBarHeightConstraint setOffset:(isChat ? 54 : 0)];
    self.chatBar.alpha = isChat ? 1.0 : 0.0;
    self.chatBarSafeFill.alpha = isChat ? 1.0 : 0.0;

    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.26 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.2 options:UIViewAnimationOptionCurveEaseOut animations:^{
            [self.view layoutIfNeeded];
        } completion:nil];
    } else {
        [self.view layoutIfNeeded];
    }
}

#pragma mark - Notifications & Actions

- (void)roomDidUpdate {
    if (![SPSocialManager shared].activeRoom) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    [self renderRoom];
}

- (void)chatDidUpdate {
    if (self.selectedTabIndex == 0) {
        [self reloadTableAndEmptyState];
        NSInteger count = [SPSocialManager shared].activeRoomMessages.count;
        if (count > 0) {
            [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:count - 1 inSection:0]
                                  atScrollPosition:UITableViewScrollPositionBottom
                                          animated:YES];
        }
    }
}

- (void)keyboardWillChange:(NSNotification *)note {
    CGRect endFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    NSTimeInterval dur = [note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    CGRect local = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0.0, CGRectGetHeight(self.view.bounds) - CGRectGetMinY(local));
    CGFloat offset = overlap > self.view.safeAreaInsets.bottom ? -(overlap - self.view.safeAreaInsets.bottom) : 0.0;
    [self.chatBarBottomConstraint setOffset:offset];
    [UIView animateWithDuration:(dur > 0 ? dur : 0.25) animations:^{
        [self.view layoutIfNeeded];
    } completion:^(BOOL finished) {
        if (offset < 0 && self.selectedTabIndex == 0) {
            NSInteger count = [SPSocialManager shared].activeRoomMessages.count;
            if (count > 0) {
                [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:count - 1 inSection:0]
                                      atScrollPosition:UITableViewScrollPositionBottom
                                              animated:YES];
            }
        }
    }];
}

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)syncPillTapped {
    SPSocialManager *mgr = [SPSocialManager shared];
    if (!mgr.activeRoom) return;
    if (mgr.roomLocallyDetached) {
        [SPHaptics medium];
        [mgr resyncWithActiveRoom];
        [SPToast showMessage:@"已恢复与房间实时同步"];
    }
}

- (void)roomMoreMenuTapped {
    [SPHaptics light];
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    if (!room) return;
    __weak typeof(self) weakSelf = self;
    SPBottomSheetOption *pickOpt = [SPBottomSheetOption optionWithIcon:@"plus.circle"
                                                             iconColor:SPTheme.textPrimaryColor
                                                                 title:@"点歌 / 排进队列"
                                                              subtitle:nil
                                                              selected:NO
                                                                action:^{ [weakSelf pickSongTapped]; }];
    SPBottomSheetOption *memOpt = [SPBottomSheetOption optionWithIcon:@"person.2"
                                                            iconColor:SPTheme.socialBlueColor
                                                                title:[NSString stringWithFormat:@"房间成员 (%lu)", (unsigned long)room.members.count]
                                                             subtitle:nil
                                                             selected:NO
                                                               action:^{ [weakSelf membersTapped]; }];
    SPBottomSheetOption *invOpt = [SPBottomSheetOption optionWithIcon:@"person.badge.plus"
                                                            iconColor:SPTheme.socialBlueColor
                                                                title:[NSString stringWithFormat:@"邀请好友 · %@", room.inviteCode ?: @""]
                                                             subtitle:nil
                                                             selected:NO
                                                               action:^{ [weakSelf inviteTapped]; }];
    SPBottomSheetOption *voteOpt = [SPBottomSheetOption optionWithIcon:@"hand.thumbsup"
                                                             iconColor:SPTheme.socialAmberColor
                                                                 title:@"投票切下一首"
                                                              subtitle:@"过半数成员同意后自动切歌"
                                                              selected:NO
                                                                action:^{ [weakSelf voteSkipTapped]; }];
    SPBottomSheetOption *leaveOpt = [SPBottomSheetOption optionWithIcon:@"rectangle.portrait.and.arrow.right"
                                                              iconColor:SPTheme.dangerColor
                                                                  title:@"离开房间"
                                                               subtitle:nil
                                                               selected:NO
                                                                 action:^{ [weakSelf leaveTapped]; }];
    leaveOpt.destructive = YES;
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:room.name ?: @"一起听房间"
                                                                           subtitle:nil
                                                                         headerIcon:@"headphones"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:@[pickOpt, memOpt, invOpt, voteOpt, leaveOpt]];
    [sheet presentFrom:self];
}

- (void)voteSkipTapped {
    [SPHaptics medium];
    [[SPSocialManager shared] roomVoteSkipWithCompletion:^(NSInteger count, NSInteger required, BOOL passed, NSError *error) {
        if (error) {
            [SPToast showMessage:error.localizedDescription ?: @"投票切歌失败"];
            return;
        }
        [SPToast showMessage:passed
            ? @"投票通过，正在切换下一首"
            : [NSString stringWithFormat:@"已投票切歌（%ld/%ld）", (long)count, (long)required]];
    }];
}

- (void)restartTrackTapped {
    SPSocialManager *mgr = [SPSocialManager shared];
    if (!mgr.canControlActiveRoom) {
        [SPToast showMessage:@"仅房主可切歌"];
        return;
    }
    [SPHaptics light];
    [mgr roomSeekToSeconds:0 completion:nil];
}

- (void)quickReactionTapped:(UIButton *)sender {
    NSArray<NSString *> *emojis = @[@"🔥", @"🎧", @"👍"];
    if (sender.tag < 0 || sender.tag >= (NSInteger)emojis.count) return;
    [SPHaptics light];
    NSString *emoji = emojis[sender.tag];
    [[SPSocialManager shared] roomSendReactionEmoji:emoji];
    [self spawnFloatingReactionEmoji:emoji];
    [[SPSocialManager shared] roomSendChatText:emoji completion:^(NSError *err) {
        if (err) [SPToast showMessage:err.localizedDescription ?: @"发送失败"];
    }];
}

- (void)leaveTapped {
    [SPHaptics medium];
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    BOOL isHost = [SPSocialManager shared].isActiveRoomHost;
    NSString *sub = (room.members.count <= 1)
        ? @"离开后当前房间将关闭"
        : (isHost ? @"房主权限将移交给下一位成员" : @"离开后将退出同步");

    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *confirm = [SPBottomSheetController confirmSheetWithTitle:@"离开一起听房间？"
                                                                             subtitle:sub
                                                                           headerIcon:@"rectangle.portrait.and.arrow.right"
                                                                      headerIconColor:SPTheme.dangerColor
                                                                        highlightCode:nil
                                                                         primaryTitle:@"离开房间"
                                                                          destructive:YES
                                                                               action:^{
        [[SPSocialManager shared] leaveActiveRoomWithCompletion:^{
            [weakSelf.navigationController popViewControllerAnimated:YES];
        }];
    }];
    [confirm presentFrom:self];
}

- (void)membersTapped {
    [SPHaptics light];
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    if (!room || room.members.count == 0) return;

    __weak typeof(self) weakSelf = self;
    NSString *meId = [SPAuthService shared].currentUser.userId ?: @"";
    BOOL amHost = [SPSocialManager shared].isActiveRoomHost;
    NSMutableArray<SPBottomSheetOption *> *opts = [NSMutableArray array];
    for (SPSocialRoomMember *m in room.members) {
        BOOL isHost = [m.role isEqualToString:@"host"];
        NSString *syncStr = m.locallyDetached ? @"已暂离" : @"同步中";
        [opts addObject:[SPBottomSheetOption optionWithIcon:(isHost ? @"crown.fill" : @"person.fill")
                                                  iconColor:(isHost ? SPTheme.socialAmberColor : SPTheme.socialBlueColor)
                                                      title:m.nickname
                                                   subtitle:[NSString stringWithFormat:@"@%@ · %@ · %@", m.username, isHost ? @"房主" : @"听友", syncStr]
                                                   selected:NO
                                                     action:^{
            [weakSelf presentQuickActionsForMember:m canTransferHost:(amHost && ![m.userId isEqualToString:meId])];
        }]];
    }
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:[NSString stringWithFormat:@"房间成员 (%lu)", (unsigned long)room.members.count]
                                                                           subtitle:@"轻触任意成员查看主页、发起私聊或管理权限"
                                                                         headerIcon:@"person.2.fill"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:opts];
    [sheet presentFrom:self];
}

- (void)presentQuickActionsForMember:(SPSocialRoomMember *)m canTransferHost:(BOOL)canTransfer {
    __weak typeof(self) weakSelf = self;
    NSMutableArray<SPBottomSheetOption *> *actions = [NSMutableArray array];
    [actions addObject:[SPBottomSheetOption optionWithIcon:@"person.crop.circle"
                                                 iconColor:SPTheme.textPrimaryColor
                                                     title:@"查看个人主页"
                                                  subtitle:nil
                                                  selected:NO
                                                    action:^{
        SPUserProfileViewController *vc = [[SPUserProfileViewController alloc] initWithUserId:m.userId];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    }]];
    if (![m.userId isEqualToString:([SPAuthService shared].currentUser.userId ?: @"")]) {
        [actions addObject:[SPBottomSheetOption optionWithIcon:@"bubble.left.and.bubble.right"
                                                     iconColor:SPTheme.socialVioletColor
                                                         title:@"发起私聊"
                                                      subtitle:@"仅互关好友可私聊"
                                                      selected:NO
                                                        action:^{
            [[SPSocialAPIClient shared] openConversationWithPeerId:m.userId completion:^(SPSocialConversation *conv, NSError *err) {
                if (err || !conv) {
                    [SPToast showMessage:err.localizedDescription ?: @"互相关注后即可私聊"];
                    return;
                }
                [weakSelf.navigationController pushViewController:[[SPChatViewController alloc] initWithConversation:conv] animated:YES];
            }];
        }]];
    }
    if (canTransfer) {
        [actions addObject:[SPBottomSheetOption optionWithIcon:@"crown"
                                                     iconColor:SPTheme.socialAmberColor
                                                         title:@"转让房主给 TA"
                                                      subtitle:@"对方将接管房间播控权限"
                                                      selected:NO
                                                        action:^{
            [[SPSocialManager shared] roomTransferHostToUserId:m.userId completion:^(NSError *err) {
                [SPToast showMessage:err ? (err.localizedDescription ?: @"转让失败") : [NSString stringWithFormat:@"已将房主转让给 %@", m.nickname]];
            }];
        }]];
    }
    SPBottomSheetController *card = [SPBottomSheetController optionsSheetWithTitle:m.nickname
                                                                          subtitle:[NSString stringWithFormat:@"@%@", m.username]
                                                                        headerIcon:@"person.circle"
                                                                   headerIconColor:SPTheme.socialBlueColor
                                                                           options:actions];
    [card presentFrom:self];
}

- (void)coverTapped {
    SPTrack *t = [SPSocialManager shared].activeRoom.currentTrack;
    if (!t) return;
    [SPHaptics light];
    SPCoverPreviewViewController *preview = [[SPCoverPreviewViewController alloc] initWithTrack:t
                                                                               placeholderImage:self.coverView.image
                                                                                     themeColor:(self.currentThemeColor ?: SPTheme.twilightTopColor)];
    preview.modalPresentationStyle = UIModalPresentationOverFullScreen;
    preview.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:preview animated:YES completion:nil];
}

- (void)inviteTapped {
    [SPHaptics light];
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    if (!room) return;
    UIPasteboard.generalPasteboard.string = room.inviteCode;

    NSArray<SPSocialUser *> *friends = [SPSocialManager shared].friends;
    NSMutableArray<SPBottomSheetOption *> *opts = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    [opts addObject:[SPBottomSheetOption optionWithIcon:@"qrcode"
                                              iconColor:SPTheme.socialBlueColor
                                                  title:@"展示房间二维码 / 分享链接"
                                               subtitle:@"好友扫码或点链接直接加入本房间"
                                               selected:NO
                                                 action:^{
        [weakSelf presentRoomQRInviteSheet:room];
    }]];
    for (SPSocialUser *f in friends) {
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"paperplane.fill"
                                                  iconColor:SPTheme.socialBlueColor
                                                      title:[NSString stringWithFormat:@"邀请 %@", f.nickname]
                                                   subtitle:[NSString stringWithFormat:@"@%@ · 发送私聊房间卡片", f.username]
                                                   selected:NO
                                                     action:^{
            [[SPSocialManager shared] inviteFriendId:f.userId toActiveRoom:^(BOOL ok, NSError *err) {
                [SPToast showMessage:ok ? [NSString stringWithFormat:@"已邀请 %@", f.nickname] : (err.localizedDescription ?: @"邀请失败")];
            }];
        }]];
    }
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:[NSString stringWithFormat:@"邀请码 %@ 已复制", room.inviteCode]
                                                                           subtitle:@"扫码分享链接，或轻触互关好友发送私聊房间卡片"
                                                                         headerIcon:@"headphones"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:opts];
    [sheet presentFrom:self];
}

- (void)presentRoomQRInviteSheet:(SPSocialRoom *)room {
    NSString *inviteURL = [SPSocialAPIClient inviteURLForRoomCode:room.inviteCode ?: @""];
    UIPasteboard.generalPasteboard.string = inviteURL;
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *qrSheet = [SPBottomSheetController confirmSheetWithTitle:[NSString stringWithFormat:@"一起听 · %@", room.name ?: @"房间"]
                                                                             subtitle:@"扫码或打开链接即可加入同步听歌"
                                                                           headerIcon:@"qrcode"
                                                                      headerIconColor:SPTheme.socialBlueColor
                                                                        highlightCode:room.inviteCode
                                                                         primaryTitle:@"系统分享链接"
                                                                          destructive:NO
                                                                               action:^{
        UIActivityViewController *act = [[UIActivityViewController alloc] initWithActivityItems:@[
            [NSString stringWithFormat:@"来和我一起听歌！房间「%@」邀请码 %@：%@", room.name ?: @"一起听", room.inviteCode ?: @"", inviteURL]
        ] applicationActivities:nil];
        [SPTheme configurePopoverForViewController:act sourceView:weakSelf.inviteCodePill presentingVC:weakSelf];
        [weakSelf presentViewController:act animated:YES completion:nil];
    }];
    qrSheet.qrContentURL = inviteURL;
    [qrSheet presentFrom:self];
}

- (void)playPauseTapped {
    if (![SPSocialManager shared].canControlActiveRoom) {
        [SPToast showMessage:@"当前房间仅允许房主控播"];
        return;
    }
    [SPHaptics light];
    [[SPSocialManager shared] roomTogglePlayPause:^(NSError *err) {
        if (err) [SPToast showMessage:err.localizedDescription];
    }];
}

- (void)playNextFromQueueTapped {
    if (![SPSocialManager shared].canControlActiveRoom) {
        [self voteSkipTapped];
        return;
    }
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    if (room.queue.count == 0) {
        [SPToast showMessage:@"共享队列为空，点右上角「+ 点歌」吧"];
        return;
    }
    [SPHaptics medium];
    SPSocialRoomQueueItem *first = room.queue.firstObject;
    [[SPSocialManager shared] roomSwitchToTrack:first.track completion:^(NSError *err) {
        if (!err) {
            [[SPSocialAPIClient shared] removeQueueItem:first.itemId fromRoom:room.roomId completion:^(NSArray *q, NSError *e) {}];
        } else {
            [SPToast showMessage:err.localizedDescription];
        }
    }];
}

- (BOOL)isScrubbingRoom:(SPSocialRoom *)room {
    return [self.scrubRoomId isEqualToString:room.roomId] &&
           [self.scrubTrackId isEqualToString:room.currentTrack.identifier];
}

- (void)sliderDown {
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    self.scrubGeneration++;
    self.scrubRoomId = room.roomId;
    self.scrubTrackId = room.currentTrack.identifier;
}

- (void)clearScrub {
    self.scrubRoomId = nil;
    self.scrubTrackId = nil;
}

- (void)sliderCancelled {
    [self clearScrub];
    [self updateProgressUI];
}

- (void)sliderValueChanged {
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    NSTimeInterval dur = room.currentTrack.duration > 0 ? room.currentTrack.duration : [SPPlayerService shared].duration;
    if (dur > 0) {
        self.currentTimeLabel.text = [SPFormatter timeString:(self.progressSlider.value * dur)];
    }
}

- (void)sliderUp {
    SPSocialManager *mgr = [SPSocialManager shared];
    SPSocialRoom *room = mgr.activeRoom;
    NSTimeInterval dur = room.currentTrack.duration > 0 ? room.currentTrack.duration : [SPPlayerService shared].duration;
    if (![self isScrubbingRoom:room] || !mgr.canControlActiveRoom || dur <= 0) {
        [self sliderCancelled];
        return;
    }

    NSUInteger generation = self.scrubGeneration;
    __weak typeof(self) weakSelf = self;
    [mgr roomSeekToSeconds:(self.progressSlider.value * dur) completion:^(NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.scrubGeneration != generation) return;
        [strongSelf clearScrub];
        [strongSelf updateProgressUI];
    }];
}

- (void)pickSongTapped {
    [SPHaptics light];
    [self.view endEditing:YES];
    [SPRoomSongPickerSheet presentFromViewController:self];
}

- (void)chatInputChanged {
    NSString *trimmed = [self.chatField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL canSend = trimmed.length > 0;
    self.sendBtn.enabled = canSend;
    self.sendBtn.alpha = canSend ? 1.0 : 0.35;
}

- (void)sendChatTapped {
    NSString *text = [self.chatField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0) return;
    [SPHaptics light];
    self.chatField.text = @"";
    [self chatInputChanged];
    [[SPSocialManager shared] roomSendChatText:text completion:^(NSError *err) {
        if (err) [SPToast showMessage:err.localizedDescription];
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self sendChatTapped];
    return YES;
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.selectedTabIndex == 0) {
        return [SPSocialManager shared].activeRoomMessages.count;
    }
    return [SPSocialManager shared].activeRoom.queue.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selectedTabIndex == 0) {
        SPRoomChatCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPRoomChatCell reuseId] forIndexPath:indexPath];
        SPSocialMessage *msg = [SPSocialManager shared].activeRoomMessages[indexPath.row];
        NSString *meId = [SPAuthService shared].currentUser.userId ?: @"";
        [cell configureWithMessage:msg isMe:[msg.senderId isEqualToString:meId]];
        return cell;
    }

    SPRoomQueueCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPRoomQueueCell reuseId] forIndexPath:indexPath];
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    SPSocialRoomQueueItem *q = room.queue[indexPath.row];
    BOOL canCtrl = [SPSocialManager shared].canControlActiveRoom;
    [cell configureWithItem:q index:indexPath.row canControl:canCtrl];
    cell.onRemoveTap = ^{
        [SPHaptics light];
        [[SPSocialAPIClient shared] removeQueueItem:q.itemId fromRoom:room.roomId completion:^(NSArray *nq, NSError *e) {
            if (!e) [SPToast showMessage:@"已从共享队列移除"];
        }];
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.selectedTabIndex != 1) return;
    if (![SPSocialManager shared].canControlActiveRoom) {
        [SPToast showMessage:@"仅房主可立即切歌"];
        return;
    }
    SPSocialRoom *room = [SPSocialManager shared].activeRoom;
    SPSocialRoomQueueItem *q = room.queue[indexPath.row];
    [SPHaptics medium];
    [[SPSocialManager shared] roomSwitchToTrack:q.track completion:^(NSError *err) {
        if (!err) {
            [[SPSocialAPIClient shared] removeQueueItem:q.itemId fromRoom:room.roomId completion:^(NSArray *nq, NSError *e) {}];
        }
    }];
}

@end
