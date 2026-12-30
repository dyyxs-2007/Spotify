//
//  SPRoomSongPickerSheet.m
//  Spotify
//

#import "SPRoomSongPickerSheet.h"
#import "SPSocialManager.h"
#import "SPMusicRepository.h"
#import "SPLibraryStore.h"
#import "SPHistoryStore.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"
#import "SPToast.h"

#pragma mark - Track Result Cell

@interface SPRoomPickerTrackCell : UITableViewCell
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) SPScaleButton *playNowBtn;
@property (nonatomic, strong) SPScaleButton *queueBtn;
@property (nonatomic, assign) BOOL isQueuedState;
@property (nonatomic, copy, nullable) void (^onPlayNow)(void);
@property (nonatomic, copy, nullable) void (^onAddQueue)(void);
+ (NSString *)reuseId;
- (void)configureWithTrack:(SPTrack *)track canPlayNow:(BOOL)canPlayNow alreadyQueued:(BOOL)queued;
@end

@implementation SPRoomPickerTrackCell

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _coverView = [UIImageView new];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 7.0;
        [_coverView sp_applyCoverChrome];
        [self.contentView addSubview:_coverView];

        _titleLabel = [UILabel new];
        _titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
        _titleLabel.textColor = SPTheme.textPrimaryColor;
        [self.contentView addSubview:_titleLabel];

        _artistLabel = [UILabel new];
        _artistLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        _artistLabel.textColor = SPTheme.textSecondaryColor;
        [self.contentView addSubview:_artistLabel];

        _playNowBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
        [_playNowBtn sp_setSymbol:@"play.fill" size:13 weight:UIImageSymbolWeightBold animated:NO];
        _playNowBtn.tintColor = SPTheme.textPrimaryColor;
        _playNowBtn.backgroundColor = SPTheme.highlightColor;
        _playNowBtn.layer.cornerRadius = 15.0;
        _playNowBtn.layer.cornerCurve = kCACornerCurveCircular;
        [_playNowBtn addTarget:self action:@selector(playNowTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_playNowBtn];

        _queueBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
        _queueBtn.layer.cornerRadius = 15.0;
        _queueBtn.layer.cornerCurve = kCACornerCurveContinuous;
        _queueBtn.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        _queueBtn.titleLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
        [_queueBtn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_queueBtn addTarget:self action:@selector(addQueueTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_queueBtn];

        [_coverView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.contentView).offset(SPMarginHorizontal);
            make.centerY.equalTo(self.contentView);
            make.size.mas_equalTo(CGSizeMake(44, 44));
        }];
        [_queueBtn mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.contentView).offset(-SPMarginHorizontal);
            make.centerY.equalTo(self.contentView);
            make.height.mas_equalTo(30);
            // Reserve both titles so the track text stays put when queue state changes.
            NSDictionary *font = @{NSFontAttributeName: self.queueBtn.titleLabel.font};
            CGFloat width = MAX([SPText(@"+ 点歌") sizeWithAttributes:font].width,
                                [SPText(@"已点 ✓") sizeWithAttributes:font].width);
            make.width.mas_greaterThanOrEqualTo(MAX(64, ceil(width) + 20));
        }];
        [_playNowBtn mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.queueBtn.mas_left).offset(-8);
            make.centerY.equalTo(self.contentView);
            make.size.mas_equalTo(CGSizeMake(30, 30));
        }];
        [_titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.coverView).offset(3);
            make.left.equalTo(self.coverView.mas_right).offset(12);
            make.right.equalTo(self.playNowBtn.mas_left).offset(-10);
        }];
        [_artistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self.titleLabel.mas_bottom).offset(3);
            make.left.right.equalTo(self.titleLabel);
        }];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self updateQueueButtonStyle];
    }
}

- (void)updateQueueButtonStyle {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *blue = [SPTheme.socialBlueColor resolvedColorWithTraitCollection:tc];
    UIColor *accent = [SPTheme.accentColor resolvedColorWithTraitCollection:tc];
    if (self.isQueuedState) {
        [self.queueBtn setTitle:SPText(@"已点 ✓") forState:UIControlStateNormal];
        [self.queueBtn setTitleColor:SPTheme.accentColor forState:UIControlStateNormal];
        self.queueBtn.backgroundColor = [accent colorWithAlphaComponent:(isLight ? 0.12 : 0.16)];
        self.queueBtn.layer.borderColor = [accent colorWithAlphaComponent:0.35].CGColor;
    } else {
        [self.queueBtn setTitle:SPText(@"+ 点歌") forState:UIControlStateNormal];
        [self.queueBtn setTitleColor:blue forState:UIControlStateNormal];
        self.queueBtn.backgroundColor = [blue colorWithAlphaComponent:(isLight ? 0.10 : 0.14)];
        self.queueBtn.layer.borderColor = [blue colorWithAlphaComponent:0.32].CGColor;
    }
}

- (void)configureWithTrack:(SPTrack *)track canPlayNow:(BOOL)canPlayNow alreadyQueued:(BOOL)queued {
    [self.coverView sp_setImageWithURLString:track.coverURL placeholderColor:SPTheme.highlightColor];
    self.titleLabel.text = track.name ?: SPText(@"未知歌曲");
    self.artistLabel.text = [track artistNames];
    self.playNowBtn.hidden = !canPlayNow;
    self.isQueuedState = queued;
    [self updateQueueButtonStyle];
}

- (void)playNowTapped { if (self.onPlayNow) self.onPlayNow(); }
- (void)addQueueTapped { if (self.onAddQueue) self.onAddQueue(); }

@end

#pragma mark - SPRoomSongPickerSheet

@interface SPRoomSongPickerSheet () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIView *searchBox;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) SPScaleButton *clearBtn;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *sectionCaption;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;

@property (nonatomic, copy) NSArray<SPTrack *> *tracks;
@property (nonatomic, strong) NSMutableSet<NSString *> *queuedTrackIds;
@property (nonatomic, strong, nullable) NSTimer *debounceTimer;
@property (nonatomic, assign) NSUInteger searchTicket;
@end

@implementation SPRoomSongPickerSheet

+ (void)presentFromViewController:(UIViewController *)presentingVC {
    if (!presentingVC) return;
    SPRoomSongPickerSheet *vc = [SPRoomSongPickerSheet new];
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = vc.sheetPresentationController;
        if (sheet) {
            sheet.detents = @[UISheetPresentationControllerDetent.largeDetent, UISheetPresentationControllerDetent.mediumDetent];
            sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
            sheet.prefersGrabberVisible = YES;
            sheet.preferredCornerRadius = 24.0;
        }
    }
    [presentingVC presentViewController:vc animated:YES completion:nil];
}

- (void)dealloc {
    [self.debounceTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = SPTheme.interfaceStyle;
    self.view.backgroundColor = SPTheme.backgroundColor;
    _tracks = @[];
    _queuedTrackIds = [NSMutableSet set];
    for (SPSocialRoomQueueItem *q in [SPSocialManager shared].activeRoom.queue) {
        if (q.track.identifier.length > 0) [_queuedTrackIds addObject:q.track.identifier];
    }
    [self setupViews];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refreshSearchBoxBorder)
                                                 name:SPThemeDidChangeNotification
                                               object:nil];
    [self loadDefaultSuggestions];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshSearchBoxBorder];
        [self.tableView reloadData];
    }
}

- (void)refreshSearchBoxBorder {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL focused = self.searchField.isFirstResponder;
    self.searchBox.layer.borderWidth = focused ? 1.5 : (1.0 / UIScreen.mainScreen.scale);
    self.searchBox.layer.borderColor = [(focused ? SPTheme.socialBlueColor : SPTheme.separatorColor) resolvedColorWithTraitCollection:tc].CGColor;
}

- (void)textFieldDidBeginEditing:(UITextField *)textField { [self refreshSearchBoxBorder]; }
- (void)textFieldDidEndEditing:(UITextField *)textField { [self refreshSearchBoxBorder]; }

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.searchField becomeFirstResponder];
}

- (void)setupViews {
    UILabel *titleLabel = [UILabel new];
    titleLabel.text = SPText(@"点歌 / 切歌");
    titleLabel.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
    titleLabel.textColor = SPTheme.textPrimaryColor;
    [self.view addSubview:titleLabel];

    SPScaleButton *closeBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [closeBtn sp_setSymbol:@"xmark" size:14 weight:UIImageSymbolWeightBold animated:NO];
    closeBtn.tintColor = SPTheme.textSecondaryColor;
    closeBtn.backgroundColor = SPTheme.highlightColor;
    closeBtn.layer.cornerRadius = 15.0;
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    UIView *searchBox = [UIView new];
    searchBox.backgroundColor = SPTheme.elevatedColor;
    searchBox.layer.cornerRadius = SPRadiusSM;
    searchBox.layer.cornerCurve = kCACornerCurveContinuous;
    searchBox.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    searchBox.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self.view]].CGColor;
    _searchBox = searchBox;
    [self.view addSubview:searchBox];

    UIImageView *searchIcon = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"magnifyingglass" size:15 weight:UIImageSymbolWeightMedium]];
    searchIcon.tintColor = SPTheme.socialBlueColor;
    [searchBox addSubview:searchIcon];

    _searchField = [UITextField new];
    _searchField.placeholder = SPText(@"输入歌名或歌手，实时搜索曲库...");
    _searchField.font = [SPTheme fontOfSize:15 weight:UIFontWeightRegular];
    _searchField.textColor = SPTheme.textPrimaryColor;
    _searchField.tintColor = SPTheme.socialBlueColor;
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchField.delegate = self;
    [_searchField addTarget:self action:@selector(searchTextChanged) forControlEvents:UIControlEventEditingChanged];
    [searchBox addSubview:_searchField];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = SPTheme.socialBlueColor;
    _spinner.hidesWhenStopped = YES;
    [searchBox addSubview:_spinner];

    _clearBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_clearBtn sp_setSymbol:@"xmark.circle.fill" size:16 weight:UIImageSymbolWeightRegular animated:NO];
    _clearBtn.tintColor = SPTheme.textTertiaryColor;
    _clearBtn.hidden = YES;
    [_clearBtn addTarget:self action:@selector(clearSearchTapped) forControlEvents:UIControlEventTouchUpInside];
    [searchBox addSubview:_clearBtn];

    _sectionCaption = [UILabel new];
    _sectionCaption.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
    _sectionCaption.textColor = SPTheme.textSecondaryColor;
    [self.view addSubview:_sectionCaption];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorColor = SPTheme.separatorColor;
    _tableView.separatorInset = UIEdgeInsetsMake(0, 72, 0, SPMarginHorizontal);
    if (@available(iOS 15.0, *)) {
        _tableView.sectionHeaderTopPadding = 0;
    }
    _tableView.contentInset = UIEdgeInsetsMake(0, 0, 20, 0);
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _tableView.rowHeight = 62.0;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPRoomPickerTrackCell.class forCellReuseIdentifier:[SPRoomPickerTrackCell reuseId]];
    [self.view addSubview:_tableView];

    _emptyLabel = [UILabel new];
    _emptyLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    _emptyLabel.textColor = SPTheme.textSecondaryColor;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];

    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(18);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
    }];
    [closeBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
        make.centerY.equalTo(titleLabel);
        make.size.mas_equalTo(CGSizeMake(30, 30));
    }];
    [searchBox mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(titleLabel.mas_bottom).offset(14);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
        make.height.mas_equalTo(44);
    }];
    [searchIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(searchBox).offset(13);
        make.centerY.equalTo(searchBox);
        make.size.mas_equalTo(CGSizeMake(16, 16));
    }];
    [_clearBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(searchBox).offset(-8);
        make.centerY.equalTo(searchBox);
        make.size.mas_equalTo(CGSizeMake(30, 30));
    }];
    [_spinner mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.clearBtn.mas_left).offset(-4);
        make.centerY.equalTo(searchBox);
    }];
    [_searchField mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(searchIcon.mas_right).offset(9);
        make.right.equalTo(self.spinner.mas_left).offset(-6);
        make.top.bottom.equalTo(searchBox);
    }];
    [_sectionCaption mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(searchBox.mas_bottom).offset(14);
        make.left.equalTo(self.view).offset(SPMarginHorizontal);
        make.right.equalTo(self.view).offset(-SPMarginHorizontal);
    }];
    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.sectionCaption.mas_bottom).offset(8);
        make.left.right.bottom.equalTo(self.view);
    }];
    [_emptyLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.tableView);
        make.top.equalTo(self.tableView).offset(64);
        make.left.equalTo(self.view).offset(36);
        make.right.equalTo(self.view).offset(-36);
    }];
}

#pragma mark - Suggestions & Debounced Search

- (void)loadDefaultSuggestions {
    NSMutableArray<SPTrack *> *pool = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (SPTrack *t in [[SPHistoryStore shared] recentTracks]) {
        if (t.identifier.length > 0 && ![seen containsObject:t.identifier]) {
            [seen addObject:t.identifier];
            [pool addObject:t];
        }
    }
    for (SPTrack *t in [[SPLibraryStore shared] likedTracks]) {
        if (t.identifier.length > 0 && ![seen containsObject:t.identifier]) {
            [seen addObject:t.identifier];
            [pool addObject:t];
        }
        if (pool.count >= 24) break;
    }

    self.tracks = pool;
    self.sectionCaption.text = pool.count > 0 ? SPText(@"最近播放与我的喜欢") : SPText(@"搜索网易云曲库");
    self.emptyLabel.text = SPText(@"输入歌名、歌手或专辑名即可实时点歌");
    self.emptyLabel.hidden = (pool.count > 0);
    [self.tableView reloadData];
}

- (void)searchTextChanged {
    NSString *kw = [self.searchField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    self.clearBtn.hidden = (kw.length == 0);
    [self.debounceTimer invalidate];
    if (kw.length == 0) {
        [self.spinner stopAnimating];
        [self loadDefaultSuggestions];
        return;
    }
    __weak typeof(self) weakSelf = self;
    self.debounceTimer = [NSTimer scheduledTimerWithTimeInterval:0.32 repeats:NO block:^(NSTimer *timer) {
        [weakSelf executeSearchWithKeyword:kw];
    }];
}

- (void)executeSearchWithKeyword:(NSString *)keyword {
    if (keyword.length == 0) return;
    self.searchTicket += 1;
    NSUInteger ticket = self.searchTicket;
    [self.spinner startAnimating];
    self.sectionCaption.text = [NSString stringWithFormat:SPText(@"搜索「%@」"), keyword];

    __weak typeof(self) weakSelf = self;
    [[SPMusicRepository shared] searchWithKeyword:keyword completion:^(SPSearchResult *result, NSError *err) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.searchTicket != ticket) return;
        [strongSelf.spinner stopAnimating];
        NSArray<SPTrack *> *hits = (!err && result.tracks.count > 0) ? result.tracks : @[];
        strongSelf.tracks = hits;
        strongSelf.emptyLabel.text = SPText(@"未找到匹配歌曲，换个关键词试试");
        strongSelf.emptyLabel.hidden = (hits.count > 0);
        [strongSelf.tableView reloadData];
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self.debounceTimer invalidate];
    NSString *kw = [textField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length > 0) {
        [self executeSearchWithKeyword:kw];
    }
    [textField resignFirstResponder];
    return YES;
}

- (void)clearSearchTapped {
    [SPHaptics light];
    self.searchField.text = @"";
    [self searchTextChanged];
}

- (void)closeTapped {
    [SPHaptics light];
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.tracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SPRoomPickerTrackCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPRoomPickerTrackCell reuseId] forIndexPath:indexPath];
    SPTrack *track = self.tracks[indexPath.row];
    BOOL canCtrl = [SPSocialManager shared].canControlActiveRoom;
    BOOL queued = (track.identifier.length > 0 && [self.queuedTrackIds containsObject:track.identifier]);
    [cell configureWithTrack:track canPlayNow:canCtrl alreadyQueued:queued];

    __weak typeof(self) weakSelf = self;
    cell.onPlayNow = ^{
        [SPHaptics medium];
        [[SPSocialManager shared] roomSwitchToTrack:track completion:^(NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: SPText(@"切歌失败")];
            } else {
                [SPToast showMessage:[NSString stringWithFormat:SPText(@"房间已切歌至「%@」"), track.name]];
                [weakSelf dismissViewControllerAnimated:YES completion:nil];
            }
        }];
    };
    cell.onAddQueue = ^{
        [SPHaptics light];
        SPSocialManager *mgr = [SPSocialManager shared];
        if (mgr.canControlActiveRoom && !mgr.activeRoom.currentTrack) {
            [mgr roomSwitchToTrack:track completion:^(NSError *err) {
                if (err) {
                    [SPToast showMessage:err.localizedDescription ?: SPText(@"播放失败")];
                } else {
                    [SPToast showMessage:[NSString stringWithFormat:SPText(@"开始同步播放「%@」"), track.name]];
                    [weakSelf dismissViewControllerAnimated:YES completion:nil];
                }
            }];
            return;
        }
        [mgr roomAddTrackToQueue:track completion:^(NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: SPText(@"点歌失败")];
            } else {
                if (track.identifier.length > 0) [weakSelf.queuedTrackIds addObject:track.identifier];
                [weakSelf.tableView reloadData];
                [SPToast showMessage:[NSString stringWithFormat:SPText(@"已将「%@」加入共享队列"), track.name]];
            }
        }];
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SPTrack *track = self.tracks[indexPath.row];
    SPSocialManager *mgr = [SPSocialManager shared];
    [SPHaptics medium];
    if (mgr.canControlActiveRoom && !mgr.activeRoom.currentTrack) {
        [mgr roomSwitchToTrack:track completion:^(NSError *err) {
            if (!err) {
                [SPToast showMessage:[NSString stringWithFormat:SPText(@"开始同步播放「%@」"), track.name]];
                [self dismissViewControllerAnimated:YES completion:nil];
            }
        }];
    } else {
        [mgr roomAddTrackToQueue:track completion:^(NSError *err) {
            if (!err) {
                if (track.identifier.length > 0) [self.queuedTrackIds addObject:track.identifier];
                [self.tableView reloadData];
                [SPToast showMessage:[NSString stringWithFormat:SPText(@"已将「%@」加入共享队列"), track.name]];
            } else {
                [SPToast showMessage:err.localizedDescription ?: SPText(@"点歌失败")];
            }
        }];
    }
}

@end
