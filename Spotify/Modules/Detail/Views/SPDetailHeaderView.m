//
//  SPDetailHeaderView.m
//  Spotify
//

#import "SPDetailHeaderView.h"
#import "SPScaleButton.h"
#import "SPPlaylist.h"
#import "SPAlbum.h"
#import "SPArtist.h"
#import "SPFormatter.h"
#import "SPHaptics.h"
#import "SPToast.h"

@interface SPDetailHeaderView ()
@property (nonatomic, strong) UIView *shadowContainer;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *descLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) SPScaleButton *followButton;
@property (nonatomic, strong) SPScaleButton *likeButton;
@property (nonatomic, strong) SPScaleButton *shareButton;
@property (nonatomic, strong) SPScaleButton *moreButton;
@property (nonatomic, strong) SPScaleButton *shuffleButton;
@property (nonatomic, strong) UIView *shuffleDot;
@property (nonatomic, strong) SPScaleButton *playButton;
@property (nonatomic, assign) BOOL liked;
@property (nonatomic, assign) BOOL followed;
@property (nonatomic, assign) BOOL circularCover;
@property (nonatomic, copy, nullable) NSString *currentItemId;
@end

@implementation SPDetailHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        [self setupViews];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGRectIsEmpty(self.shadowContainer.bounds)) {
        CGFloat radius = self.circularCover ? CGRectGetWidth(self.shadowContainer.bounds) / 2.0 : 6.0;
        self.shadowContainer.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.shadowContainer.bounds
                                                                            cornerRadius:radius].CGPath;
    }
}

- (void)setupViews {
    _shadowContainer = [UIView new];
    _shadowContainer.layer.shadowColor = UIColor.blackColor.CGColor;
    _shadowContainer.layer.shadowOpacity = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight) ? 0.20 : 0.55;
    _shadowContainer.layer.shadowRadius = 18;
    _shadowContainer.layer.shadowOffset = CGSizeMake(0, 10);
    [self addSubview:_shadowContainer];

    _coverView = [UIImageView new];
    _coverView.contentMode = UIViewContentModeScaleAspectFill;
    _coverView.clipsToBounds = YES;
    _coverView.layer.cornerRadius = 6;
    [_shadowContainer addSubview:_coverView];

    _titleLabel = [UILabel new];
    _titleLabel.font = [SPTheme fontOfSize:22 weight:UIFontWeightBold];
    _titleLabel.textColor = SPTheme.textPrimaryColor;
    _titleLabel.numberOfLines = 2;
    _titleLabel.lineBreakStrategy = NSLineBreakStrategyStandard;
    [self addSubview:_titleLabel];

    _descLabel = [UILabel new];
    _descLabel.font = SPTheme.captionFont;
    _descLabel.textColor = SPTheme.textSecondaryColor;
    _descLabel.numberOfLines = 2;
    _descLabel.lineBreakStrategy = NSLineBreakStrategyStandard;
    [self addSubview:_descLabel];

    _metaLabel = [UILabel new];
    _metaLabel.font = [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightMedium];
    _metaLabel.textColor = SPTheme.textSecondaryColor;
    _metaLabel.numberOfLines = 2;
    _metaLabel.lineBreakStrategy = NSLineBreakStrategyStandard;
    [self addSubview:_metaLabel];

    UIButtonConfiguration *followConfig = [UIButtonConfiguration plainButtonConfiguration];
    followConfig.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
    followConfig.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *attrs = [incoming mutableCopy];
        attrs[NSFontAttributeName] = [SPTheme fontOfSize:13 weight:UIFontWeightBold];
        return attrs;
    };
    _followButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _followButton.configuration = followConfig;
    [_followButton setTitle:NSLocalizedString(@"关注", nil) forState:UIControlStateNormal];
    _followButton.layer.cornerRadius = 16;
    _followButton.layer.cornerCurve = kCACornerCurveContinuous;
    _followButton.layer.borderWidth = 1.0;
    [_followButton addTarget:self action:@selector(followTapped) forControlEvents:UIControlEventTouchUpInside];
    _followButton.hidden = YES;

    _likeButton = [self iconButton:@"plus.circle" size:22 action:@selector(likeTapped)];
    _likeButton.accessibilityLabel = NSLocalizedString(@"收藏到音乐库", nil);
    _shareButton = [self iconButton:@"square.and.arrow.up" size:20 action:@selector(shareTapped)];
    _moreButton = [self iconButton:@"ellipsis" size:20 action:@selector(moreTapped)];
    _shuffleButton = [self iconButton:@"shuffle" size:20 action:@selector(shuffleTapped)];

    _playButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _playButton.backgroundColor = SPTheme.accentColor;
    _playButton.layer.cornerRadius = 28;
    _playButton.tintColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return (tc.userInterfaceStyle == UIUserInterfaceStyleLight) ? UIColor.whiteColor : UIColor.blackColor;
    }];
    _playButton.opticalHorizontalOffset = 2.0;
    [_playButton sp_setSymbol:@"play.fill" size:22 weight:UIImageSymbolWeightBold animated:NO];
    [_playButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *leftActions = [[UIStackView alloc] initWithArrangedSubviews:@[_followButton, _likeButton, _shareButton, _moreButton]];
    leftActions.axis = UILayoutConstraintAxisHorizontal;
    leftActions.alignment = UIStackViewAlignmentCenter;
    leftActions.spacing = 6;

    _shuffleDot = [UIView new];
    _shuffleDot.backgroundColor = SPTheme.accentColor;
    _shuffleDot.layer.cornerRadius = 2.0;
    _shuffleDot.hidden = YES;

    [self addSubview:leftActions];
    [self addSubview:_shuffleButton];
    [self addSubview:_shuffleDot];
    [self addSubview:_playButton];

    [_shadowContainer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self).offset(12);
        make.centerX.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(200, 200));
    }];
    [_coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.shadowContainer);
    }];
    [_titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.shadowContainer.mas_bottom).offset(20);
        make.left.equalTo(self).offset(SPMarginHorizontal);
        make.right.equalTo(self).offset(-SPMarginHorizontal);
    }];
    [_descLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.titleLabel.mas_bottom).offset(6);
        make.left.right.equalTo(self.titleLabel);
    }];
    [_metaLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.descLabel.mas_bottom).offset(6);
        make.left.right.equalTo(self.titleLabel);
    }];
    [_playButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.metaLabel.mas_bottom).offset(12);
        make.right.equalTo(self).offset(-SPMarginHorizontal);
        make.size.mas_equalTo(CGSizeMake(56, 56));
        make.bottom.equalTo(self).offset(-12);
    }];
    [_shuffleButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.playButton.mas_left).offset(-10);
        make.centerY.equalTo(self.playButton);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_shuffleDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.shuffleButton.mas_bottom).offset(-4);
        make.centerX.equalTo(self.shuffleButton);
        make.size.mas_equalTo(CGSizeMake(4, 4));
    }];
    [_followButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(32);
        make.width.mas_greaterThanOrEqualTo(72);
    }];
    [_likeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_shareButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [leftActions mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self).offset(SPMarginHorizontal - 4);
        make.right.lessThanOrEqualTo(self.shuffleButton.mas_left).offset(-8);
        make.centerY.equalTo(self.playButton);
    }];
    [self updateFollowState:NO animated:NO];
}

- (SPScaleButton *)iconButton:(NSString *)symbol size:(CGFloat)size action:(SEL)action {
    SPScaleButton *btn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [btn sp_setSymbol:symbol size:size weight:UIImageSymbolWeightMedium animated:NO];
    btn.tintColor = SPTheme.textSecondaryColor;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)configureWithItem:(id<SPMediaItem>)item
                   tracks:(NSArray<SPTrack *> *)tracks
                isPlaying:(BOOL)isPlaying
           shuffleEnabled:(BOOL)shuffleEnabled {
    self.currentItemId = item.identifier;
    self.titleLabel.text = item.title;
    BOOL isArtist = (item.mediaType == SPMediaTypeArtist);
    BOOL isOwnOrLikedPlaylist = ([item.identifier isEqualToString:SPLikedSongsPlaylistId] || [item.identifier hasPrefix:@"user_pl_"]);
    self.circularCover = isArtist;
    self.followButton.hidden = !isArtist;
    self.likeButton.hidden = (isArtist || isOwnOrLikedPlaylist);
    self.coverView.layer.cornerRadius = self.circularCover ? 100 : 6;
    [self setNeedsLayout];

    __weak typeof(self) weakSelf = self;
    NSString *itemId = item.identifier;
    [self.coverView sp_setCoverWithItem:item dominantColorCompletion:^(UIColor *color) {
        if (![weakSelf.currentItemId isEqualToString:itemId]) return;
        if (weakSelf.dominantColorHandler) weakSelf.dominantColorHandler(color);
    }];
    if (isArtist && item.coverURL.length == 0) {
        self.coverView.backgroundColor = SPTheme.highlightColor;
        [self.coverView sp_startCoverShimmer];
    }
    self.coverView.layer.cornerCurve = self.circularCover ? kCACornerCurveCircular : kCACornerCurveContinuous;

    NSString *desc = nil;
    NSString *owner = nil;
    BOOL isPodcast = NO;
    if ([item isKindOfClass:SPPlaylist.class]) {
        SPPlaylist *pl = (SPPlaylist *)item;
        isPodcast = pl.isPodcast;
        desc = pl.desc;
        if (pl.followerCount > 0) {
            NSString *unit = isPodcast ? NSLocalizedString(@"人订阅", nil) : NSLocalizedString(@"人收藏", nil);
            owner = [NSString stringWithFormat:@"%@ · %@ %@", pl.creatorName ?: @"Spotify", [SPFormatter countString:pl.followerCount], unit];
        } else {
            owner = pl.creatorName ?: NSLocalizedString(@"你", nil);
        }
    } else if ([item isKindOfClass:SPAlbum.class]) {
        SPAlbum *al = (SPAlbum *)item;
        if (al.releaseYear > 0) {
            owner = [NSString stringWithFormat:@"%@ · %@ · %ld", [al artistNames], al.albumType ?: NSLocalizedString(@"专辑", nil), (long)al.releaseYear];
        } else {
            owner = [NSString stringWithFormat:@"%@ · %@", [al artistNames], al.albumType ?: NSLocalizedString(@"专辑", nil)];
        }
    } else if ([item isKindOfClass:SPArtist.class]) {
        SPArtist *ar = (SPArtist *)item;
        if (ar.followerCount > 0) {
            owner = [NSString stringWithFormat:NSLocalizedString(@"%@ 位粉丝", nil), [SPFormatter countString:ar.followerCount]];
        } else {
            owner = NSLocalizedString(@"精选热门作品", nil);
        }
    } else {
        owner = NSLocalizedString(@"精选热门作品", nil);
    }

    self.descLabel.text = desc;
    self.descLabel.hidden = (desc.length == 0);

    NSTimeInterval totalDuration = 0;
    for (SPTrack *t in tracks) totalDuration += t.duration;

    if (tracks.count > 0) {
        NSString *countUnit = isPodcast ? NSLocalizedString(@"期节目", nil) : NSLocalizedString(@"首歌曲", nil);
        self.metaLabel.text = [NSString stringWithFormat:@"%@ · %lu %@ · %@",
                               owner, (unsigned long)tracks.count, countUnit, [SPFormatter totalDurationString:totalDuration]];
    } else {
        self.metaLabel.text = owner;
    }

    [self updatePlaying:isPlaying shuffleEnabled:shuffleEnabled animated:NO];
}

- (void)updatePlaying:(BOOL)isPlaying shuffleEnabled:(BOOL)shuffleEnabled animated:(BOOL)animated {
    NSString *symbol = isPlaying ? @"pause.fill" : @"play.fill";
    self.playButton.opticalHorizontalOffset = isPlaying ? 0.0 : 2.0;
    [self.playButton sp_setSymbol:symbol size:22 weight:UIImageSymbolWeightBold animated:animated];
    self.shuffleButton.tintColor = shuffleEnabled ? SPTheme.accentColor : SPTheme.textSecondaryColor;
    self.shuffleDot.hidden = !shuffleEnabled;
}

- (void)updateFollowState:(BOOL)followed animated:(BOOL)animated {
    self.followed = followed;
    UIButtonConfiguration *cfg = [self.followButton.configuration copy];
    cfg.title = followed ? NSLocalizedString(@"已关注", nil) : NSLocalizedString(@"关注", nil);
    cfg.baseForegroundColor = followed ? SPTheme.accentColor : SPTheme.textPrimaryColor;
    self.followButton.configuration = cfg;
    void (^apply)(void) = ^{
        UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
        if (followed) {
            self.followButton.backgroundColor = [SPTheme.accentColor colorWithAlphaComponent:0.16];
            self.followButton.layer.borderColor = [SPTheme.accentColor resolvedColorWithTraitCollection:tc].CGColor;
        } else {
            self.followButton.backgroundColor = UIColor.clearColor;
            self.followButton.layer.borderColor = [[SPTheme.textPrimaryColor colorWithAlphaComponent:0.32] resolvedColorWithTraitCollection:tc].CGColor;
        }
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.2 animations:apply];
    } else {
        apply();
    }
}

- (void)updateLikeState:(BOOL)liked animated:(BOOL)animated {
    self.liked = liked;
    NSString *symbol = liked ? @"checkmark.circle.fill" : @"plus.circle";
    self.likeButton.tintColor = liked ? SPTheme.accentColor : SPTheme.textSecondaryColor;
    [self.likeButton sp_setSymbol:symbol size:22 weight:UIImageSymbolWeightMedium animated:animated];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
        self.shadowContainer.layer.shadowOpacity = (tc.userInterfaceStyle == UIUserInterfaceStyleLight) ? 0.20 : 0.55;
        [self updateFollowState:self.followed animated:NO];
    }
}

#pragma mark - Actions

- (void)followTapped {
    [SPHaptics medium];
    if (self.followHandler) {
        self.followHandler();
    } else {
        [self updateFollowState:!self.followed animated:YES];
    }
}

- (void)likeTapped {
    [SPHaptics medium];
    if (self.likeHandler) {
        self.likeHandler();
    } else {
        [self updateLikeState:!self.liked animated:YES];
        [SPToast showMessage:self.liked ? NSLocalizedString(@"已添加到你的音乐库", nil) : NSLocalizedString(@"已从音乐库移除", nil)];
    }
}

- (void)shareTapped {
    [SPHaptics light];
    NSString *title = self.titleLabel.text ?: NSLocalizedString(@"Spotify 音乐", nil);
    NSString *meta = self.metaLabel.text ?: @"";
    UIPasteboard.generalPasteboard.string = meta.length > 0
        ? [NSString stringWithFormat:NSLocalizedString(@"正在 Spotify 收听「%@」(%@)", nil), title, meta]
        : [NSString stringWithFormat:NSLocalizedString(@"正在 Spotify 收听「%@」", nil), title];
    [SPToast showMessage:NSLocalizedString(@"已复制分享信息", nil)];
}

- (void)moreTapped {
    [SPHaptics light];
    if (self.moreHandler) {
        self.moreHandler();
    } else {
        [SPToast showMessage:NSLocalizedString(@"更多操作敬请期待", nil)];
    }
}

- (void)shuffleTapped {
    [SPHaptics selection];
    if (self.shuffleHandler) self.shuffleHandler();
}

- (void)playTapped {
    [SPHaptics medium];
    if (self.playHandler) self.playHandler();
}

@end
