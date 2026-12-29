//
//  SPMiniPlayerView.m
//  Spotify
//

#import "SPMiniPlayerView.h"
#import "SPScaleButton.h"
#import "SPPlayerService.h"
#import "SPLibraryStore.h"
#import "SPSocialManager.h"
#import "UIImage+SPDominantColor.h"
#import "SPPlaylist.h"
#import "SPHaptics.h"
#import "SPToast.h"

#pragma mark - Track Slot Subview

@interface SPMiniPlayerTrackSlotView : UIView
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UIView *roomBadgeView;
@property (nonatomic, strong) UIImageView *roomBadgeIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, copy, nullable) void (^pressStateHandler)(BOOL pressed);
- (void)applyRoomActive:(BOOL)active detached:(BOOL)detached isLight:(BOOL)isLight;
- (void)applySurfaceIsLight:(BOOL)isLight;
@end

@implementation SPMiniPlayerTrackSlotView

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        _coverView = [UIImageView new];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = SPRadiusXS;
        [_coverView sp_applyCoverChrome];
        [self addSubview:_coverView];

        _roomBadgeView = [UIView new];
        _roomBadgeView.layer.cornerRadius = 8.0;
        _roomBadgeView.layer.cornerCurve = kCACornerCurveCircular;
        _roomBadgeView.layer.borderWidth = 1.5;
        _roomBadgeView.layer.borderColor = SPTheme.surfaceCardDarkColor.CGColor;
        _roomBadgeView.userInteractionEnabled = NO;
        _roomBadgeView.hidden = YES;
        [self addSubview:_roomBadgeView];

        _roomBadgeIcon = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"headphones" size:9 weight:UIImageSymbolWeightBold]];
        _roomBadgeIcon.tintColor = SPTheme.canvasDarkColor;
        _roomBadgeIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_roomBadgeView addSubview:_roomBadgeIcon];

        _titleLabel = [UILabel new];
        _titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
        _titleLabel.textColor = UIColor.whiteColor;

        _artistLabel = [UILabel new];
        _artistLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        _artistLabel.textColor = [UIColor colorWithWhite:1 alpha:0.72];

        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _artistLabel]];
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.spacing = 1;
        [self addSubview:textStack];

        [_coverView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self).offset(8);
            make.centerY.equalTo(self).offset(-1);
            make.size.mas_equalTo(CGSizeMake(40, 40));
        }];
        [_roomBadgeView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.coverView).offset(3);
            make.bottom.equalTo(self.coverView).offset(2);
            make.size.mas_equalTo(CGSizeMake(16, 16));
        }];
        [_roomBadgeIcon mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(self.roomBadgeView);
            make.size.mas_equalTo(CGSizeMake(10, 10));
        }];
        [textStack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.coverView.mas_right).offset(10);
            make.right.equalTo(self).offset(-4);
            make.centerY.equalTo(self.coverView);
        }];
    }
    return self;
}

- (void)applyRoomActive:(BOOL)active detached:(BOOL)detached isLight:(BOOL)isLight {
    self.roomBadgeView.hidden = !active;
    UITraitCollection *tc = [UITraitCollection traitCollectionWithUserInterfaceStyle:(isLight ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark)];
    if (active) {
        UIColor *ring = [(detached ? SPTheme.socialAmberColor : SPTheme.socialBlueColor) resolvedColorWithTraitCollection:tc];
        self.roomBadgeView.backgroundColor = ring;
        self.roomBadgeView.layer.borderColor = (isLight ? UIColor.whiteColor : SPTheme.surfaceCardDarkColor).CGColor;
        self.roomBadgeIcon.tintColor = isLight ? UIColor.whiteColor : SPTheme.canvasDarkColor;
        self.coverView.layer.borderWidth = 1.5;
        self.coverView.layer.borderColor = ring.CGColor;
    } else {
        [self.coverView sp_applyCoverChrome];
    }
}

- (void)applySurfaceIsLight:(BOOL)isLight {
    self.titleLabel.textColor = isLight ? SPTheme.onLightSurfaceColor : UIColor.whiteColor;
    self.artistLabel.textColor = isLight ? SPTheme.mutedOnLightSurfaceColor : [UIColor colorWithWhite:1 alpha:0.72];
}

- (void)layoutSubviews {
    [UIView performWithoutAnimation:^{
        [super layoutSubviews];
    }];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (self.pressStateHandler) self.pressStateHandler(YES);
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    if (self.pressStateHandler) self.pressStateHandler(NO);
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    if (self.pressStateHandler) self.pressStateHandler(NO);
}

@end

#pragma mark - SPMiniPlayerView

@interface SPMiniPlayerView () <SPPlayerObserver, UIScrollViewDelegate>
@property (nonatomic, strong) UIView *backgroundView;
@property (nonatomic, strong) UIScrollView *trackPagerScrollView;
@property (nonatomic, strong) SPMiniPlayerTrackSlotView *prevSlot;
@property (nonatomic, strong) SPMiniPlayerTrackSlotView *centerSlot;
@property (nonatomic, strong) SPMiniPlayerTrackSlotView *nextSlot;
@property (nonatomic, strong) SPScaleButton *roomHotspotButton;
@property (nonatomic, strong) SPScaleButton *likeButton;
@property (nonatomic, strong) SPScaleButton *playButton;
@property (nonatomic, strong) UIActivityIndicatorView *loadingIndicator;
@property (nonatomic, strong) UIView *progressTrack;
@property (nonatomic, strong) UIView *bufferFill;
@property (nonatomic, strong) UIView *progressFill;
@property (nonatomic, assign) CGFloat currentProgress;
@property (nonatomic, assign) CGFloat currentBufferProgress;

@property (nonatomic, strong, nullable) UIColor *prevDominantColor;
@property (nonatomic, strong, nullable) UIColor *centerDominantColor;
@property (nonatomic, strong, nullable) UIColor *nextDominantColor;
@property (nonatomic, strong, nullable) UIColor *prevTintedColor;
@property (nonatomic, strong, nullable) UIColor *centerTintedColor;
@property (nonatomic, strong, nullable) UIColor *nextTintedColor;
@property (nonatomic, copy, nullable) NSString *renderedTrackId;
@property (nonatomic, copy, nullable) NSString *dragStartTrackId;
@property (nonatomic, assign) BOOL didInitialStateRender;
@property (nonatomic, assign) BOOL ignoreScrollEvents;
@property (nonatomic, assign) BOOL userInitiatedDrag;
@property (nonatomic, assign) CGFloat lastPagerWidth;
@property (nonatomic, assign) CGFloat lastPagerHeight;
@property (nonatomic, assign) BOOL lastHasAdjacent;
@end

@implementation SPMiniPlayerView

- (UIImageView *)coverView {
    return self.centerSlot.coverView;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        [self setupViews];
        [[SPPlayerService shared] addObserver:self];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleThemeDidChange)
                                                     name:SPThemeDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadLikeAppearance)
                                                     name:SPLibraryDidUpdateNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadRoomAppearance)
                                                     name:SPSocialRoomDidUpdateNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadRoomAppearance)
                                                     name:SPSocialStateDidUpdateNotification
                                                   object:nil];
        [self reloadTrackSlots];
        [self reloadState];
        [self reloadLikeAppearance];
        [self reloadRoomAppearance];
        self.didInitialStateRender = YES;

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap)];
        [self.trackPagerScrollView addGestureRecognizer:tap];

        UISwipeGestureRecognizer *swipeUp = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeUp)];
        swipeUp.direction = UISwipeGestureRecognizerDirectionUp;
        [self addGestureRecognizer:swipeUp];
    }
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window != nil) {
        [self updateElevationAppearance];
    }
}

- (void)layoutSubviews {
    [UIView performWithoutAnimation:^{
        [super layoutSubviews];
        [self.backgroundView layoutIfNeeded];
        if (!CGRectIsEmpty(self.bounds)) {
            self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:SPRadiusMD].CGPath;
        }
        [self layoutProgressFrames];
        [self layoutTrackPagerIfNeededForce:NO];
    }];
}

- (void)layoutTrackPagerIfNeededForce:(BOOL)force {
    CGFloat w = CGRectGetWidth(self.trackPagerScrollView.bounds);
    CGFloat h = CGRectGetHeight(self.trackPagerScrollView.bounds);
    if (w <= 0 || h <= 0) return;

    SPPlayerService *player = [SPPlayerService shared];
    BOOL hasAdjacent = (player.previousTrack != nil || player.nextTrack != nil);
    if (!force && fabs(w - self.lastPagerWidth) < 0.5 && fabs(h - self.lastPagerHeight) < 0.5 && hasAdjacent == self.lastHasAdjacent) {
        return;
    }

    self.lastPagerWidth = w;
    self.lastPagerHeight = h;
    self.lastHasAdjacent = hasAdjacent;
    self.ignoreScrollEvents = YES;

    [UIView performWithoutAnimation:^{
        if (hasAdjacent) {
            self.prevSlot.hidden = NO;
            self.nextSlot.hidden = NO;
            self.prevSlot.frame = CGRectMake(0, 0, w, h);
            self.centerSlot.frame = CGRectMake(w, 0, w, h);
            self.nextSlot.frame = CGRectMake(w * 2.0, 0, w, h);
            self.trackPagerScrollView.contentSize = CGSizeMake(w * 3.0, h);
            self.trackPagerScrollView.scrollEnabled = YES;
            if (!(self.trackPagerScrollView.isDragging || self.trackPagerScrollView.isDecelerating)) {
                [self.trackPagerScrollView setContentOffset:CGPointMake(w, 0) animated:NO];
            }
        } else {
            self.prevSlot.hidden = YES;
            self.nextSlot.hidden = YES;
            self.centerSlot.frame = CGRectMake(0, 0, w, h);
            self.trackPagerScrollView.contentSize = CGSizeMake(w, h);
            self.trackPagerScrollView.scrollEnabled = NO;
            [self.trackPagerScrollView setContentOffset:CGPointZero animated:NO];
        }
        [self.prevSlot layoutIfNeeded];
        [self.centerSlot layoutIfNeeded];
        [self.nextSlot layoutIfNeeded];
    }];
    self.ignoreScrollEvents = NO;
}

- (void)layoutProgressFrames {
    CGFloat w = CGRectGetWidth(self.progressTrack.bounds);
    CGFloat h = CGRectGetHeight(self.progressTrack.bounds);
    if (w <= 0) return;
    [UIView performWithoutAnimation:^{
        self.bufferFill.frame = CGRectMake(0, 0, w * self.currentBufferProgress, h);
        self.progressFill.frame = CGRectMake(0, 0, w * self.currentProgress, h);
    }];
}

- (void)setupViews {
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.35;
    self.layer.shadowRadius = 10;
    self.layer.shadowOffset = CGSizeMake(0, 4);

    _backgroundView = [UIView new];
    _backgroundView.backgroundColor = SPTheme.surfaceCardDarkColor;
    _backgroundView.layer.cornerRadius = SPRadiusMD;
    _backgroundView.layer.cornerCurve = kCACornerCurveContinuous;
    _backgroundView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _backgroundView.clipsToBounds = YES;
    [self addSubview:_backgroundView];
    [self updateElevationAppearance];

    _trackPagerScrollView = [UIScrollView new];
    _trackPagerScrollView.pagingEnabled = YES;
    _trackPagerScrollView.showsHorizontalScrollIndicator = NO;
    _trackPagerScrollView.showsVerticalScrollIndicator = NO;
    _trackPagerScrollView.bounces = YES;
    _trackPagerScrollView.directionalLockEnabled = YES;
    _trackPagerScrollView.clipsToBounds = YES;
    _trackPagerScrollView.delegate = self;
    [_backgroundView addSubview:_trackPagerScrollView];

    _prevSlot = [SPMiniPlayerTrackSlotView new];
    _centerSlot = [SPMiniPlayerTrackSlotView new];
    _nextSlot = [SPMiniPlayerTrackSlotView new];
    __weak typeof(self) weakSelf = self;
    void (^onSlotPress)(BOOL) = ^(BOOL pressed) {
        [weakSelf setMiniBarPressed:pressed];
    };
    _prevSlot.pressStateHandler = onSlotPress;
    _centerSlot.pressStateHandler = onSlotPress;
    _nextSlot.pressStateHandler = onSlotPress;
    [_trackPagerScrollView addSubview:_prevSlot];
    [_trackPagerScrollView addSubview:_centerSlot];
    [_trackPagerScrollView addSubview:_nextSlot];

    // 一起听房间快捷入口热区（≥ 52x56pt 覆盖左侧封面+耳机徽标，点击直达房间；点其他区域始终打开播放页）
    _roomHotspotButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _roomHotspotButton.backgroundColor = UIColor.clearColor;
    _roomHotspotButton.accessibilityLabel = NSLocalizedString(@"进入一起听房间", nil);
    _roomHotspotButton.hidden = YES;
    [_roomHotspotButton addTarget:self action:@selector(roomHotspotTapped) forControlEvents:UIControlEventTouchUpInside];
    [_backgroundView addSubview:_roomHotspotButton];

    _likeButton = [self iconButton:@"heart" size:18 action:@selector(likeTapped)];
    _likeButton.accessibilityLabel = NSLocalizedString(@"喜欢", nil);
    _playButton = [self iconButton:@"play.fill" size:22 action:@selector(playTapped)];
    _loadingIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _loadingIndicator.color = UIColor.whiteColor;
    _loadingIndicator.hidesWhenStopped = YES;
    _loadingIndicator.userInteractionEnabled = NO;
    [_backgroundView addSubview:_likeButton];
    [_backgroundView addSubview:_playButton];
    [_playButton addSubview:_loadingIndicator];

    _progressTrack = [UIView new];
    _progressTrack.backgroundColor = [UIColor colorWithWhite:1 alpha:0.18];
    _progressTrack.layer.cornerRadius = 1;
    _progressTrack.clipsToBounds = YES;
    [_backgroundView addSubview:_progressTrack];

    _bufferFill = [UIView new];
    _bufferFill.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
    [_progressTrack addSubview:_bufferFill];

    _progressFill = [UIView new];
    _progressFill.backgroundColor = UIColor.whiteColor;
    [_progressTrack addSubview:_progressFill];

    [_backgroundView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self);
    }];
    [_playButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.backgroundView).offset(-4);
        make.centerY.equalTo(self.backgroundView).offset(-1);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_loadingIndicator mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.playButton);
    }];
    [_likeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.playButton.mas_left);
        make.centerY.equalTo(self.playButton);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_trackPagerScrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.bottom.equalTo(self.backgroundView);
        make.right.equalTo(self.likeButton.mas_left).offset(-4);
    }];
    [_roomHotspotButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.top.bottom.equalTo(self.backgroundView);
        make.width.mas_equalTo(56);
    }];
    [_progressTrack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.backgroundView).offset(16);
        make.right.equalTo(self.backgroundView).offset(-16);
        make.bottom.equalTo(self.backgroundView);
        make.height.mas_equalTo(2);
    }];
}

- (SPScaleButton *)iconButton:(NSString *)symbol size:(CGFloat)size action:(SEL)action {
    SPScaleButton *button = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [button sp_setSymbol:symbol size:size weight:UIImageSymbolWeightRegular animated:NO];
    button.tintColor = UIColor.whiteColor;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

#pragma mark - Reload Slots

+ (UIImage *)emptyPlaceholderCoverImage {
    static UIImage *placeholder;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize size = CGSizeMake(120, 120);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        placeholder = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [SPTheme.playerDefaultThemeColor setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:SPRadiusMD] fill];
            UIImage *note = [[SPTheme symbol:@"music.note" size:44 weight:UIImageSymbolWeightMedium]
                             imageWithTintColor:[UIColor colorWithWhite:1.0 alpha:0.55]
                             renderingMode:UIImageRenderingModeAlwaysOriginal];
            CGRect r = CGRectMake((size.width - note.size.width) * 0.5,
                                  (size.height - note.size.height) * 0.5,
                                  note.size.width,
                                  note.size.height);
            [note drawInRect:r];
        }];
    });
    return placeholder;
}

- (BOOL)isLightSurface {
    return ([SPTheme resolvedTraitCollectionForView:self].userInterfaceStyle == UIUserInterfaceStyleLight);
}

- (UIColor *)surfaceColorFromDominant:(nullable UIColor *)dominant isLight:(BOOL)isLight {
    if (isLight) {
        if (!dominant) return UIColor.whiteColor;
        CGFloat r = 0, g = 0, b = 0, a = 1;
        if ([dominant getRed:&r green:&g blue:&b alpha:&a]) {
            // 浅色模式：86% 纯白 + 14% 封面主色混合，告别沉重黑底块
            return [UIColor colorWithRed:(0.86 + 0.14 * r)
                                   green:(0.86 + 0.14 * g)
                                    blue:(0.86 + 0.14 * b)
                                   alpha:1.0];
        }
        return UIColor.whiteColor;
    }
    return dominant ? [dominant sp_darkenedBy:0.25] : SPTheme.surfaceCardDarkColor;
}

- (UIColor *)tintedBackgroundForTrack:(nullable SPTrack *)track dominantColor:(nullable UIColor *)dominant {
    BOOL isLight = [self isLightSurface];
    UIColor *base = dominant;
    if (!base && track.coverURL.length > 0) {
        base = [UIImage sp_cachedDominantColorForKey:track.coverURL];
    }
    if (!base && track.themeColor) {
        base = [track.themeColor sp_clampedForDarkBackground];
    }
    return [self surfaceColorFromDominant:base isLight:isLight];
}

- (void)configureSlot:(SPMiniPlayerTrackSlotView *)slot
            withTrack:(nullable SPTrack *)track
             slotType:(NSInteger)slotType {
    if (!track) {
        [UIView performWithoutAnimation:^{
            if (slotType == 1) {
                slot.titleLabel.text = NSLocalizedString(@"未在播放", nil);
                slot.artistLabel.text = NSLocalizedString(@"选一首歌开始播放", nil);
                [slot.coverView sd_cancelCurrentImageLoad];
                slot.coverView.image = [SPMiniPlayerView emptyPlaceholderCoverImage];
                self.centerDominantColor = nil;
                self.centerTintedColor = [self surfaceColorFromDominant:nil isLight:[self isLightSurface]];
            } else {
                slot.titleLabel.text = @"";
                slot.artistLabel.text = @"";
                [slot.coverView sd_cancelCurrentImageLoad];
                slot.coverView.image = nil;
                if (slotType == 0) self.prevTintedColor = nil;
                else if (slotType == 2) self.nextTintedColor = nil;
            }
            [slot setNeedsLayout];
            [slot layoutIfNeeded];
        }];
        return;
    }
    [UIView performWithoutAnimation:^{
        slot.titleLabel.text = track.name ?: @"";
        slot.artistLabel.text = track.artistNames;
        [slot setNeedsLayout];
        [slot layoutIfNeeded];
    }];

    UIColor *initial = [self tintedBackgroundForTrack:track dominantColor:nil];
    if (slotType == 0) self.prevTintedColor = initial;
    else if (slotType == 1) self.centerTintedColor = initial;
    else self.nextTintedColor = initial;

    __weak typeof(self) weakSelf = self;
    NSString *trackId = track.identifier;
    [slot.coverView sp_setCoverWithItem:track dominantColorCompletion:^(UIColor *color) {
        if (!weakSelf) return;
        UIColor *tinted = [weakSelf surfaceColorFromDominant:color isLight:[weakSelf isLightSurface]];
        SPPlayerService *player = [SPPlayerService shared];
        if (slotType == 0 && [player.previousTrack.identifier isEqualToString:trackId]) {
            weakSelf.prevDominantColor = color;
            weakSelf.prevTintedColor = tinted;
        } else if (slotType == 1 && [player.currentTrack.identifier isEqualToString:trackId]) {
            weakSelf.centerDominantColor = color;
            weakSelf.centerTintedColor = tinted;
            if (!weakSelf.trackPagerScrollView.isDragging && !weakSelf.trackPagerScrollView.isDecelerating
                && ![weakSelf.backgroundView.backgroundColor isEqual:tinted]) {
                BOOL canAnimateBg = (weakSelf.window != nil) && !weakSelf.hidden && (weakSelf.alpha > 0.01);
                if (canAnimateBg) {
                    [UIView animateWithDuration:0.28 animations:^{
                        weakSelf.backgroundView.backgroundColor = tinted;
                    }];
                } else {
                    weakSelf.backgroundView.backgroundColor = tinted;
                }
            }
        } else if (slotType == 2 && [player.nextTrack.identifier isEqualToString:trackId]) {
            weakSelf.nextDominantColor = color;
            weakSelf.nextTintedColor = tinted;
        }
    }];
}

- (void)reloadTrackSlots {
    SPPlayerService *player = [SPPlayerService shared];
    SPTrack *track = player.currentTrack;

    BOOL alreadyDisplayingCenter = (track.identifier.length > 0 &&
                                    [self.renderedTrackId isEqualToString:track.identifier] &&
                                    self.centerSlot.coverView.image != nil);
    self.renderedTrackId = track.identifier;

    // 先在无动画块中确保容器与三槽位具有真实非零宽高，再填充文案并布局槽位内部子视图，杜绝首次进入时子控件从 (0,0) 漂移
    [UIView performWithoutAnimation:^{
        [self layoutIfNeeded];
        [self.backgroundView layoutIfNeeded];
        [self layoutTrackPagerIfNeededForce:YES];
    }];

    if (!alreadyDisplayingCenter) {
        [self configureSlot:self.centerSlot withTrack:track slotType:1];
        UIColor *fallbackBg = [self surfaceColorFromDominant:nil isLight:[self isLightSurface]];
        UIColor *targetBg = track ? (self.centerTintedColor ?: fallbackBg) : fallbackBg;
        if (![self.backgroundView.backgroundColor isEqual:targetBg]) {
            BOOL canAnimateBg = (self.window != nil) && !self.hidden && (self.alpha > 0.01);
            if (canAnimateBg) {
                [UIView animateWithDuration:SPMotionStandard animations:^{
                    self.backgroundView.backgroundColor = targetBg;
                }];
            } else {
                self.backgroundView.backgroundColor = targetBg;
            }
        }
    }

    if (!track) {
        self.currentProgress = 0.0;
        self.currentBufferProgress = 0.0;
        [self layoutProgressFrames];
    }

    [self configureSlot:self.prevSlot withTrack:player.previousTrack slotType:0];
    [self configureSlot:self.nextSlot withTrack:player.nextTrack slotType:2];
    [self layoutTrackPagerIfNeededForce:YES];
    [self reloadState];
    [self reloadLikeAppearance];
    [self reloadRoomAppearance];
}

- (void)reloadAdjacentSlotsOnly {
    SPPlayerService *player = [SPPlayerService shared];
    [UIView performWithoutAnimation:^{
        [self layoutIfNeeded];
        [self.backgroundView layoutIfNeeded];
        [self layoutTrackPagerIfNeededForce:YES];
    }];
    [self configureSlot:self.prevSlot withTrack:player.previousTrack slotType:0];
    [self configureSlot:self.nextSlot withTrack:player.nextTrack slotType:2];
    [self layoutTrackPagerIfNeededForce:YES];
}

- (void)handleThemeDidChange {
    BOOL isLight = [self isLightSurface];
    self.prevTintedColor = [self surfaceColorFromDominant:self.prevDominantColor isLight:isLight];
    self.centerTintedColor = [self surfaceColorFromDominant:self.centerDominantColor isLight:isLight];
    self.nextTintedColor = [self surfaceColorFromDominant:self.nextDominantColor isLight:isLight];
    self.backgroundView.backgroundColor = self.centerTintedColor;
    [self updateElevationAppearance];
    [self reloadLikeAppearance];
    [self reloadRoomAppearance];
}

- (void)updateElevationAppearance {
    BOOL isLight = [self isLightSurface];
    UITraitCollection *tc = [UITraitCollection traitCollectionWithUserInterfaceStyle:(isLight ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark)];
    self.layer.shadowOpacity = isLight ? 0.14 : 0.38;
    self.playButton.tintColor = isLight ? SPTheme.onLightSurfaceColor : UIColor.whiteColor;
    self.loadingIndicator.color = isLight ? SPTheme.onLightSurfaceColor : UIColor.whiteColor;
    self.progressTrack.backgroundColor = isLight ? [UIColor colorWithWhite:0.0 alpha:0.10] : [UIColor colorWithWhite:1.0 alpha:0.18];
    self.bufferFill.backgroundColor = isLight ? [UIColor colorWithWhite:0.0 alpha:0.22] : [UIColor colorWithWhite:1.0 alpha:0.35];
    self.progressFill.backgroundColor = isLight ? SPTheme.onLightSurfaceColor : UIColor.whiteColor;
    [self.prevSlot applySurfaceIsLight:isLight];
    [self.centerSlot applySurfaceIsLight:isLight];
    [self.nextSlot applySurfaceIsLight:isLight];

    SPSocialManager *mgr = [SPSocialManager shared];
    if (mgr.activeRoom) {
        UIColor *ring = [(mgr.roomLocallyDetached ? SPTheme.socialAmberColor : SPTheme.socialBlueColor) resolvedColorWithTraitCollection:tc];
        self.backgroundView.layer.borderWidth = 1.0;
        self.backgroundView.layer.borderColor = [ring colorWithAlphaComponent:(isLight ? 0.42 : 0.46)].CGColor;
    } else {
        self.backgroundView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.backgroundView.layer.borderColor = isLight
            ? [UIColor colorWithWhite:0.0 alpha:0.09].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;
    }
}

- (void)reloadRoomAppearance {
    BOOL isLight = [self isLightSurface];
    UITraitCollection *tc = [UITraitCollection traitCollectionWithUserInterfaceStyle:(isLight ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark)];
    SPSocialManager *mgr = [SPSocialManager shared];
    SPSocialRoom *room = mgr.activeRoom;
    BOOL inRoom = (room != nil);
    BOOL detached = mgr.roomLocallyDetached;
    self.roomHotspotButton.hidden = !inRoom;
    [self.centerSlot applyRoomActive:inRoom detached:detached isLight:isLight];
    [self updateElevationAppearance];

    SPTrack *track = [SPPlayerService shared].currentTrack;
    if (inRoom) {
        NSUInteger count = MAX((NSUInteger)1, room.members.count);
        if (!track) {
            self.centerSlot.titleLabel.text = room.name ?: NSLocalizedString(@"一起听房间", nil);
        }
        if (detached) {
            self.centerSlot.artistLabel.text = [NSString stringWithFormat:NSLocalizedString(@"已暂离同步 · %@ · 点封面返回", nil), room.name ?: NSLocalizedString(@"一起听", nil)];
            self.centerSlot.artistLabel.textColor = [SPTheme.socialAmberColor resolvedColorWithTraitCollection:tc];
        } else {
            self.centerSlot.artistLabel.text = [NSString stringWithFormat:NSLocalizedString(@"一起听 · %@ · %lu 人", nil), room.name ?: NSLocalizedString(@"房间", nil), (unsigned long)count];
            self.centerSlot.artistLabel.textColor = [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc];
        }
        self.centerSlot.artistLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
    } else {
        self.centerSlot.artistLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        self.centerSlot.artistLabel.textColor = isLight ? SPTheme.mutedOnLightSurfaceColor : [UIColor colorWithWhite:1 alpha:0.72];
        if (track) {
            self.centerSlot.artistLabel.text = track.artistNames;
        } else {
            self.centerSlot.titleLabel.text = NSLocalizedString(@"未在播放", nil);
            self.centerSlot.artistLabel.text = NSLocalizedString(@"选一首歌开始播放", nil);
        }
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self handleThemeDidChange];
    }
}

- (void)reloadState {
    SPPlayerService *player = [SPPlayerService shared];
    SPPlaybackState state = player.state;
    BOOL hasTrack = (player.currentTrack != nil);
    self.progressTrack.hidden = !hasTrack;
    if (hasTrack && state == SPPlaybackStateLoading) {
        self.playButton.alpha = 1.0;
        [self.playButton setImage:nil forState:UIControlStateNormal];
        [self.loadingIndicator startAnimating];
    } else {
        [self.loadingIndicator stopAnimating];
        BOOL playing = (hasTrack && state == SPPlaybackStatePlaying);
        self.playButton.alpha = hasTrack ? 1.0 : 0.48;
        self.playButton.opticalHorizontalOffset = playing ? 0.0 : 1.5;
        BOOL shouldAnimate = self.didInitialStateRender && (self.window != nil) && !self.hidden && CGRectGetWidth(self.playButton.bounds) > 0;
        [self.playButton sp_setSymbol:playing ? @"pause.fill" : @"play.fill"
                                 size:22
                               weight:UIImageSymbolWeightRegular
                             animated:shouldAnimate];
    }
}

- (void)reloadProgress {
    SPPlayerService *player = [SPPlayerService shared];
    CGFloat dur = player.duration;
    self.currentProgress = dur > 0 ? MIN(MAX(player.currentTime / dur, 0.0), 1.0) : 0.0;
    self.currentBufferProgress = dur > 0 ? MIN(MAX(player.bufferedTime / dur, 0.0), 1.0) : 0.0;
    [self layoutProgressFrames];
}

#pragma mark - UIScrollViewDelegate (Interactive Track Peek)

- (void)setMiniBarPressed:(BOOL)pressed {
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:SPMotionQuick
                          delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                     animations:^{
        self.backgroundView.alpha = pressed ? 0.92 : 1.0;
        if (!reduceMotion) {
            self.backgroundView.transform = pressed ? CGAffineTransformMakeScale(0.985, 0.985) : CGAffineTransformIdentity;
        }
    } completion:nil];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [self setMiniBarPressed:NO];
    self.userInitiatedDrag = YES;
    self.dragStartTrackId = [SPPlayerService shared].currentTrack.identifier;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (self.ignoreScrollEvents || !self.lastHasAdjacent || self.lastPagerWidth <= 0) return;
    if (!(scrollView.isDragging || scrollView.isDecelerating)) return;

    CGFloat delta = (scrollView.contentOffset.x - self.lastPagerWidth) / self.lastPagerWidth;
    UIColor *baseColor = self.centerTintedColor ?: [self surfaceColorFromDominant:nil isLight:[self isLightSurface]];
    if (delta > 0 && self.nextTintedColor) {
        self.backgroundView.backgroundColor = [baseColor sp_interpolatedToColor:self.nextTintedColor fraction:delta];
    } else if (delta < 0 && self.prevTintedColor) {
        self.backgroundView.backgroundColor = [baseColor sp_interpolatedToColor:self.prevTintedColor fraction:-delta];
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    [self finalizeTrackPagerSettle:scrollView];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate) {
        [self finalizeTrackPagerSettle:scrollView];
    }
}

- (void)finalizeTrackPagerSettle:(UIScrollView *)scrollView {
    BOOL wasUserDrag = self.userInitiatedDrag;
    self.userInitiatedDrag = NO;
    if (!wasUserDrag || !self.lastHasAdjacent || self.lastPagerWidth <= 0) return;
    NSInteger page = (NSInteger)llround(scrollView.contentOffset.x / self.lastPagerWidth);

    if (page == 1) {
        UIColor *restored = self.centerTintedColor ?: [self surfaceColorFromDominant:nil isLight:[self isLightSurface]];
        if (![self.backgroundView.backgroundColor isEqual:restored]) {
            [UIView animateWithDuration:SPMotionStandard animations:^{
                self.backgroundView.backgroundColor = restored;
            }];
        }
        return;
    }

    SPPlayerService *player = [SPPlayerService shared];
    NSString *currentId = player.currentTrack.identifier;
    if (self.dragStartTrackId.length > 0 && currentId.length > 0 && ![self.dragStartTrackId isEqualToString:currentId]) {
        self.dragStartTrackId = nil;
        self.ignoreScrollEvents = YES;
        [scrollView setContentOffset:CGPointMake(self.lastPagerWidth, 0) animated:YES];
        self.ignoreScrollEvents = NO;
        UIColor *restored = self.centerTintedColor ?: [self surfaceColorFromDominant:nil isLight:[self isLightSurface]];
        self.backgroundView.backgroundColor = restored;
        return;
    }
    self.dragStartTrackId = nil;

    BOOL isNext = (page >= 2);
    SPTrack *targetTrack = isNext ? player.nextTrack : player.previousTrack;
    if (!targetTrack) {
        self.ignoreScrollEvents = YES;
        [scrollView setContentOffset:CGPointMake(self.lastPagerWidth, 0) animated:YES];
        self.ignoreScrollEvents = NO;
        return;
    }

    // 在归位瞬间把目标槽位画面接力到 centerSlot，彻底消除闪动
    SPMiniPlayerTrackSlotView *sourceSlot = isNext ? self.nextSlot : self.prevSlot;
    UIColor *targetColor = isNext ? self.nextTintedColor : self.prevTintedColor;
    self.renderedTrackId = targetTrack.identifier;
    self.centerSlot.coverView.image = sourceSlot.coverView.image;
    [self.centerSlot.coverView sp_syncCurrentURLString:targetTrack.coverURL];
    self.centerSlot.titleLabel.text = sourceSlot.titleLabel.text;
    self.centerSlot.artistLabel.text = sourceSlot.artistLabel.text;
    if (targetColor) {
        self.centerTintedColor = targetColor;
        self.backgroundView.backgroundColor = targetColor;
    }

    self.ignoreScrollEvents = YES;
    [scrollView setContentOffset:CGPointMake(self.lastPagerWidth, 0) animated:NO];
    self.ignoreScrollEvents = NO;

    BOOL shouldAutoPlay = player.isPlaying;
    [SPHaptics selection];
    if (isNext) {
        [player switchToNextTrackAutoPlay:shouldAutoPlay];
    } else {
        [player switchToPreviousTrackAutoPlay:shouldAutoPlay];
    }
}

#pragma mark - SPPlayerObserver

- (void)playerDidChangeTrack:(SPPlayerService *)player {
    [self reloadTrackSlots];
    [self reloadProgress];
}

- (void)playerDidChangeQueue:(SPPlayerService *)player {
    [self reloadAdjacentSlotsOnly];
}

- (void)playerDidChangeMode:(SPPlayerService *)player {
    [self reloadAdjacentSlotsOnly];
}

- (void)playerDidChangeState:(SPPlayerService *)player {
    [self reloadState];
}

- (void)playerDidUpdateProgress:(SPPlayerService *)player {
    [self reloadProgress];
}

#pragma mark - Actions

- (void)handleTap {
    if (self.lastHasAdjacent && self.lastPagerWidth > 0 &&
        fabs(self.trackPagerScrollView.contentOffset.x - self.lastPagerWidth) > 2.0) {
        self.ignoreScrollEvents = YES;
        [self.trackPagerScrollView setContentOffset:CGPointMake(self.lastPagerWidth, 0) animated:NO];
        self.ignoreScrollEvents = NO;
        if (self.centerTintedColor) {
            self.backgroundView.backgroundColor = self.centerTintedColor;
        }
    }
    [SPHaptics light];
    if (self.tapHandler) self.tapHandler();
}
- (void)handleSwipeUp {
    [SPHaptics medium];
    if (self.swipeUpHandler) {
        self.swipeUpHandler();
    } else if (self.tapHandler) {
        self.tapHandler();
    }
}
- (void)roomHotspotTapped {
    [SPHaptics light];
    if (self.roomBadgeTapHandler) {
        self.roomBadgeTapHandler();
    }
}

- (void)playTapped {
    if (![SPPlayerService shared].currentTrack) {
        [self handleTap];
        return;
    }
    [SPHaptics medium];
    [[SPPlayerService shared] togglePlayPause];
}

- (void)reloadLikeAppearance {
    SPTrack *track = [SPPlayerService shared].currentTrack;
    BOOL hasTrack = (track != nil);
    BOOL liked = hasTrack && [[SPLibraryStore shared] isTrackLiked:track.identifier];
    self.likeButton.alpha = hasTrack ? 1.0 : 0.35;
    self.likeButton.enabled = hasTrack;
    BOOL shouldAnimate = self.didInitialStateRender && (self.window != nil) && !self.hidden;
    [self.likeButton sp_setSymbol:(liked ? @"heart.fill" : @"heart")
                             size:18
                           weight:UIImageSymbolWeightMedium
                         animated:shouldAnimate];
    BOOL isLight = [self isLightSurface];
    self.likeButton.tintColor = liked
        ? SPTheme.accentColor
        : (isLight ? [SPTheme.onLightSurfaceColor colorWithAlphaComponent:0.72] : [UIColor colorWithWhite:1 alpha:0.84]);
    self.likeButton.accessibilityLabel = liked ? NSLocalizedString(@"已喜欢", nil) : NSLocalizedString(@"喜欢", nil);
}

- (void)likeTapped {
    SPTrack *track = [SPPlayerService shared].currentTrack;
    if (!track) return;
    [SPHaptics light];
    BOOL nowLiked = [[SPLibraryStore shared] toggleLikeTrack:track];
    [self reloadLikeAppearance];
    [SPToast showMessage:nowLiked ? NSLocalizedString(@"已添加到「已点赞的歌曲」", nil) : NSLocalizedString(@"已取消喜欢", nil)];
}

@end
