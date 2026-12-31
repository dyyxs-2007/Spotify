//
//  SPHomeViewController.m
//  Spotify
//

#import "SPHomeViewController.h"
#import "SPHomeShortcutCell.h"
#import "SPHomeSectionHeaderView.h"
#import "SPMediaCells.h"
#import "SPGradientView.h"
#import "SPSkeletonView.h"
#import "SPUserAvatarButton.h"
#import "SPScaleButton.h"
#import "SPDetailViewController.h"
#import "SPListeningStatsViewController.h"
#import "SPMoodRoamViewController.h"
#import "SPSettingsViewController.h"
#import "SPMusicRepository.h"
#import "SPPlayerService.h"
#import "SPAudioCacheManager.h"
#import "SPRootViewController.h"
#import "UIImage+SPDominantColor.h"
#import "SPPlaylist.h"
#import "SPAlbum.h"
#import "SPFormatter.h"
#import "SPHaptics.h"
#import "SPToast.h"

static NSString * const SPHomeGlobalFooterKind = @"SPHomeGlobalFooter";
static const CGFloat SPHomeRefreshTriggerHeight = 56.0;

@interface SPHomeRefreshHeaderView : UIView
@property (nonatomic, strong) UIView *offsetWrapper;
@property (nonatomic, strong) UIView *spinnerContainer;
@property (nonatomic, strong) CAShapeLayer *trackLayer;
@property (nonatomic, strong) CAShapeLayer *arcLayer;
@property (nonatomic, assign, getter=isSpinning) BOOL spinning;
@property (nonatomic, assign) BOOL hasVisibleProgress;
@property (nonatomic, assign) CGFloat lastPullAngle;
- (void)updatePullDistance:(CGFloat)revealed;
- (void)startSpinning;
- (void)finishSpinningAnimated:(BOOL)animated completion:(nullable void (^)(void))completion;
- (void)stopSpinning;
- (void)refreshThemeColors;
@end

@implementation SPHomeRefreshHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        self.backgroundColor = UIColor.clearColor;
        self.userInteractionEnabled = NO;
        self.clipsToBounds = NO;

        // 分离位移层与旋转缩放层，避免 transform 与 CABasicAnimation 冲突导致卡顿或跳帧
        _offsetWrapper = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
        [self addSubview:_offsetWrapper];

        _spinnerContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
        _spinnerContainer.alpha = 0.0;
        [_offsetWrapper addSubview:_spinnerContainer];

        UIBezierPath *circlePath = [UIBezierPath bezierPathWithArcCenter:CGPointMake(13, 13)
                                                                  radius:10.0
                                                              startAngle:-M_PI_2
                                                                endAngle:M_PI_2 * 3.0
                                                               clockwise:YES];
        _trackLayer = [CAShapeLayer layer];
        _trackLayer.path = circlePath.CGPath;
        _trackLayer.fillColor = UIColor.clearColor.CGColor;
        _trackLayer.lineWidth = 2.3;
        [_spinnerContainer.layer addSublayer:_trackLayer];

        _arcLayer = [CAShapeLayer layer];
        _arcLayer.path = circlePath.CGPath;
        _arcLayer.fillColor = UIColor.clearColor.CGColor;
        _arcLayer.lineWidth = 2.3;
        _arcLayer.lineCap = kCALineCapRound;
        _arcLayer.strokeStart = 0.0;
        _arcLayer.strokeEnd = 0.0;
        [_spinnerContainer.layer addSublayer:_arcLayer];

        [self refreshThemeColors];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    // 仅在固定外框宽度变化时更新中点，滚动期间绝不触发 layoutSubviews
    CGPoint center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    if (!CGPointEqualToPoint(self.offsetWrapper.center, center)) {
        self.offsetWrapper.center = center;
    }
}

- (void)refreshThemeColors {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    self.trackLayer.strokeColor = [[SPTheme.separatorColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.50].CGColor;
    self.arcLayer.strokeColor = [SPTheme.accentColor resolvedColorWithTraitCollection:tc].CGColor;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshThemeColors];
    }
}

- (void)updatePullDistance:(CGFloat)revealed {
    // 无论下拉距离小于还是大于 56pt，圆环始终光学居中在 [-revealed, 0] 留白正中央，绝不被顶栏或首行卡片遮挡
    CGFloat effectiveRevealed = MAX(0.0, revealed);
    CGFloat dy = (SPHomeRefreshTriggerHeight * 0.5) - (effectiveRevealed * 0.5);
    self.offsetWrapper.transform = CGAffineTransformMakeTranslation(0, dy);

    if (self.isSpinning) {
        self.spinnerContainer.alpha = (effectiveRevealed < 34.0)
            ? MIN(MAX((effectiveRevealed - 12.0) / 22.0, 0.0), 1.0)
            : 1.0;
        return;
    }

    CGFloat p = MIN(MAX((effectiveRevealed - 16.0) / (SPHomeRefreshTriggerHeight - 16.0), 0.0), 1.0);
    self.hasVisibleProgress = (p > 0.005);
    self.spinnerContainer.alpha = p;
    CGFloat scale = 0.58 + 0.42 * p;
    CGFloat angle = p * (CGFloat)(M_PI * 0.65);
    self.lastPullAngle = angle;
    self.spinnerContainer.transform = CGAffineTransformConcat(
        CGAffineTransformMakeScale(scale, scale),
        CGAffineTransformMakeRotation(angle)
    );
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.arcLayer.strokeEnd = p > 0.01 ? (0.08 + 0.64 * p) : 0.0;
    [CATransaction commit];
}

- (void)startSpinning {
    if (self.isSpinning) return;
    self.spinning = YES;
    self.hasVisibleProgress = YES;
    self.spinnerContainer.alpha = 1.0;
    CGFloat startAngle = self.lastPullAngle;
    self.spinnerContainer.transform = CGAffineTransformIdentity;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.arcLayer.strokeEnd = 0.72;
    [CATransaction commit];

    // 从手势结束时的精确角度无缝续转，消除松手瞬间跳变
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @(startAngle);
    spin.toValue = @(startAngle + M_PI * 2.0);
    spin.duration = 0.82;
    spin.repeatCount = HUGE_VALF;
    spin.removedOnCompletion = NO;
    [self.spinnerContainer.layer addAnimation:spin forKey:@"sp.home.refresh.spin"];
}

- (void)finishSpinningAnimated:(BOOL)animated completion:(nullable void (^)(void))completion {
    if (!animated) {
        [self stopSpinning];
        if (completion) completion();
        return;
    }
    [UIView animateWithDuration:0.16
                          delay:0
                        options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self.spinnerContainer.alpha = 0.0;
        self.offsetWrapper.transform = CGAffineTransformScale(self.offsetWrapper.transform, 0.74, 0.74);
    } completion:^(BOOL finished) {
        [self stopSpinning];
        if (completion) completion();
    }];
}

- (void)stopSpinning {
    self.spinning = NO;
    self.hasVisibleProgress = NO;
    self.lastPullAngle = 0.0;
    [self.spinnerContainer.layer removeAnimationForKey:@"sp.home.refresh.spin"];
    self.spinnerContainer.alpha = 0.0;
    self.spinnerContainer.transform = CGAffineTransformIdentity;
    self.offsetWrapper.transform = CGAffineTransformIdentity;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.arcLayer.strokeEnd = 0.0;
    [CATransaction commit];
}

@end

@interface SPHomeLoadMoreFooterView : UICollectionReusableView
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation SPHomeLoadMoreFooterView

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = SPTheme.accentColor;
        _spinner.hidesWhenStopped = YES;

        _statusLabel = [UILabel new];
        _statusLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
        _statusLabel.textColor = SPTheme.textSecondaryColor;

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_spinner, _statusLabel]];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 8;
        [self addSubview:stack];
        [stack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(self);
            make.left.greaterThanOrEqualTo(self).offset(16);
            make.right.lessThanOrEqualTo(self).offset(-16);
        }];
    }
    return self;
}

- (void)configureLoading:(BOOL)loading hasMore:(BOOL)hasMore isPodcast:(BOOL)isPodcast visible:(BOOL)visible {
    self.hidden = !visible;
    if (!visible) {
        [self.spinner stopAnimating];
        return;
    }
    if (loading) {
        [self.spinner startAnimating];
        self.statusLabel.text = isPodcast ? SPText(@"正在发现更多精彩播客...") : SPText(@"正在为你发现更多音乐...");
    } else if (hasMore) {
        [self.spinner stopAnimating];
        self.statusLabel.text = isPodcast ? SPText(@"继续下滑，探索更多精选播客") : SPText(@"继续下滑，探索更多精选歌单");
    } else {
        [self.spinner stopAnimating];
        self.statusLabel.text = SPText(@"— 已为你呈现全部精选内容 —");
    }
}

@end

@interface SPHomeViewController () <UICollectionViewDataSource, UICollectionViewDelegate, SPPlayerObserver>
@property (nonatomic, strong) SPGradientView *ambientGradient;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIView *topBarHairline;
@property (nonatomic, strong) UILabel *greetingLabel;
@property (nonatomic, strong) NSArray<UIButton *> *chipButtons;
@property (nonatomic, assign) NSInteger selectedChipIndex;
@property (nonatomic, strong) UIStackView *headerAuxStack;
@property (nonatomic, strong) UIView *staleBannerView;
@property (nonatomic, assign) BOOL staleBannerDismissed;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, weak, nullable) SPHomeLoadMoreFooterView *footerView;
@property (nonatomic, strong, nullable) SPSkeletonView *skeletonView;
@property (nonatomic, strong) SPHomeRefreshHeaderView *refreshHeader;
@property (nonatomic, assign) CGFloat lastRefreshHeaderWidth;
@property (nonatomic, assign) CGFloat lastScrollParallaxY;
@property (nonatomic, assign) BOOL isPullRefreshing;
@property (nonatomic, assign) BOOL isCollapsingRefresh;
@property (nonatomic, assign) BOOL didTriggerPullHaptic;
@property (nonatomic, assign) CFAbsoluteTime pullRefreshStartTime;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSArray<SPHomeSection *> *> *sectionsByCategory;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *nextPageByCategory;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *hasMoreByCategory;
@property (nonatomic, copy) NSArray<SPHomeSection *> *visibleSections;
@property (nonatomic, assign) BOOL hasPlayedInitialEntrance;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *loadingMoreCategories;
@property (nonatomic, assign) NSUInteger categoryRequestToken;
@end

@implementation SPHomeViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    _sectionsByCategory = [NSMutableDictionary dictionary];
    _nextPageByCategory = [NSMutableDictionary dictionary];
    _hasMoreByCategory = [NSMutableDictionary dictionary];
    _loadingMoreCategories = [NSMutableSet set];
    _visibleSections = @[];
    _lastScrollParallaxY = -1.0;
    [self setupViews];
    [[SPPlayerService shared] addObserver:self];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(musicSourceDidChange)
                                                 name:SPMusicSourceDidChangeNotification
                                               object:nil];
    [self showSkeleton];
    [self loadDataForCurrentCategoryForceRefresh:NO];
}

- (SPHomeCategory)currentCategory {
    if (self.selectedChipIndex == 1) return SPHomeCategoryMusic;
    if (self.selectedChipIndex == 2) return SPHomeCategoryPodcast;
    return SPHomeCategoryAll;
}

- (void)musicSourceDidChange {
    [self endPullRefreshAnimated:NO];
    self.categoryRequestToken += 1;
    self.selectedChipIndex = 0;
    [self updateChipStyles];
    [self.sectionsByCategory removeAllObjects];
    [self.nextPageByCategory removeAllObjects];
    [self.hasMoreByCategory removeAllObjects];
    [self.loadingMoreCategories removeAllObjects];
    self.visibleSections = @[];
    [self.collectionView reloadData];
    [self showSkeleton];
    [self loadDataForCurrentCategoryForceRefresh:NO];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.greetingLabel.text = [SPFormatter greeting];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.isPullRefreshing && ![self.refreshHeader.spinnerContainer.layer animationForKey:@"sp.home.refresh.spin"]) {
        self.refreshHeader.spinning = NO;
        [self.refreshHeader startSpinning];
    }
}

- (void)setupViews {
    _ambientGradient = [SPGradientView new];
    UIColor *ambientTop = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
        return (traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight)
            ? [SPTheme.socialBlueColor colorWithAlphaComponent:0.08]
            : SPTheme.homeAmbientVioletColor;
    }];
    _ambientGradient.colors = @[ambientTop, SPTheme.backgroundColor];
    [self.view addSubview:_ambientGradient];

    _topBar = [UIView new];
    [self.view addSubview:_topBar];

    _topBarHairline = [UIView new];
    _topBarHairline.backgroundColor = SPTheme.separatorColor;
    _topBarHairline.alpha = 0.0;
    [_topBar addSubview:_topBarHairline];

    SPUserAvatarButton *avatarButton = [[SPUserAvatarButton alloc] initWithDiameter:34];
    [_topBar addSubview:avatarButton];

    _greetingLabel = [UILabel new];
    _greetingLabel.text = [SPFormatter greeting];
    _greetingLabel.font = SPTheme.largeTitleFont;
    _greetingLabel.textColor = SPTheme.textPrimaryColor;
    [_topBar addSubview:_greetingLabel];

    SPScaleButton *roamBtn = [self topIconButton:@"dot.radiowaves.left.and.right" action:@selector(roamTapped)];
    roamBtn.accessibilityLabel = SPText(@"漫游调频");
    SPScaleButton *statsBtn = [self topIconButton:@"chart.line.uptrend.xyaxis" action:@selector(statsTapped)];
    statsBtn.accessibilityLabel = SPText(@"听歌统计");
    UIStackView *actionStack = [[UIStackView alloc] initWithArrangedSubviews:@[roamBtn, statsBtn]];
    actionStack.spacing = 0;
    [_topBar addSubview:actionStack];

    NSArray *chips = @[SPText(@"全部"), SPText(@"音乐"), SPText(@"播客")];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)chips.count; i++) {
        UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
        config.title = chips[i];
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.contentInsets = NSDirectionalEdgeInsetsMake(7, 16, 7, 16);
        config.background.backgroundInsets = NSDirectionalEdgeInsetsMake(6, 0, 6, 0);
        config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
            NSMutableDictionary *attrs = [incoming mutableCopy];
            attrs[NSFontAttributeName] = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
            return attrs;
        };
        SPScaleButton *chip = [SPScaleButton buttonWithConfiguration:config primaryAction:nil];
        chip.tag = i;
        [chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [chip mas_makeConstraints:^(MASConstraintMaker *make) {
            make.height.mas_equalTo(44);
        }];
        [buttons addObject:chip];
    }
    _chipButtons = buttons;
    [self updateChipStyles];

    UIStackView *chipStack = [[UIStackView alloc] initWithArrangedSubviews:buttons];
    chipStack.spacing = 8;
    [_topBar addSubview:chipStack];

    // 顶部辅助容器：弱网缓存提示条（正常在线时自动折叠为 0pt）
    _headerAuxStack = [UIStackView new];
    _headerAuxStack.axis = UILayoutConstraintAxisVertical;
    _headerAuxStack.spacing = 6;
    [self.view addSubview:_headerAuxStack];

    _staleBannerView = [UIView new];
    _staleBannerView.backgroundColor = [SPTheme.socialAmberColor colorWithAlphaComponent:0.14];
    _staleBannerView.layer.cornerRadius = SPRadiusSM;
    _staleBannerView.layer.cornerCurve = kCACornerCurveContinuous;
    _staleBannerView.hidden = YES;

    UILabel *staleLbl = [UILabel new];
    staleLbl.text = SPText(@"音乐源暂时不可用 · 已显示缓存内容");
    staleLbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
    staleLbl.textColor = SPTheme.socialAmberColor;
    [_staleBannerView addSubview:staleLbl];

    SPScaleButton *staleCloseBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [staleCloseBtn sp_setSymbol:@"xmark" size:12 weight:UIImageSymbolWeightSemibold animated:NO];
    staleCloseBtn.tintColor = SPTheme.socialAmberColor;
    [staleCloseBtn addTarget:self action:@selector(dismissStaleBanner) forControlEvents:UIControlEventTouchUpInside];
    [_staleBannerView addSubview:staleCloseBtn];

    [staleLbl mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.staleBannerView).offset(12);
        make.centerY.equalTo(self.staleBannerView);
        make.right.lessThanOrEqualTo(staleCloseBtn.mas_left).offset(-6);
    }];
    [staleCloseBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.staleBannerView).offset(-6);
        make.centerY.equalTo(self.staleBannerView);
        make.size.mas_equalTo(CGSizeMake(28, 28));
    }];
    [_staleBannerView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(34);
    }];

    UIView *staleWrap = [UIView new];
    staleWrap.hidden = YES;
    [staleWrap addSubview:_staleBannerView];
    [_staleBannerView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(staleWrap).insets(UIEdgeInsetsMake(2, SPMarginHorizontal, 2, SPMarginHorizontal));
    }];
    [_headerAuxStack addArrangedSubview:staleWrap];

    _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[self createLayout]];
    _collectionView.backgroundColor = UIColor.clearColor;
    _collectionView.showsVerticalScrollIndicator = NO;
    _collectionView.alwaysBounceVertical = YES;
    _collectionView.dataSource = self;
    _collectionView.delegate = self;
    [_collectionView registerClass:SPHomeShortcutCell.class forCellWithReuseIdentifier:[SPHomeShortcutCell reuseId]];
    [_collectionView registerClass:SPMediaCardCell.class forCellWithReuseIdentifier:[SPMediaCardCell reuseId]];
    [_collectionView registerClass:SPHomeSectionHeaderView.class
        forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
               withReuseIdentifier:[SPHomeSectionHeaderView reuseId]];
    [_collectionView registerClass:SPHomeLoadMoreFooterView.class
        forSupplementaryViewOfKind:SPHomeGlobalFooterKind
               withReuseIdentifier:[SPHomeLoadMoreFooterView reuseId]];
    [self.view addSubview:_collectionView];

    _refreshHeader = [[SPHomeRefreshHeaderView alloc] initWithFrame:CGRectZero];
    _refreshHeader.layer.zPosition = 1000.0;
    [_collectionView addSubview:_refreshHeader];

    [_ambientGradient mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(280);
    }];
    [_topBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.view.mas_safeAreaLayoutGuideTop);
        make.left.right.equalTo(self.view);
    }];
    [avatarButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.topBar).offset(10);
        make.left.equalTo(self.topBar).offset(SPMarginHorizontal);
        make.size.mas_equalTo(CGSizeMake(34, 34));
    }];
    [_greetingLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(avatarButton.mas_right).offset(12);
        make.centerY.equalTo(avatarButton);
    }];
    [actionStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.topBar).offset(-4);
        make.centerY.equalTo(avatarButton);
    }];
    [chipStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(avatarButton.mas_bottom).offset(8);
        make.left.equalTo(self.topBar).offset(SPMarginHorizontal);
        make.bottom.equalTo(self.topBar).offset(-2);
    }];
    [_topBarHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.topBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [_headerAuxStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.topBar.mas_bottom);
        make.left.right.equalTo(self.view);
    }];
    [_collectionView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.headerAuxStack.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
}

- (SPScaleButton *)topIconButton:(NSString *)symbol action:(SEL)action {
    SPScaleButton *btn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [btn sp_setSymbol:symbol size:18 weight:UIImageSymbolWeightRegular animated:NO];
    btn.tintColor = SPTheme.textSecondaryColor;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [btn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    return btn;
}

- (UICollectionViewLayout *)createLayout {
    UICollectionViewCompositionalLayoutConfiguration *config = [UICollectionViewCompositionalLayoutConfiguration new];
    NSCollectionLayoutSize *footerSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                                                        heightDimension:[NSCollectionLayoutDimension absoluteDimension:56]];
    NSCollectionLayoutBoundarySupplementaryItem *footer = [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:footerSize
                                                                                                                                  elementKind:SPHomeGlobalFooterKind
                                                                                                                                    alignment:NSRectAlignmentBottom];
    config.boundarySupplementaryItems = @[footer];

    __weak typeof(self) weakSelf = self;
    return [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger sectionIndex, id<NSCollectionLayoutEnvironment> env) {
        if (sectionIndex < 0 || sectionIndex >= (NSInteger)weakSelf.visibleSections.count) return nil;
        SPHomeSection *model = weakSelf.visibleSections[sectionIndex];

        if (model.style == SPHomeSectionStyleShortcut) {
            NSCollectionLayoutSize *itemSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:0.5]
                                                                              heightDimension:[NSCollectionLayoutDimension absoluteDimension:56]];
            NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:itemSize];
            NSCollectionLayoutSize *groupSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                                                               heightDimension:[NSCollectionLayoutDimension absoluteDimension:56]];
            NSCollectionLayoutGroup *group = nil;
            if (@available(iOS 16.0, *)) {
                group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:groupSize repeatingSubitem:item count:2];
            } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
                group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:groupSize subitem:item count:2];
#pragma clang diagnostic pop
            }
            group.interItemSpacing = [NSCollectionLayoutSpacing fixedSpacing:8];
            NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];
            section.interGroupSpacing = 8;
            section.contentInsets = NSDirectionalEdgeInsetsMake(8, SPMarginHorizontal, 16, SPMarginHorizontal);
            return section;
        }

        BOOL isArtist = (model.style == SPHomeSectionStyleArtist);
        CGFloat width = isArtist ? 136 : 148;
        CGFloat height = isArtist ? 182 : 198;
        NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension absoluteDimension:width]
                                                                      heightDimension:[NSCollectionLayoutDimension absoluteDimension:height]];
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:size];
        NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:size subitems:@[item]];

        NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];
        section.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous;
        section.interGroupSpacing = 12;
        section.contentInsets = NSDirectionalEdgeInsetsMake(0, SPMarginHorizontal, 20, SPMarginHorizontal);

        NSCollectionLayoutSize *headerSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                                                            heightDimension:[NSCollectionLayoutDimension absoluteDimension:44]];
        NSCollectionLayoutBoundarySupplementaryItem *header = [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:headerSize
                                                                                                                                      elementKind:UICollectionElementKindSectionHeader
                                                                                                                                        alignment:NSRectAlignmentTop];
        section.boundarySupplementaryItems = @[header];
        return section;
    } configuration:config];
}

#pragma mark - Data

- (void)showSkeleton {
    if (self.skeletonView) return;
    self.skeletonView = [SPSkeletonView homeSkeletonView];
    self.skeletonView.frame = CGRectMake(0, 0, CGRectGetWidth(self.collectionView.bounds), CGRectGetHeight(self.collectionView.bounds));
    // 放入 collectionView 内容坐标系 y=0 处（位于 refreshHeader 之下），加载阶段下拉时骨架屏随手势自然下移，圆环完全不被遮挡
    [self.collectionView insertSubview:self.skeletonView belowSubview:self.refreshHeader];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.collectionView.bounds);
    CGFloat height = CGRectGetHeight(self.collectionView.bounds);
    if (width > 0 && fabs(self.lastRefreshHeaderWidth - width) > 0.5) {
        self.lastRefreshHeaderWidth = width;
        // 固定负 Y 区域 [-56, 0]，滚动期间绝不修改 frame，彻底消除 120Hz 布局抖动与圆环裁剪
        self.refreshHeader.frame = CGRectMake(0, -SPHomeRefreshTriggerHeight, width, SPHomeRefreshTriggerHeight);
    }
    if (self.skeletonView && width > 0 && height > 0) {
        CGRect targetFrame = CGRectMake(0, 0, width, height);
        if (!CGRectEqualToRect(self.skeletonView.frame, targetFrame)) {
            self.skeletonView.frame = targetFrame;
        }
    }
    [self.collectionView bringSubviewToFront:self.refreshHeader];
    [self updateRefreshHeaderProgress];
}

- (void)updateRefreshHeaderProgress {
    if (self.isCollapsingRefresh) return;
    CGFloat revealed = MAX(0.0, -self.collectionView.contentOffset.y);
    [self.refreshHeader updatePullDistance:revealed];
    if (!self.isPullRefreshing) {
        if (revealed >= SPHomeRefreshTriggerHeight && self.collectionView.isDragging && !self.didTriggerPullHaptic) {
            self.didTriggerPullHaptic = YES;
            [SPHaptics light];
        } else if (revealed < 16.0) {
            self.didTriggerPullHaptic = NO;
        }
    }
}

- (void)beginPullRefreshWillDecelerate:(BOOL)decelerate {
    if (self.isPullRefreshing || self.isCollapsingRefresh) return;
    self.isPullRefreshing = YES;
    self.pullRefreshStartTime = CFAbsoluteTimeGetCurrent();
    [self.collectionView bringSubviewToFront:self.refreshHeader];
    [self.refreshHeader startSpinning];

    // 同步调整 contentInset 并保持当前 contentOffset，交由 UIScrollView 原生弹簧惯性丝滑落回 -56，避免动画打架跳帧
    CGPoint savedOffset = self.collectionView.contentOffset;
    UIEdgeInsets inset = self.collectionView.contentInset;
    inset.top = SPHomeRefreshTriggerHeight;
    self.collectionView.contentInset = inset;
    if (fabs(self.collectionView.contentOffset.y - savedOffset.y) > 0.5) {
        self.collectionView.contentOffset = savedOffset;
    }
    if (!decelerate) {
        [self.collectionView setContentOffset:CGPointMake(0, -SPHomeRefreshTriggerHeight) animated:YES];
    }

    [self refreshData];
}

- (void)endPullRefreshAnimated:(BOOL)animated {
    [self endPullRefreshAnimated:animated completion:nil];
}

- (void)endPullRefreshAnimated:(BOOL)animated completion:(nullable void (^)(void))doneBlock {
    if (!self.isPullRefreshing) {
        if (!animated && self.isCollapsingRefresh) {
            self.isCollapsingRefresh = NO;
            UIEdgeInsets inset = self.collectionView.contentInset;
            inset.top = 0.0;
            self.collectionView.contentInset = inset;
            [self.refreshHeader stopSpinning];
        }
        if (doneBlock) doneBlock();
        return;
    }
    NSTimeInterval elapsed = CFAbsoluteTimeGetCurrent() - self.pullRefreshStartTime;
    NSTimeInterval delay = (animated && elapsed < 0.36) ? (0.36 - elapsed) : 0.0;

    __weak typeof(self) weakSelf = self;
    void (^collapse)(void) = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.isPullRefreshing) {
            if (doneBlock) doneBlock();
            return;
        }
        strongSelf.isPullRefreshing = NO;
        strongSelf.isCollapsingRefresh = YES;
        strongSelf.didTriggerPullHaptic = NO;

        void (^resetInset)(void) = ^{
            UIEdgeInsets inset = strongSelf.collectionView.contentInset;
            inset.top = 0.0;
            if (animated) {
                [UIView animateWithDuration:0.26
                                      delay:0
                     usingSpringWithDamping:1.0
                      initialSpringVelocity:0.0
                                    options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                                 animations:^{
                    strongSelf.collectionView.contentInset = inset;
                } completion:^(BOOL finished) {
                    strongSelf.isCollapsingRefresh = NO;
                    if (doneBlock) doneBlock();
                }];
            } else {
                strongSelf.collectionView.contentInset = inset;
                strongSelf.isCollapsingRefresh = NO;
                if (doneBlock) doneBlock();
            }
        };

        // 先柔和淡出圆环再平稳收起留白，杜绝半截裁剪，且数据刷新推迟到收起完成后零掉帧执行
        [strongSelf.refreshHeader finishSpinningAnimated:animated completion:resetInset];
    };

    if (delay > 0.01) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), collapse);
    } else {
        collapse();
    }
}

- (void)loadData {
    [self loadDataForCurrentCategoryForceRefresh:NO];
}

- (void)refreshData {
    [self loadDataForCurrentCategoryForceRefresh:YES];
}

- (void)loadDataForCurrentCategoryForceRefresh:(BOOL)forceRefresh {
    SPHomeCategory category = [self currentCategory];
    NSNumber *key = @(category);
    self.nextPageByCategory[key] = @1;
    self.hasMoreByCategory[key] = @YES;
    [self.loadingMoreCategories removeObject:key];
    self.categoryRequestToken += 1;
    NSUInteger token = self.categoryRequestToken;

    __weak typeof(self) weakSelf = self;
    void (^handler)(NSArray<SPHomeSection *> *, NSError *) = ^(NSArray<SPHomeSection *> *sections, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        BOOL isCurrentRequest = (strongSelf.categoryRequestToken == token && [strongSelf currentCategory] == category);
        if (!error) {
            strongSelf.sectionsByCategory[key] = sections ?: @[];
            if (![SPMusicRepository shared].lastHomeFetchUsedStaleCache) {
                strongSelf.staleBannerDismissed = NO;
            }
            [strongSelf updateStaleBannerVisibility];
        }
        if (!isCurrentRequest) return;

        [strongSelf.skeletonView dismissAnimated:YES];
        strongSelf.skeletonView = nil;
        if (error) {
            [strongSelf endPullRefreshAnimated:YES completion:nil];
            [SPToast showMessage:error.localizedDescription ?: SPText(@"加载首页失败")];
            return;
        }
        if (strongSelf.isPullRefreshing) {
            [strongSelf endPullRefreshAnimated:YES completion:^{
                if (strongSelf.categoryRequestToken != token || [strongSelf currentCategory] != category) return;
                [UIView performWithoutAnimation:^{
                    [strongSelf applyCurrentCategorySectionsAndScrollTop:NO];
                }];
            }];
        } else {
            [strongSelf applyCurrentCategorySectionsAndScrollTop:NO];
            [strongSelf playInitialEntranceIfNeeded];
        }
    };
    if (forceRefresh) {
        [[SPMusicRepository shared] refreshHomeSectionsForCategory:category completion:handler];
    } else {
        [[SPMusicRepository shared] fetchHomeSectionsForCategory:category completion:handler];
    }
}

- (void)loadMoreSections {
    SPHomeCategory category = [self currentCategory];
    NSNumber *key = @(category);
    BOOL hasMore = self.hasMoreByCategory[key] ? self.hasMoreByCategory[key].boolValue : YES;
    if ([self.loadingMoreCategories containsObject:key] || !hasMore) return;

    NSInteger requestingPage = self.nextPageByCategory[key] ? self.nextPageByCategory[key].integerValue : 1;
    NSUInteger token = self.categoryRequestToken;
    [self.loadingMoreCategories addObject:key];
    [self updateFooterState];

    __weak typeof(self) weakSelf = self;
    [[SPMusicRepository shared] fetchHomeMoreSectionsForCategory:category
                                                            page:requestingPage
                                                      completion:^(NSArray<SPHomeSection *> *newSections, BOOL moreAvailable, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.loadingMoreCategories removeObject:key];
        if (strongSelf.categoryRequestToken != token) {
            return;
        }
        if (error) {
            if ([strongSelf currentCategory] == category) {
                [strongSelf updateFooterState];
            }
            return;
        }
        strongSelf.nextPageByCategory[key] = @(requestingPage + 1);
        strongSelf.hasMoreByCategory[key] = @(moreAvailable);

        if (newSections.count > 0) {
            NSMutableArray<SPHomeSection *> *merged = [NSMutableArray arrayWithArray:strongSelf.sectionsByCategory[key] ?: @[]];
            [merged addObjectsFromArray:newSections];
            strongSelf.sectionsByCategory[key] = merged;

            if ([strongSelf currentCategory] == category) {
                NSInteger oldCount = strongSelf.visibleSections.count;
                strongSelf.visibleSections = merged;
                if (strongSelf.collectionView.numberOfSections == oldCount &&
                    (NSInteger)merged.count == oldCount + (NSInteger)newSections.count) {
                    NSIndexSet *added = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(oldCount, newSections.count)];
                    [UIView performWithoutAnimation:^{
                        [strongSelf.collectionView performBatchUpdates:^{
                            [strongSelf.collectionView insertSections:added];
                        } completion:nil];
                    }];
                } else {
                    [strongSelf.collectionView reloadData];
                }
            }
        }
        if ([strongSelf currentCategory] == category) {
            [strongSelf updateFooterState];
        }
    }];
}

- (void)updateFooterState {
    SPHomeCategory category = [self currentCategory];
    NSNumber *key = @(category);
    BOOL hasMore = self.hasMoreByCategory[key] ? self.hasMoreByCategory[key].boolValue : YES;
    BOOL loading = [self.loadingMoreCategories containsObject:key];
    [self.footerView configureLoading:loading
                              hasMore:hasMore
                            isPodcast:(category == SPHomeCategoryPodcast)
                              visible:(self.visibleSections.count > 0)];
}

- (void)playInitialEntranceIfNeeded {
    if (self.hasPlayedInitialEntrance || UIAccessibilityIsReduceMotionEnabled()) {
        self.hasPlayedInitialEntrance = YES;
        return;
    }
    self.hasPlayedInitialEntrance = YES;
    [self.collectionView layoutIfNeeded];
    NSArray<UICollectionViewCell *> *cells = [self.collectionView visibleCells];
    NSArray<UICollectionViewCell *> *sorted = [cells sortedArrayUsingComparator:^NSComparisonResult(UICollectionViewCell *a, UICollectionViewCell *b) {
        CGFloat dy = CGRectGetMinY(a.frame) - CGRectGetMinY(b.frame);
        if (fabs(dy) > 8) return dy < 0 ? NSOrderedAscending : NSOrderedDescending;
        return CGRectGetMinX(a.frame) < CGRectGetMinX(b.frame) ? NSOrderedAscending : NSOrderedDescending;
    }];

    for (NSInteger i = 0; i < MIN((NSInteger)sorted.count, 10); i++) {
        UICollectionViewCell *cell = sorted[i];
        cell.alpha = 0;
        cell.transform = CGAffineTransformMakeTranslation(0, 12);
        [UIView animateWithDuration:0.32
                              delay:i * 0.04
             usingSpringWithDamping:0.9
              initialSpringVelocity:0
                            options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            cell.alpha = 1;
            cell.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
}

- (void)updateAmbientColorFromTrack:(nullable SPTrack *)track {
    if (!track || !track.coverURL.length) {
        UIColor *ambientTop = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
            return (traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight)
                ? [SPTheme.socialBlueColor colorWithAlphaComponent:0.08]
                : SPTheme.homeAmbientVioletColor;
        }];
        [self.ambientGradient setColors:@[ambientTop, SPTheme.backgroundColor] animated:YES];
        return;
    }
    NSURL *url = [NSURL URLWithString:track.coverURL];
    if (!url) return;
    __weak typeof(self) weakSelf = self;
    NSString *trackId = track.identifier;
    [[SDWebImageManager sharedManager] loadImageWithURL:url options:SDWebImageRetryFailed progress:nil completed:^(UIImage *image, NSData *data, NSError *error, SDImageCacheType cacheType, BOOL finished, NSURL *imageURL) {
        if (!image || !weakSelf) return;
        [UIImage sp_extractDominantColorForImage:image cacheKey:track.coverURL completion:^(UIColor *color) {
            if (![[SPPlayerService shared].currentTrack.identifier isEqualToString:trackId]) return;
            UIColor *dynamicTop = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
                return (traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight)
                    ? [color colorWithAlphaComponent:0.16]
                    : [color sp_darkenedBy:0.25];
            }];
            [weakSelf.ambientGradient setColors:@[dynamicTop, SPTheme.backgroundColor] animated:YES];
        }];
    }];
}

- (void)playerDidChangeTrack:(SPPlayerService *)player {
    [self updateAmbientColorFromTrack:player.currentTrack];
}

- (void)applyCurrentCategorySectionsAndScrollTop:(BOOL)scrollTop {
    NSArray<SPHomeSection *> *cached = self.sectionsByCategory[@([self currentCategory])];
    self.visibleSections = cached ?: @[];
    [self.collectionView reloadData];
    [self.collectionView bringSubviewToFront:self.refreshHeader];
    if (scrollTop && self.visibleSections.count > 0) {
        [self.collectionView setContentOffset:CGPointZero animated:NO];
    }
    [self updateFooterState];
}

#pragma mark - Actions

- (void)updateChipStyles {
    for (UIButton *btn in self.chipButtons) {
        BOOL selected = (btn.tag == self.selectedChipIndex);
        UIButtonConfiguration *config = [btn.configuration copy];
        config.baseBackgroundColor = selected ? SPTheme.selectedChipBackgroundColor : SPTheme.highlightColor;
        config.baseForegroundColor = selected ? SPTheme.selectedChipTextColor : SPTheme.textPrimaryColor;
        btn.configuration = config;
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self updateChipStyles];
        [self.refreshHeader refreshThemeColors];
    }
}

- (void)chipTapped:(UIButton *)sender {
    [SPHaptics light];
    if (self.selectedChipIndex == sender.tag) return;
    [self endPullRefreshAnimated:NO];
    self.selectedChipIndex = sender.tag;
    [self updateChipStyles];

    SPHomeCategory category = [self currentCategory];
    NSArray<SPHomeSection *> *cached = self.sectionsByCategory[@(category)];
    if (cached.count > 0) {
        self.categoryRequestToken += 1;
        [self.skeletonView dismissAnimated:YES];
        self.skeletonView = nil;
        [self applyCurrentCategorySectionsAndScrollTop:YES];
    } else {
        self.visibleSections = @[];
        [self.collectionView reloadData];
        [self updateFooterState];
        [self showSkeleton];
        [self loadDataForCurrentCategoryForceRefresh:NO];
    }
}

- (void)roamTapped {
    [SPHaptics light];
    [self.navigationController pushViewController:[SPMoodRoamViewController new] animated:YES];
}

- (void)statsTapped {
    [SPHaptics light];
    [self.navigationController pushViewController:[SPListeningStatsViewController new] animated:YES];
}

- (void)settingsTapped {
    [SPHaptics light];
    [self.navigationController pushViewController:[SPSettingsViewController new] animated:YES];
}

#pragma mark - UICollectionViewDataSource / Delegate

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return self.visibleSections.count;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.visibleSections[section].items.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    SPHomeSection *section = self.visibleSections[indexPath.section];
    id<SPMediaItem> item = section.items[indexPath.item];
    if (section.style == SPHomeSectionStyleShortcut) {
        SPHomeShortcutCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:[SPHomeShortcutCell reuseId] forIndexPath:indexPath];
        [cell configureWithItem:item];
        return cell;
    }
    SPMediaCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:[SPMediaCardCell reuseId] forIndexPath:indexPath];
    [cell configureWithItem:item];
    return cell;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)indexPath {
    if ([kind isEqualToString:SPHomeGlobalFooterKind]) {
        SPHomeLoadMoreFooterView *footer = [collectionView dequeueReusableSupplementaryViewOfKind:kind
                                                                              withReuseIdentifier:[SPHomeLoadMoreFooterView reuseId]
                                                                                     forIndexPath:indexPath];
        self.footerView = footer;
        [self updateFooterState];
        return footer;
    }
    SPHomeSectionHeaderView *header = [collectionView dequeueReusableSupplementaryViewOfKind:kind
                                                                         withReuseIdentifier:[SPHomeSectionHeaderView reuseId]
                                                                                forIndexPath:indexPath];
    header.titleLabel.text = self.visibleSections[indexPath.section].title;
    return header;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    CGFloat rawY = scrollView.contentOffset.y;
    if (rawY < 2.0 || self.isPullRefreshing || self.refreshHeader.hasVisibleProgress) {
        [self updateRefreshHeaderProgress];
    }
    // 顶部氛围渐变随滚动做柔和视差淡出，下拉期间 offsetY==0 直接跳过冗余图层写入
    CGFloat offsetY = MAX(0.0, rawY);
    if (fabs(offsetY - self.lastScrollParallaxY) > 0.25) {
        self.lastScrollParallaxY = offsetY;
        self.topBarHairline.alpha = MIN(MAX(offsetY / 20.0, 0.0), 1.0);
        CGFloat fade = MIN(MAX(1.0 - offsetY / 180.0, 0.0), 1.0);
        self.ambientGradient.alpha = fade;
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            self.ambientGradient.transform = (offsetY > 0.25)
                ? CGAffineTransformMakeTranslation(0, -MIN(offsetY, 180.0) * 0.35)
                : CGAffineTransformIdentity;
        }
    }

    SPHomeCategory category = [self currentCategory];
    NSNumber *key = @(category);
    BOOL hasMore = self.hasMoreByCategory[key] ? self.hasMoreByCategory[key].boolValue : YES;
    if ([self.loadingMoreCategories containsObject:key] || !hasMore || self.visibleSections.count == 0) {
        return;
    }
    CGFloat height = CGRectGetHeight(scrollView.bounds);
    CGFloat contentHeight = scrollView.contentSize.height;
    if (height <= 0 || contentHeight <= height) return;
    if (rawY + height >= contentHeight - 280.0) {
        [self loadMoreSections];
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!self.isPullRefreshing && !self.isCollapsingRefresh && -scrollView.contentOffset.y >= SPHomeRefreshTriggerHeight) {
        [self beginPullRefreshWillDecelerate:decelerate];
    }
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    id<SPMediaItem> item = self.visibleSections[indexPath.section].items[indexPath.item];
    SPDetailViewController *detail = [[SPDetailViewController alloc] initWithMediaItem:item];
    [self.navigationController pushViewController:detail animated:YES];
}

#pragma mark - Stale Cache Banner

- (void)dismissStaleBanner {
    [SPHaptics light];
    self.staleBannerDismissed = YES;
    [self updateStaleBannerVisibility];
}

- (void)updateStaleBannerVisibility {
    BOOL show = [SPMusicRepository shared].lastHomeFetchUsedStaleCache && !self.staleBannerDismissed;
    UIView *wrap = self.staleBannerView.superview;
    wrap.hidden = !show;
    self.staleBannerView.hidden = !show;
}

@end
