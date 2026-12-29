//
//  SPLibraryViewController.m
//  Spotify
//

#import "SPLibraryViewController.h"
#import "SPMediaCells.h"
#import "SPUserAvatarButton.h"
#import "SPScaleButton.h"
#import "SPBottomSheetController.h"
#import "SPDetailViewController.h"
#import "SPMusicRepository.h"
#import "SPLibraryStore.h"
#import "SPLibraryActionSheet.h"
#import "SPNeteaseSession.h"
#import "SPAuthService.h"
#import "SPPlaylist.h"
#import "SPHaptics.h"
#import "SPToast.h"

#pragma mark - Split Library Section Header

@interface SPLibrarySectionHeaderView : UICollectionReusableView
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) SPScaleButton *actionButton;
@property (nonatomic, copy, nullable) void (^actionHandler)(void);
@end

@implementation SPLibrarySectionHeaderView

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        _titleLabel = [UILabel new];
        _titleLabel.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
        _titleLabel.textColor = SPTheme.textPrimaryColor;

        _subtitleLabel = [UILabel new];
        _subtitleLabel.font = [SPTheme monospacedDigitFontOfSize:12 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = SPTheme.textSecondaryColor;

        UIStackView *leftStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _subtitleLabel]];
        leftStack.axis = UILayoutConstraintAxisVertical;
        leftStack.spacing = 2;
        [self addSubview:leftStack];

        UIButtonConfiguration *actionConfig = [UIButtonConfiguration plainButtonConfiguration];
        actionConfig.contentInsets = NSDirectionalEdgeInsetsMake(0, 10, 0, 12);
        actionConfig.image = [SPTheme symbol:@"plus" size:11.5 weight:UIImageSymbolWeightBold];
        actionConfig.imagePadding = 4;
        actionConfig.title = NSLocalizedString(@"新建歌单", nil);
        actionConfig.baseForegroundColor = SPTheme.textPrimaryColor;
        actionConfig.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
            NSMutableDictionary *attrs = [incoming mutableCopy];
            attrs[NSFontAttributeName] = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
            return attrs;
        };
        _actionButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
        _actionButton.configuration = actionConfig;
        _actionButton.backgroundColor = SPTheme.highlightColor;
        _actionButton.layer.cornerRadius = 15;
        _actionButton.layer.cornerCurve = kCACornerCurveContinuous;
        _actionButton.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        _actionButton.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
        [_actionButton addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_actionButton];

        [_actionButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_actionButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        [_actionButton mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self).offset(-SPMarginHorizontal);
            make.centerY.equalTo(leftStack);
            make.height.mas_equalTo(30);
        }];
        [leftStack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self).offset(SPMarginHorizontal);
            make.right.lessThanOrEqualTo(self.actionButton.mas_left).offset(-12);
            make.bottom.equalTo(self).offset(-8);
            make.top.greaterThanOrEqualTo(self).offset(6);
        }];
    }
    return self;
}

- (void)configureWithTitle:(NSString *)title
                  subtitle:(NSString *)subtitle
               actionTitle:(nullable NSString *)actionTitle
             actionHandler:(void (^ _Nullable)(void))handler {
    self.titleLabel.text = title;
    self.subtitleLabel.text = subtitle;
    self.actionButton.hidden = (actionTitle.length == 0);
    if (actionTitle.length > 0) {
        UIButtonConfiguration *cfg = [self.actionButton.configuration copy];
        cfg.title = actionTitle;
        self.actionButton.configuration = cfg;
    }
    self.actionHandler = handler;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        self.actionButton.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
    }
}

- (void)actionTapped {
    if (self.actionHandler) self.actionHandler();
}

@end

#pragma mark - SPLibraryViewController

@interface SPLibraryViewController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, SPAuthObserver>
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIView *topBarHairline;
@property (nonatomic, strong) SPScaleButton *toggleLayoutButton;
@property (nonatomic, strong) NSArray<UIButton *> *chipButtons;
@property (nonatomic, assign) NSInteger selectedFilterIndex;
@property (nonatomic, assign) BOOL isGridMode;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) UILabel *emptyFilterLabel;
@property (nonatomic, copy) NSArray<id<SPMediaItem>> *remoteItems;
@property (nonatomic, copy) NSArray<id<SPMediaItem>> *personalItems;
@property (nonatomic, copy) NSArray<id<SPMediaItem>> *recommendedItems;
@end

@implementation SPLibraryViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    _remoteItems = @[];
    _personalItems = @[];
    _recommendedItems = @[];
    [self setupViews];
    [self rebuildSections];

    [[SPAuthService shared] addObserver:self];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(musicSourceDidChange)
                                                 name:SPMusicSourceDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidUpdate)
                                                 name:SPLibraryDidUpdateNotification
                                               object:nil];
    [self loadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuildSections];
}

- (void)musicSourceDidChange {
    self.remoteItems = @[];
    [self rebuildSections];
    [self loadData];
}

- (void)libraryDidUpdate {
    [self rebuildSections];
}

- (void)authServiceDidChangeUser:(SPAuthService *)authService {
    // 切换账号瞬间立即清空上一个账号的云端歌单并重刷「我的音乐」，再拉取新账号数据
    self.remoteItems = @[];
    [self rebuildSections];
    [self loadData];
}

- (void)setupViews {
    _topBar = [UIView new];
    _topBar.backgroundColor = SPTheme.backgroundColor;
    [self.view addSubview:_topBar];

    _topBarHairline = [UIView new];
    _topBarHairline.backgroundColor = SPTheme.separatorColor;
    _topBarHairline.alpha = 0.0;
    [_topBar addSubview:_topBarHairline];

    SPUserAvatarButton *avatarButton = [[SPUserAvatarButton alloc] initWithDiameter:34];
    [_topBar addSubview:avatarButton];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = NSLocalizedString(@"音乐库", nil);
    titleLabel.font = SPTheme.largeTitleFont;
    titleLabel.textColor = SPTheme.textPrimaryColor;
    [_topBar addSubview:titleLabel];

    SPScaleButton *addButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [addButton sp_setSymbol:@"plus" size:21 weight:UIImageSymbolWeightMedium animated:NO];
    addButton.tintColor = SPTheme.textPrimaryColor;
    [addButton addTarget:self action:@selector(addTapped) forControlEvents:UIControlEventTouchUpInside];
    [_topBar addSubview:addButton];

    _toggleLayoutButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_toggleLayoutButton sp_setSymbol:@"square.grid.2x2" size:19 weight:UIImageSymbolWeightMedium animated:NO];
    _toggleLayoutButton.tintColor = SPTheme.textPrimaryColor;
    [_toggleLayoutButton addTarget:self action:@selector(toggleLayoutTapped) forControlEvents:UIControlEventTouchUpInside];
    [_topBar addSubview:_toggleLayoutButton];

    NSArray *filters = @[NSLocalizedString(@"全部", nil), NSLocalizedString(@"歌单", nil), NSLocalizedString(@"专辑", nil), NSLocalizedString(@"艺人", nil)];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)filters.count; i++) {
        UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
        config.title = filters[i];
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.contentInsets = NSDirectionalEdgeInsetsMake(7, 15, 7, 15);
        config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
            NSMutableDictionary *attrs = [incoming mutableCopy];
            attrs[NSFontAttributeName] = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
            return attrs;
        };
        SPScaleButton *btn = [SPScaleButton buttonWithConfiguration:config primaryAction:nil];
        btn.tag = i;
        [btn addTarget:self action:@selector(filterTapped:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addObject:btn];
    }
    _chipButtons = buttons;
    [self updateChipStyles];

    UIStackView *chipStack = [[UIStackView alloc] initWithArrangedSubviews:buttons];
    chipStack.spacing = 8;
    [_topBar addSubview:chipStack];

    UICollectionViewFlowLayout *flow = [UICollectionViewFlowLayout new];
    _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:flow];
    _collectionView.backgroundColor = SPTheme.backgroundColor;
    _collectionView.showsVerticalScrollIndicator = NO;
    _collectionView.dataSource = self;
    _collectionView.delegate = self;
    [_collectionView registerClass:SPMediaRowCollectionCell.class forCellWithReuseIdentifier:[SPMediaRowCollectionCell reuseId]];
    [_collectionView registerClass:SPMediaCardCell.class forCellWithReuseIdentifier:[SPMediaCardCell reuseId]];
    [_collectionView registerClass:SPLibrarySectionHeaderView.class
        forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
               withReuseIdentifier:[SPLibrarySectionHeaderView reuseId]];
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleCellLongPress:)];
    longPress.minimumPressDuration = 0.45;
    [_collectionView addGestureRecognizer:longPress];
    [self.view addSubview:_collectionView];

    _refreshControl = [UIRefreshControl new];
    _refreshControl.tintColor = SPTheme.accentColor;
    [_refreshControl addTarget:self action:@selector(loadData) forControlEvents:UIControlEventValueChanged];
    _collectionView.refreshControl = _refreshControl;

    _emptyFilterLabel = [UILabel new];
    _emptyFilterLabel.font = [SPTheme fontOfSize:14 weight:UIFontWeightMedium];
    _emptyFilterLabel.textColor = SPTheme.textSecondaryColor;
    _emptyFilterLabel.textAlignment = NSTextAlignmentCenter;
    _emptyFilterLabel.numberOfLines = 0;
    _emptyFilterLabel.hidden = YES;
    [self.view addSubview:_emptyFilterLabel];

    [_topBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.view.mas_safeAreaLayoutGuideTop);
        make.left.right.equalTo(self.view);
    }];
    [avatarButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.topBar).offset(10);
        make.left.equalTo(self.topBar).offset(SPMarginHorizontal);
        make.size.mas_equalTo(CGSizeMake(34, 34));
    }];
    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(avatarButton.mas_right).offset(12);
        make.centerY.equalTo(avatarButton);
    }];
    [_toggleLayoutButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.topBar).offset(-8);
        make.centerY.equalTo(avatarButton);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [addButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.toggleLayoutButton.mas_left).offset(-2);
        make.centerY.equalTo(avatarButton);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [chipStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(avatarButton.mas_bottom).offset(14);
        make.left.equalTo(self.topBar).offset(SPMarginHorizontal);
        make.bottom.equalTo(self.topBar).offset(-10);
    }];
    [_topBarHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.topBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [_collectionView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.topBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
    [_emptyFilterLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.collectionView);
        make.left.equalTo(self.view).offset(36);
        make.right.equalTo(self.view).offset(-36);
    }];
}

#pragma mark - Data

- (void)loadData {
    __weak typeof(self) weakSelf = self;
    [[SPMusicRepository shared] fetchLibraryItemsWithCompletion:^(NSArray<id<SPMediaItem>> *items, NSError *error) {
        [weakSelf.refreshControl endRefreshing];
        if (error) {
            [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"加载音乐库失败", nil)];
            return;
        }
        weakSelf.remoteItems = items ?: @[];
        [weakSelf rebuildSections];
    }];
}

- (NSArray<id<SPMediaItem>> *)itemsMatchingCurrentFilter:(NSArray<id<SPMediaItem>> *)source {
    if (self.selectedFilterIndex == 0) return source;
    SPMediaType target = SPMediaTypePlaylist;
    if (self.selectedFilterIndex == 2) target = SPMediaTypeAlbum;
    else if (self.selectedFilterIndex == 3) target = SPMediaTypeArtist;

    return [source filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id<SPMediaItem> item, id _) {
        return item.mediaType == target;
    }]];
}

- (void)rebuildSections {
    SPLibraryStore *store = [SPLibraryStore shared];
    NSMutableArray<id<SPMediaItem>> *rawPersonal = [NSMutableArray array];
    NSMutableSet<NSString *> *personalIds = [NSMutableSet set];

    // 1. 始终以用户个人音乐为核心区首项：已点赞歌曲 + 自建歌单 + 关注艺人
    SPPlaylist *liked = [store likedSongsPlaylist];
    [rawPersonal addObject:liked];
    if (liked.identifier.length) [personalIds addObject:liked.identifier];

    for (SPPlaylist *pl in store.userPlaylists) {
        [rawPersonal addObject:pl];
        if (pl.identifier.length) [personalIds addObject:pl.identifier];
    }

    for (SPArtist *artist in store.followedArtists) {
        [rawPersonal addObject:artist];
        if (artist.identifier.length) [personalIds addObject:artist.identifier];
    }

    // 2. 若已登录真实网易云账号，把账号所属云歌单同步进「我的音乐」
    NSString *signedNeteaseUID = [SPNeteaseSession shared].userCookie.length > 0 ? [SPNeteaseSession shared].userId : nil;
    NSMutableArray<id<SPMediaItem>> *rawRecommended = [NSMutableArray array];
    for (id<SPMediaItem> item in self.remoteItems) {
        if ([item isKindOfClass:SPPlaylist.class] && signedNeteaseUID.length > 0) {
            SPPlaylist *pl = (SPPlaylist *)item;
            if ([pl.creatorUserId isEqualToString:signedNeteaseUID] && ![personalIds containsObject:pl.identifier]) {
                [rawPersonal addObject:pl];
                [personalIds addObject:pl.identifier];
                continue;
            }
        }
        if (item.identifier.length && [personalIds containsObject:item.identifier]) continue;
        [rawRecommended addObject:item];
    }

    self.personalItems = [self itemsMatchingCurrentFilter:rawPersonal];
    self.recommendedItems = [self itemsMatchingCurrentFilter:rawRecommended];
    BOOL allEmpty = (self.personalItems.count == 0 && self.recommendedItems.count == 0);
    self.emptyFilterLabel.hidden = !allEmpty;
    if (allEmpty) {
        NSArray<NSString *> *hints = @[
            NSLocalizedString(@"音乐库空空如也\n点右上角 + 创建你的第一个歌单", nil),
            NSLocalizedString(@"暂无歌单内容\n点右上角 + 创建属于你的个人歌单", nil),
            NSLocalizedString(@"暂无收藏的专辑\n去首页或搜索页逛逛，收藏喜欢的专辑吧", nil),
            NSLocalizedString(@"暂未关注任何艺人\n去搜索页发现并关注你喜欢的歌手吧", nil),
        ];
        NSInteger idx = MAX(0, MIN(self.selectedFilterIndex, (NSInteger)hints.count - 1));
        self.emptyFilterLabel.text = hints[idx];
    }
    [self.collectionView reloadData];
}

- (NSArray<id<SPMediaItem>> *)itemsForSection:(NSInteger)section {
    return (section == 0) ? self.personalItems : self.recommendedItems;
}

#pragma mark - Actions

- (void)updateChipStyles {
    for (UIButton *btn in self.chipButtons) {
        BOOL selected = (btn.tag == self.selectedFilterIndex);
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
    }
}

- (void)filterTapped:(UIButton *)sender {
    [SPHaptics light];
    self.selectedFilterIndex = sender.tag;
    [self updateChipStyles];
    [self rebuildSections];
}

- (void)toggleLayoutTapped {
    [SPHaptics light];
    self.isGridMode = !self.isGridMode;
    NSString *symbol = self.isGridMode ? @"list.bullet" : @"square.grid.2x2";
    [self.toggleLayoutButton sp_setSymbol:symbol size:19 weight:UIImageSymbolWeightMedium animated:YES];
    [self.collectionView reloadData];
}

- (void)addTapped {
    [SPLibraryActionSheet presentCreatePlaylistAlertFrom:self completion:nil];
}

- (void)handleCellLongPress:(UILongPressGestureRecognizer *)lp {
    if (lp.state != UIGestureRecognizerStateBegan) return;
    CGPoint pt = [lp locationInView:self.collectionView];
    NSIndexPath *indexPath = [self.collectionView indexPathForItemAtPoint:pt];
    if (!indexPath) return;

    NSArray<id<SPMediaItem>> *sectionItems = [self itemsForSection:indexPath.section];
    if (indexPath.item >= (NSInteger)sectionItems.count) return;
    id<SPMediaItem> item = sectionItems[indexPath.item];
    if (![[SPLibraryStore shared] isUserCreatedPlaylistId:item.identifier]) return;

    [SPHaptics medium];
    SPBottomSheetController *sheet = [SPBottomSheetController confirmSheetWithTitle:[NSString stringWithFormat:NSLocalizedString(@"删除歌单「%@」？", nil), item.title ?: NSLocalizedString(@"自建歌单", nil)]
                                                                           subtitle:NSLocalizedString(@"删除后该个人歌单及曲目列表将被移除，无法撤销", nil)
                                                                         headerIcon:@"trash"
                                                                    headerIconColor:SPTheme.dangerColor
                                                                      highlightCode:nil
                                                                       primaryTitle:NSLocalizedString(@"删除此歌单", nil)
                                                                        destructive:YES
                                                                             action:^{
        [[SPLibraryStore shared] deletePlaylistWithId:item.identifier];
        [SPToast showMessage:NSLocalizedString(@"已删除歌单", nil)];
    }];
    [sheet presentFrom:self];
}

#pragma mark - UICollectionViewDataSource / DelegateFlowLayout

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return 2;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return [self itemsForSection:section].count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    id<SPMediaItem> item = [self itemsForSection:indexPath.section][indexPath.item];
    if (self.isGridMode) {
        SPMediaCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:[SPMediaCardCell reuseId] forIndexPath:indexPath];
        [cell configureWithItem:item];
        return cell;
    }
    SPMediaRowCollectionCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:[SPMediaRowCollectionCell reuseId] forIndexPath:indexPath];
    [cell.rowView configureWithItem:item];
    return cell;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)indexPath {
    SPLibrarySectionHeaderView *header = [collectionView dequeueReusableSupplementaryViewOfKind:kind
                                                                            withReuseIdentifier:[SPLibrarySectionHeaderView reuseId]
                                                                                   forIndexPath:indexPath];
    if (indexPath.section == 0) {
        NSString *sub = [NSString stringWithFormat:NSLocalizedString(@"%lu 项收藏与自建", nil), (unsigned long)self.personalItems.count];
        [header configureWithTitle:NSLocalizedString(@"我的音乐", nil)
                          subtitle:sub
                       actionTitle:nil
                     actionHandler:nil];
    } else {
        NSString *sub = [NSString stringWithFormat:NSLocalizedString(@"%lu 项", nil), (unsigned long)self.recommendedItems.count];
        [header configureWithTitle:NSLocalizedString(@"精选推荐", nil)
                          subtitle:sub
                       actionTitle:nil
                     actionHandler:nil];
    }
    return header;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                  layout:(UICollectionViewLayout *)collectionViewLayout
referenceSizeForHeaderInSection:(NSInteger)section {
    if ([self itemsForSection:section].count == 0) return CGSizeZero;
    return CGSizeMake(CGRectGetWidth(collectionView.bounds), 54);
}

- (UIEdgeInsets)collectionView:(UICollectionView *)collectionView
                        layout:(UICollectionViewLayout *)collectionViewLayout
        insetForSectionAtIndex:(NSInteger)section {
    if ([self itemsForSection:section].count == 0) return UIEdgeInsetsZero;
    return UIEdgeInsetsMake(4, SPMarginHorizontal, section == 0 ? 22 : 28, SPMarginHorizontal);
}

- (CGFloat)collectionView:(UICollectionView *)collectionView
                   layout:(UICollectionViewLayout *)collectionViewLayout
minimumLineSpacingForSectionAtIndex:(NSInteger)section {
    return self.isGridMode ? 16 : 8;
}

- (CGFloat)collectionView:(UICollectionView *)collectionView
                   layout:(UICollectionViewLayout *)collectionViewLayout
minimumInteritemSpacingForSectionAtIndex:(NSInteger)section {
    return self.isGridMode ? 16 : 0;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                  layout:(UICollectionViewLayout *)collectionViewLayout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat totalWidth = CGRectGetWidth(collectionView.bounds);
    if (self.isGridMode) {
        CGFloat width = floor((totalWidth - 48) / 2.0);
        return CGSizeMake(MAX(width, 100), width + 52);
    }
    return CGSizeMake(MAX(totalWidth - SPMarginHorizontal * 2, 100), 72);
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    CGFloat offsetY = MAX(0.0, scrollView.contentOffset.y);
    self.topBarHairline.alpha = MIN(MAX(offsetY / 20.0, 0.0), 1.0);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    id<SPMediaItem> item = [self itemsForSection:indexPath.section][indexPath.item];
    SPDetailViewController *detail = [[SPDetailViewController alloc] initWithMediaItem:item];
    [self.navigationController pushViewController:detail animated:YES];
}

@end
