//
//  SPStatusEditorSheet.m
//  Spotify
//
//  极简克制的个人状态底部悬浮卡片：顶部取消/保存 + 表情与单行输入 + 纯净表情行 + 轻量忙碌/定时栏。
//

#import "SPStatusEditorSheet.h"
#import "SPSocialAPIClient.h"
#import "SPSocialManager.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"
#import "SPToast.h"

@interface SPStatusEditorSheet () <UITextFieldDelegate>
@property (nonatomic, strong, nullable) SPSocialStatus *initialStatus;
@property (nonatomic, copy) NSString *selectedEmoji;
@property (nonatomic, assign) BOOL isBusySelected;
@property (nonatomic, assign) NSInteger clearIndex;
@property (nonatomic, copy) NSArray<NSString *> *emojis;
@property (nonatomic, copy) NSArray<NSString *> *clearKeys;
@property (nonatomic, copy) NSArray<NSString *> *clearTitles;

@property (nonatomic, strong) UIView *backdropView;
@property (nonatomic, strong) UIView *sheetView;
@property (nonatomic, strong) MASConstraint *sheetBottomConstraint;
@property (nonatomic, strong) UIView *inputBox;
@property (nonatomic, strong) UILabel *emojiPreviewLabel;
@property (nonatomic, strong) UITextField *statusField;
@property (nonatomic, strong) NSMutableArray<SPScaleButton *> *emojiButtons;
@property (nonatomic, strong) SPScaleButton *busyChip;
@property (nonatomic, strong) SPScaleButton *clearAfterBtn;
@property (nonatomic, assign) BOOL hasAnimatedIn;
@property (nonatomic, assign) BOOL isDismissing;
@end

@implementation SPStatusEditorSheet

+ (void)presentFrom:(UIViewController *)vc
      currentStatus:(nullable SPSocialStatus *)currentStatus
         completion:(void (^ _Nullable)(SPSocialStatus * _Nullable))completion {
    SPStatusEditorSheet *sheet = [SPStatusEditorSheet new];
    sheet.initialStatus = currentStatus;
    sheet.onStatusSaved = completion;
    sheet.modalPresentationStyle = UIModalPresentationOverFullScreen;

    UIViewController *presenter = vc.view.window.rootViewController ?: vc;
    while (presenter.presentedViewController) {
        presenter = presenter.presentedViewController;
    }
    [presenter presentViewController:sheet animated:NO completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.overrideUserInterfaceStyle = SPTheme.interfaceStyle;

    _emojis = @[@"🎧", @"💻", @"☕", @"🌙", @"✨", @"☁️"];
    _clearKeys = @[@"never", @"30m", @"1h", @"4h", @"today", @"week"];
    _clearTitles = @[NSLocalizedString(@"不自动清除", nil), NSLocalizedString(@"30 分钟后清除", nil), NSLocalizedString(@"1 小时后清除", nil), NSLocalizedString(@"4 小时后清除", nil), NSLocalizedString(@"今日结束清除", nil), NSLocalizedString(@"本周后清除", nil)];
    _selectedEmoji = self.initialStatus.emoji.length > 0 ? self.initialStatus.emoji : @"🎧";
    _isBusySelected = self.initialStatus.isBusy;
    _clearIndex = 0;
    _emojiButtons = [NSMutableArray array];

    _backdropView = [UIView new];
    _backdropView.alpha = 0.0;
    [_backdropView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissSheet)]];
    [self.view addSubview:_backdropView];
    [_backdropView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.view);
    }];

    _sheetView = [UIView new];
    _sheetView.backgroundColor = SPTheme.elevatedColor;
    _sheetView.layer.cornerRadius = SPRadiusLG;
    _sheetView.layer.cornerCurve = kCACornerCurveContinuous;
    _sheetView.layer.shadowColor = UIColor.blackColor.CGColor;
    _sheetView.layer.shadowOffset = CGSizeMake(0, 10);
    _sheetView.layer.shadowRadius = 28.0;
    _sheetView.alpha = 0.0;
    [_sheetView addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)]];
    [self.view addSubview:_sheetView];

    UIView *grabber = [UIView new];
    grabber.backgroundColor = SPTheme.separatorColor;
    grabber.layer.cornerRadius = 2.0;
    [_sheetView addSubview:grabber];

    // 1. 极简顶部导航行（取消 / 个人状态 / 保存），告别底部臃肿双按钮
    UIView *headerRow = [UIView new];
    SPScaleButton *cancelBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [cancelBtn setTitle:NSLocalizedString(@"取消", nil) forState:UIControlStateNormal];
    [cancelBtn setTitleColor:SPTheme.textSecondaryColor forState:UIControlStateNormal];
    cancelBtn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
    [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = NSLocalizedString(@"个人状态", nil);
    titleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    titleLabel.textColor = SPTheme.textPrimaryColor;

    SPScaleButton *saveBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [saveBtn setTitle:NSLocalizedString(@"保存", nil) forState:UIControlStateNormal];
    [saveBtn setTitleColor:SPTheme.socialBlueColor forState:UIControlStateNormal];
    saveBtn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    [saveBtn addTarget:self action:@selector(saveTapped) forControlEvents:UIControlEventTouchUpInside];

    [headerRow addSubview:cancelBtn];
    [headerRow addSubview:titleLabel];
    [headerRow addSubview:saveBtn];
    [headerRow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(32);
    }];
    [cancelBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.centerY.equalTo(headerRow);
    }];
    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(headerRow);
    }];
    [saveBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.centerY.equalTo(headerRow);
    }];

    // 2. 核心单行输入槽（大呼吸感留白）
    _inputBox = [UIView new];
    _inputBox.backgroundColor = SPTheme.highlightColor;
    _inputBox.layer.cornerRadius = SPRadiusSM;
    _inputBox.layer.cornerCurve = kCACornerCurveContinuous;
    _inputBox.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;

    _emojiPreviewLabel = [UILabel new];
    _emojiPreviewLabel.text = _selectedEmoji;
    _emojiPreviewLabel.font = [UIFont systemFontOfSize:24];
    _emojiPreviewLabel.textAlignment = NSTextAlignmentCenter;
    [_inputBox addSubview:_emojiPreviewLabel];

    _statusField = [UITextField new];
    _statusField.text = self.initialStatus.text;
    _statusField.placeholder = NSLocalizedString(@"写一句此刻的状态...", nil);
    _statusField.font = [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
    _statusField.textColor = SPTheme.textPrimaryColor;
    _statusField.tintColor = SPTheme.socialBlueColor;
    _statusField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _statusField.returnKeyType = UIReturnKeyDone;
    _statusField.delegate = self;
    [_inputBox addSubview:_statusField];

    [_emojiPreviewLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.inputBox).offset(10);
        make.centerY.equalTo(self.inputBox);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [_statusField mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.emojiPreviewLabel.mas_right).offset(6);
        make.right.equalTo(self.inputBox).offset(-12);
        make.top.bottom.equalTo(self.inputBox);
        make.height.mas_equalTo(52);
    }];

    // 3. 一行极简纯 Emoji 圆钮（无喧闹文案芯片与边框堆砌）
    UIStackView *emojiRow = [UIStackView new];
    emojiRow.axis = UILayoutConstraintAxisHorizontal;
    emojiRow.distribution = UIStackViewDistributionEqualSpacing;
    emojiRow.alignment = UIStackViewAlignmentCenter;
    for (NSInteger i = 0; i < (NSInteger)self.emojis.count; i++) {
        SPScaleButton *btn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
        btn.tag = i;
        btn.layer.cornerRadius = 20.0;
        btn.layer.cornerCurve = kCACornerCurveCircular;
        [btn setTitle:self.emojis[i] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:21];
        [btn addTarget:self action:@selector(emojiTapped:) forControlEvents:UIControlEventTouchUpInside];
        [btn mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(40, 40));
        }];
        [self.emojiButtons addObject:btn];
        [emojiRow addArrangedSubview:btn];
    }

    // 4. 极轻细线 + 紧凑单行选项栏（左：忙碌小胶囊，右：自动清除循环按钮）
    UIView *hairline = [UIView new];
    hairline.backgroundColor = SPTheme.separatorColor;
    [hairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];

    UIView *metaRow = [UIView new];
    _busyChip = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _busyChip.layer.cornerRadius = 15.0;
    _busyChip.layer.cornerCurve = kCACornerCurveContinuous;
    UIButtonConfiguration *busyCfg = [UIButtonConfiguration plainButtonConfiguration];
    busyCfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 12, 0, 12);
    busyCfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *d = [incoming mutableCopy];
        d[NSFontAttributeName] = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
        return d;
    };
    _busyChip.configuration = busyCfg;
    [_busyChip addTarget:self action:@selector(busyToggled) forControlEvents:UIControlEventTouchUpInside];
    [metaRow addSubview:_busyChip];

    _clearAfterBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    _clearAfterBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    [_clearAfterBtn setTitleColor:SPTheme.textSecondaryColor forState:UIControlStateNormal];
    [_clearAfterBtn addTarget:self action:@selector(cycleClearAfter) forControlEvents:UIControlEventTouchUpInside];
    [metaRow addSubview:_clearAfterBtn];

    [metaRow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(34);
    }];
    [_busyChip mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.centerY.equalTo(metaRow);
        make.height.mas_equalTo(30);
    }];
    [_clearAfterBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.centerY.equalTo(metaRow);
        make.height.mas_equalTo(30);
    }];

    NSMutableArray<UIView *> *rows = [@[headerRow, _inputBox, emojiRow, hairline, metaRow] mutableCopy];
    BOOL hadStatus = (self.initialStatus && (self.initialStatus.emoji.length > 0 || self.initialStatus.text.length > 0 || self.initialStatus.isBusy));
    if (hadStatus) {
        SPScaleButton *clearLink = [SPScaleButton buttonWithType:UIButtonTypeSystem];
        [clearLink setTitle:NSLocalizedString(@"清除当前状态", nil) forState:UIControlStateNormal];
        [clearLink setTitleColor:SPTheme.dangerColor forState:UIControlStateNormal];
        clearLink.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
        [clearLink addTarget:self action:@selector(clearTapped) forControlEvents:UIControlEventTouchUpInside];
        [clearLink mas_makeConstraints:^(MASConstraintMaker *make) {
            make.height.mas_equalTo(28);
        }];
        [rows addObject:clearLink];
    }

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:rows];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    [stack setCustomSpacing:12 afterView:hairline];
    if (hadStatus) {
        [stack setCustomSpacing:8 afterView:metaRow];
    }
    [_sheetView addSubview:stack];

    [_sheetView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.view).offset(10);
        make.right.equalTo(self.view).offset(-10);
        self.sheetBottomConstraint = make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideBottom).offset(-8);
    }];
    [grabber mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.sheetView).offset(10);
        make.centerX.equalTo(self.sheetView);
        make.size.mas_equalTo(CGSizeMake(36, 4));
    }];
    [stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(grabber.mas_bottom).offset(12);
        make.left.equalTo(self.sheetView).offset(18);
        make.right.equalTo(self.sheetView).offset(-18);
        make.bottom.equalTo(self.sheetView).offset(-16);
    }];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChange:)
                                                 name:UIKeyboardWillChangeFrameNotification
                                               object:nil];
    [self refreshVisualState];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshVisualState];
    }
}

- (void)refreshVisualState {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.backdropView.backgroundColor = [UIColor colorWithWhite:0 alpha:(isLight ? 0.34 : 0.56)];
    self.sheetView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.sheetView.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.sheetView.layer.shadowOpacity = isLight ? 0.16f : 0.42f;

    BOOL focused = self.statusField.isFirstResponder;
    self.inputBox.layer.borderWidth = focused ? 1.5 : (1.0 / UIScreen.mainScreen.scale);
    self.inputBox.layer.borderColor = [(focused ? SPTheme.socialBlueColor : SPTheme.separatorColor) resolvedColorWithTraitCollection:tc].CGColor;

    self.emojiPreviewLabel.text = self.selectedEmoji;
    for (NSInteger i = 0; i < (NSInteger)self.emojiButtons.count; i++) {
        BOOL active = [self.emojis[i] isEqualToString:self.selectedEmoji];
        SPScaleButton *b = self.emojiButtons[i];
        b.backgroundColor = active ? [SPTheme.socialBlueColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
    }

    if (self.isBusySelected) {
        [self.busyChip setTitle:NSLocalizedString(@"● 忙碌中", nil) forState:UIControlStateNormal];
        [self.busyChip setTitleColor:SPTheme.socialAmberColor forState:UIControlStateNormal];
        self.busyChip.backgroundColor = [SPTheme.socialAmberColor colorWithAlphaComponent:0.16];
    } else {
        [self.busyChip setTitle:NSLocalizedString(@"○ 忙碌", nil) forState:UIControlStateNormal];
        [self.busyChip setTitleColor:SPTheme.textSecondaryColor forState:UIControlStateNormal];
        self.busyChip.backgroundColor = SPTheme.highlightColor;
    }

    NSString *clearTxt = [NSString stringWithFormat:@"%@ ▾", self.clearTitles[self.clearIndex]];
    [self.clearAfterBtn setTitle:clearTxt forState:UIControlStateNormal];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.hasAnimatedIn) return;
    self.hasAnimatedIn = YES;
    self.sheetView.transform = CGAffineTransformMakeTranslation(0, 44);
    [UIView animateWithDuration:0.30 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0.2 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.backdropView.alpha = 1.0;
        self.sheetView.alpha = 1.0;
        self.sheetView.transform = CGAffineTransformIdentity;
    } completion:nil];
}

#pragma mark - Actions

- (void)emojiTapped:(SPScaleButton *)sender {
    [SPHaptics selection];
    if (sender.tag >= 0 && sender.tag < (NSInteger)self.emojis.count) {
        self.selectedEmoji = self.emojis[sender.tag];
        [self refreshVisualState];
    }
}

- (void)busyToggled {
    [SPHaptics selection];
    self.isBusySelected = !self.isBusySelected;
    [self refreshVisualState];
}

- (void)cycleClearAfter {
    [SPHaptics selection];
    self.clearIndex = (self.clearIndex + 1) % (NSInteger)self.clearKeys.count;
    [self refreshVisualState];
}

- (void)saveTapped {
    [SPHaptics medium];
    NSString *text = [self.statusField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    if (text.length > 80) text = [text substringToIndex:80];
    NSString *clearAfter = self.clearKeys[self.clearIndex];

    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] updateStatusEmoji:self.selectedEmoji
                                             text:text
                                           isBusy:self.isBusySelected
                                       clearAfter:clearAfter
                                       completion:^(SPSocialStatus *status, NSError *error) {
        if (error) {
            [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"保存状态失败", nil)];
            return;
        }
        [[SPSocialManager shared] refreshProfileAndCounts:nil];
        [SPToast showMessage:NSLocalizedString(@"个人状态已更新", nil)];
        void (^cb)(SPSocialStatus *) = weakSelf.onStatusSaved;
        [weakSelf dismissWithCompletion:^{
            if (cb) cb(status);
        }];
    }];
}

- (void)clearTapped {
    [SPHaptics light];
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] clearStatusWithCompletion:^(BOOL success, NSError *error) {
        if (error) {
            [SPToast showMessage:error.localizedDescription ?: NSLocalizedString(@"清除状态失败", nil)];
            return;
        }
        [[SPSocialManager shared] refreshProfileAndCounts:nil];
        [SPToast showMessage:NSLocalizedString(@"已清除个人状态", nil)];
        void (^cb)(SPSocialStatus *) = weakSelf.onStatusSaved;
        [weakSelf dismissWithCompletion:^{
            if (cb) cb(nil);
        }];
    }];
}

- (void)textFieldDidBeginEditing:(UITextField *)textField { [self refreshVisualState]; }
- (void)textFieldDidEndEditing:(UITextField *)textField { [self refreshVisualState]; }

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self saveTapped];
    return YES;
}

- (void)keyboardWillChange:(NSNotification *)note {
    CGRect endFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    NSTimeInterval dur = [note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    CGRect local = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0.0, CGRectGetHeight(self.view.bounds) - CGRectGetMinY(local));
    CGFloat offset = overlap > self.view.safeAreaInsets.bottom ? -(overlap - self.view.safeAreaInsets.bottom + 10.0) : -8.0;
    [self.sheetBottomConstraint setOffset:offset];
    [UIView animateWithDuration:(dur > 0 ? dur : 0.25) animations:^{
        [self.view layoutIfNeeded];
    }];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.view];
    CGPoint v = [pan velocityInView:self.view];
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.sheetView.transform = CGAffineTransformMakeTranslation(0, t.y >= 0 ? t.y : t.y * 0.14);
        self.backdropView.alpha = 1.0 - MIN(MAX(t.y / 180.0, 0.0), 1.0) * 0.45;
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (t.y > 68 || v.y > 650) {
            [self dismissSheet];
        } else {
            [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
                self.sheetView.transform = CGAffineTransformIdentity;
                self.backdropView.alpha = 1.0;
            } completion:nil];
        }
    }
}

- (void)dismissSheet { [self dismissWithCompletion:nil]; }

- (void)dismissWithCompletion:(void (^ _Nullable)(void))completion {
    if (self.isDismissing) return;
    self.isDismissing = YES;
    [self.view endEditing:YES];
    [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.backdropView.alpha = 0.0;
        self.sheetView.alpha = 0.0;
        self.sheetView.transform = CGAffineTransformMakeTranslation(0, 28);
    } completion:^(BOOL finished) {
        [self dismissViewControllerAnimated:NO completion:completion];
    }];
}

@end
