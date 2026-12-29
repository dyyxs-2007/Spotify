//
//  SPAuthViewController.m
//  Spotify
//

#import "SPAuthViewController.h"
#import "SPGradientView.h"
#import "SPScaleButton.h"
#import "SPAuthService.h"
#import "SPCloudAuthProvider.h"
#import "SPLocalAuthProvider.h"
#import "SPSocialAPIClient.h"
#import "SPBottomSheetController.h"
#import "SceneDelegate.h"
#import "SPHaptics.h"
#import "SPToast.h"

@interface SPAuthViewController () <UITextFieldDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, assign) SPAuthMode mode;
@property (nonatomic, assign) SPAuthPresentationContext context;

@property (nonatomic, strong) SPScaleButton *backButton;
@property (nonatomic, strong) UILabel *navTitleLabel;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;

@property (nonatomic, strong) UITextField *accountField;
@property (nonatomic, strong) UIView *accountBox;

@property (nonatomic, strong) UIView *codeGroup;
@property (nonatomic, strong) UITextField *codeField;
@property (nonatomic, strong) UIView *codeBox;
@property (nonatomic, strong) SPScaleButton *sendCodeButton;
@property (nonatomic, strong) SPScaleButton *codeHintButton;
@property (nonatomic, copy, nullable) NSString *lastDebugCode;

@property (nonatomic, strong) UIView *passwordGroup;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UIView *passwordBox;
@property (nonatomic, strong) SPScaleButton *eyeButton;
@property (nonatomic, strong) UIView *forgotRow;
@property (nonatomic, strong) UIView *strengthContainer;
@property (nonatomic, copy) NSArray<UIView *> *strengthBars;
@property (nonatomic, strong) UILabel *strengthLabel;

@property (nonatomic, strong) UIView *nicknameGroup;
@property (nonatomic, strong) UITextField *nicknameField;

@property (nonatomic, strong) UIView *securityGroup;
@property (nonatomic, strong) SPScaleButton *securityQuestionBtn;
@property (nonatomic, strong) UILabel *securityQuestionLabel;
@property (nonatomic, strong) UIView *securityAnswerBox;
@property (nonatomic, strong) UITextField *securityAnswerField;
@property (nonatomic, copy, nullable) NSString *selectedSecurityQuestion;

@property (nonatomic, strong) UILabel *errorLabel;
@property (nonatomic, strong) SPScaleButton *submitButton;
@property (nonatomic, strong) UIActivityIndicatorView *submitSpinner;
@property (nonatomic, strong) SPScaleButton *switchModeButton;

@property (nonatomic, copy, nullable) NSString *prefilledAccount;
@property (nonatomic, strong, nullable) NSTimer *countdownTimer;
@property (nonatomic, strong, nullable) NSDate *countdownEndDate;
@property (nonatomic, assign) NSInteger countdownSeconds;
@property (nonatomic, assign) BOOL submitting;
@end

@implementation SPAuthViewController

- (instancetype)init {
    return [self initWithMode:SPAuthModePasswordLogin context:SPAuthPresentationContextModal];
}

- (instancetype)initWithMode:(SPAuthMode)mode context:(SPAuthPresentationContext)context {
    if (self = [super initWithNibName:nil bundle:nil]) {
        _mode = mode;
        _context = context;
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)dealloc {
    [self.countdownTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = SPTheme.surfaceDarkColor;
    [self setupViews];
    if (self.prefilledAccount.length > 0) {
        self.accountField.text = self.prefilledAccount;
    }
    [self registerKeyboardNotifications];
    [self configureForCurrentMode];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.accountField becomeFirstResponder];
}

- (void)setupViews {
    SPGradientView *ambient = [SPGradientView new];
    ambient.colors = @[[SPTheme.brandGreenColor colorWithAlphaComponent:0.055], SPTheme.surfaceDarkColor];
    ambient.locations = @[@0.0, @0.28];
    [self.view addSubview:ambient];

    // 简洁顶栏
    UIView *navBar = [UIView new];
    [self.view addSubview:navBar];

    SPScaleButton *backButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    _backButton = backButton;
    [backButton sp_setSymbol:@"chevron.left" size:19 weight:UIImageSymbolWeightSemibold animated:NO];
    backButton.tintColor = UIColor.whiteColor;
    [backButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:backButton];

    _navTitleLabel = [UILabel new];
    _navTitleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    _navTitleLabel.textColor = UIColor.whiteColor;
    [navBar addSubview:_navTitleLabel];

    _scrollView = [UIScrollView new];
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:_scrollView];

    _contentView = [UIView new];
    [_scrollView addSubview:_contentView];
    UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    dismissTap.cancelsTouchesInView = NO;
    dismissTap.delegate = self;
    [_contentView addGestureRecognizer:dismissTap];

    // 1. 账号组
    BOOL isCloudAuth = [[SPAuthService shared].provider isKindOfClass:SPCloudAuthProvider.class];
    _accountField = [self makeTextFieldWithPlaceholder:(isCloudAuth ? NSLocalizedString(@"如 alice_music 或 name@domain.com", nil) : NSLocalizedString(@"如 name@domain.com 或 13800138000", nil))
                                          keyboardType:UIKeyboardTypeEmailAddress
                                                secure:NO];
    _accountField.returnKeyType = UIReturnKeyNext;
    _accountBox = [self wrapField:_accountField trailingView:nil];
    UIView *accountGroup = [self fieldGroupWithTitle:(isCloudAuth ? NSLocalizedString(@"用户名或邮箱", nil) : NSLocalizedString(@"邮箱或手机号", nil))
                                             caption:(self.mode == SPAuthModeRegister
                                                      ? (isCloudAuth ? NSLocalizedString(@"全局唯一用户名（@handle），好友可通过它搜索并关注你", nil) : NSLocalizedString(@"我们将通过短信/邮件验证码校验账号安全性", nil))
                                                      : nil)
                                                 box:_accountBox];

    // 2. 验证码组
    _codeField = [self makeTextFieldWithPlaceholder:NSLocalizedString(@"输入 6 位数字验证码", nil)
                                       keyboardType:UIKeyboardTypeNumberPad
                                             secure:NO];
    _sendCodeButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_sendCodeButton setTitle:NSLocalizedString(@"获取验证码", nil) forState:UIControlStateNormal];
    _sendCodeButton.titleLabel.font = [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightSemibold];
    _sendCodeButton.tintColor = SPTheme.brandGreenColor;
    _sendCodeButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    [_sendCodeButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_sendCodeButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_sendCodeButton addTarget:self action:@selector(sendCodeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_sendCodeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.width.mas_greaterThanOrEqualTo(86);
        make.height.mas_equalTo(36);
    }];
    _codeBox = [self wrapField:_codeField trailingView:_sendCodeButton];
    _codeGroup = [self fieldGroupWithTitle:NSLocalizedString(@"验证码", nil) caption:nil box:_codeBox];

    _codeHintButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    _codeHintButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    _codeHintButton.titleLabel.font = [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightSemibold];
    [_codeHintButton setTitleColor:SPTheme.brandGreenColor forState:UIControlStateNormal];
    _codeHintButton.backgroundColor = [SPTheme.brandGreenColor colorWithAlphaComponent:0.12];
    _codeHintButton.layer.cornerRadius = 8;
    _codeHintButton.layer.cornerCurve = kCACornerCurveContinuous;
    _codeHintButton.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _codeHintButton.layer.borderColor = [SPTheme.brandGreenColor colorWithAlphaComponent:0.32].CGColor;
    _codeHintButton.hidden = YES;
    [_codeHintButton addTarget:self action:@selector(fillDebugCodeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_codeHintButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(34);
    }];

    // 3. 密码组 + 强度条
    _passwordField = [self makeTextFieldWithPlaceholder:NSLocalizedString(@"至少 8 位，包含字母与数字", nil)
                                            keyboardType:UIKeyboardTypeDefault
                                                  secure:YES];
    _passwordField.returnKeyType = (self.mode == SPAuthModeRegister) ? UIReturnKeyNext : UIReturnKeyDone;
    [_passwordField addTarget:self action:@selector(passwordChanged) forControlEvents:UIControlEventEditingChanged];

    _eyeButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [_eyeButton sp_setSymbol:@"eye.slash" size:17 weight:UIImageSymbolWeightRegular animated:NO];
    _eyeButton.tintColor = [UIColor colorWithWhite:1.0 alpha:0.62];
    [_eyeButton addTarget:self action:@selector(toggleSecureTapped) forControlEvents:UIControlEventTouchUpInside];
    [_eyeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(40, 40));
    }];
    _passwordBox = [self wrapField:_passwordField trailingView:_eyeButton];

    _strengthContainer = [UIView new];
    NSMutableArray *bars = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        UIView *bar = [UIView new];
        bar.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
        bar.layer.cornerRadius = 2;
        [bars addObject:bar];
    }
    _strengthBars = bars;
    UIStackView *barStack = [[UIStackView alloc] initWithArrangedSubviews:bars];
    barStack.axis = UILayoutConstraintAxisHorizontal;
    barStack.distribution = UIStackViewDistributionFillEqually;
    barStack.spacing = 6;
    [_strengthContainer addSubview:barStack];

    _strengthLabel = [UILabel new];
    _strengthLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
    _strengthLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    _strengthLabel.text = NSLocalizedString(@"密码至少 8 位且包含字母与数字", nil);
    [_strengthContainer addSubview:_strengthLabel];

    [barStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.strengthContainer);
        make.height.mas_equalTo(3.5);
    }];
    [_strengthLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(barStack.mas_bottom).offset(6);
        make.left.right.bottom.equalTo(self.strengthContainer);
    }];

    _passwordGroup = [self fieldGroupWithTitle:NSLocalizedString(@"密码", nil) caption:nil box:_passwordBox];

    // 忘记密码入口（仅云端账号登录模式展示）
    _forgotRow = [UIView new];
    SPScaleButton *forgotBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [forgotBtn setTitle:NSLocalizedString(@"忘记密码？", nil) forState:UIControlStateNormal];
    [forgotBtn setTitleColor:SPTheme.socialBlueColor forState:UIControlStateNormal];
    forgotBtn.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
    [forgotBtn addTarget:self action:@selector(forgotPasswordTapped) forControlEvents:UIControlEventTouchUpInside];
    [_forgotRow addSubview:forgotBtn];
    [forgotBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.bottom.right.equalTo(self.forgotRow);
        make.height.mas_equalTo(28);
    }];

    // 4. 昵称组
    _nicknameField = [self makeTextFieldWithPlaceholder:NSLocalizedString(@"将展示在你的个人主页", nil)
                                            keyboardType:UIKeyboardTypeDefault
                                                  secure:NO];
    _nicknameField.returnKeyType = UIReturnKeyDone;
    UIView *nicknameBox = [self wrapField:_nicknameField trailingView:nil];
    _nicknameGroup = [self fieldGroupWithTitle:NSLocalizedString(@"如何称呼你？（选填）", nil) caption:nil box:nicknameBox];

    // 5. 密保问题组（仅云端注册模式可选展开，彻底替代难记的随机防忘码）
    _securityGroup = [UIView new];
    UILabel *secTitle = [UILabel new];
    secTitle.text = NSLocalizedString(@"密保问题（找回密码用，选填）", nil);
    secTitle.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
    secTitle.textColor = UIColor.whiteColor;
    [_securityGroup addSubview:secTitle];

    _securityQuestionBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _securityQuestionBtn.backgroundColor = SPTheme.surfaceCardDarkColor;
    _securityQuestionBtn.layer.cornerRadius = SPRadiusSM;
    _securityQuestionBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _securityQuestionBtn.layer.borderWidth = 1.0;
    _securityQuestionBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    [_securityQuestionBtn addTarget:self action:@selector(pickSecurityQuestionTapped) forControlEvents:UIControlEventTouchUpInside];
    [_securityGroup addSubview:_securityQuestionBtn];

    _securityQuestionLabel = [UILabel new];
    _securityQuestionLabel.text = NSLocalizedString(@"轻触选择一个密保问题（忘记密码时秒级找回）", nil);
    _securityQuestionLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightRegular];
    _securityQuestionLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.45];
    _securityQuestionLabel.userInteractionEnabled = NO;
    [_securityQuestionBtn addSubview:_securityQuestionLabel];

    UIImageView *secChev = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"chevron.right" size:13 weight:UIImageSymbolWeightSemibold]];
    secChev.tintColor = [UIColor colorWithWhite:1.0 alpha:0.45];
    secChev.userInteractionEnabled = NO;
    [_securityQuestionBtn addSubview:secChev];

    _securityAnswerField = [self makeTextFieldWithPlaceholder:NSLocalizedString(@"输入你的密保答案（不区分大小写）", nil)
                                                 keyboardType:UIKeyboardTypeDefault
                                                       secure:NO];
    _securityAnswerField.returnKeyType = UIReturnKeyDone;
    _securityAnswerBox = [self wrapField:_securityAnswerField trailingView:nil];
    _securityAnswerBox.hidden = YES;

    UIStackView *secFields = [[UIStackView alloc] initWithArrangedSubviews:@[_securityQuestionBtn, _securityAnswerBox]];
    secFields.axis = UILayoutConstraintAxisVertical;
    secFields.spacing = 10;
    [_securityGroup addSubview:secFields];

    [_securityQuestionBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(52);
    }];
    [secChev mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.securityQuestionBtn).offset(-14);
        make.centerY.equalTo(self.securityQuestionBtn);
        make.size.mas_equalTo(CGSizeMake(10, 14));
    }];
    [_securityQuestionLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.securityQuestionBtn).offset(16);
        make.right.equalTo(secChev.mas_left).offset(-8);
        make.centerY.equalTo(self.securityQuestionBtn);
    }];
    [secTitle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.securityGroup);
    }];
    [secFields mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(secTitle.mas_bottom).offset(10);
        make.left.right.bottom.equalTo(self.securityGroup);
    }];

    _errorLabel = [UILabel new];
    _errorLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    _errorLabel.textColor = SPTheme.dangerSoftColor;
    _errorLabel.numberOfLines = 0;
    _errorLabel.hidden = YES;

    UIStackView *formStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        accountGroup, _codeGroup, _codeHintButton, _passwordGroup, _forgotRow, _strengthContainer, _nicknameGroup, _securityGroup, _errorLabel
    ]];
    formStack.axis = UILayoutConstraintAxisVertical;
    formStack.spacing = 22;
    [formStack setCustomSpacing:8 afterView:_codeGroup];
    [formStack setCustomSpacing:8 afterView:_passwordGroup];
    [_contentView addSubview:formStack];

    // 标志性白色胶囊按钮
    _submitButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _submitButton.backgroundColor = UIColor.whiteColor;
    _submitButton.layer.cornerRadius = 25;
    _submitButton.layer.cornerCurve = kCACornerCurveContinuous;
    [_submitButton setTitleColor:SPTheme.onAccentColor forState:UIControlStateNormal];
    _submitButton.titleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    [_submitButton addTarget:self action:@selector(submitTapped) forControlEvents:UIControlEventTouchUpInside];
    [_contentView addSubview:_submitButton];

    _submitSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _submitSpinner.color = SPTheme.onAccentColor;
    _submitSpinner.hidesWhenStopped = YES;
    _submitSpinner.userInteractionEnabled = NO;
    [_submitButton addSubview:_submitSpinner];

    _switchModeButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    _switchModeButton.titleLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightMedium];
    _switchModeButton.tintColor = [UIColor colorWithWhite:1.0 alpha:0.65];
    [_switchModeButton addTarget:self action:@selector(switchModeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_contentView addSubview:_switchModeButton];

    // Constraints
    [ambient mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.view);
    }];
    [navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(48);
    }];
    [backButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(navBar).offset(10);
        make.bottom.equalTo(navBar);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [_navTitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(navBar);
        make.centerY.equalTo(backButton);
    }];
    [_scrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(navBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
    [_contentView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.scrollView);
        make.width.equalTo(self.scrollView);
    }];
    [formStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.contentView).offset(24);
        make.left.equalTo(self.contentView).offset(24);
        make.right.equalTo(self.contentView).offset(-24);
    }];
    [_submitButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(formStack.mas_bottom).offset(34);
        make.centerX.equalTo(self.contentView);
        make.width.mas_equalTo(208);
        make.height.mas_equalTo(50);
    }];
    [_submitSpinner mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.submitButton);
    }];
    [_switchModeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.submitButton.mas_bottom).offset(18);
        make.centerX.equalTo(self.contentView);
        make.height.mas_equalTo(36);
        make.bottom.equalTo(self.contentView).offset(-32);
    }];
}

- (UIView *)fieldGroupWithTitle:(NSString *)title caption:(nullable NSString *)caption box:(UIView *)box {
    UIView *group = [UIView new];
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
    label.textColor = UIColor.whiteColor;
    [group addSubview:label];
    [group addSubview:box];

    [label mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(group);
    }];
    [box mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(label.mas_bottom).offset(10);
        make.left.right.equalTo(group);
        if (!caption.length) make.bottom.equalTo(group);
    }];

    if (caption.length > 0) {
        UILabel *capLabel = [UILabel new];
        capLabel.text = caption;
        capLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        capLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
        capLabel.numberOfLines = 0;
        [group addSubview:capLabel];
        [capLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(box.mas_bottom).offset(8);
            make.left.right.bottom.equalTo(group);
        }];
    }
    return group;
}

- (UITextField *)makeTextFieldWithPlaceholder:(NSString *)placeholder
                                 keyboardType:(UIKeyboardType)keyboardType
                                       secure:(BOOL)secure {
    UITextField *field = [UITextField new];
    field.textColor = UIColor.whiteColor;
    field.tintColor = SPTheme.brandGreenColor;
    field.font = [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
    field.keyboardType = keyboardType;
    field.secureTextEntry = secure;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.delegate = self;
    field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder
                                                                attributes:@{
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.35],
        NSFontAttributeName: [SPTheme fontOfSize:15 weight:UIFontWeightRegular],
    }];
    return field;
}

- (UIView *)wrapField:(UITextField *)field trailingView:(nullable UIView *)trailingView {
    UIView *box = [UIView new];
    box.backgroundColor = SPTheme.surfaceCardDarkColor;
    box.layer.cornerRadius = SPRadiusSM;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    box.layer.borderWidth = 1.0;
    box.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    [box addSubview:field];

    [box mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(52);
    }];

    if (trailingView) {
        [trailingView setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [trailingView setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [field setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [box addSubview:trailingView];
        [trailingView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(box).offset(-12);
            make.centerY.equalTo(box);
        }];
        [field mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(box).offset(16);
            make.right.equalTo(trailingView.mas_left).offset(-8);
            make.top.bottom.equalTo(box);
        }];
    } else {
        [field mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(box).offset(16);
            make.right.equalTo(box).offset(-16);
            make.top.bottom.equalTo(box);
        }];
    }
    return box;
}

- (void)configureForCurrentMode {
    BOOL isCloudAuth = [[SPAuthService shared].provider isKindOfClass:SPCloudAuthProvider.class];
    BOOL showCode = !isCloudAuth && (self.mode == SPAuthModeCodeLogin || self.mode == SPAuthModeRegister);
    BOOL showPassword = isCloudAuth || (self.mode == SPAuthModePasswordLogin || self.mode == SPAuthModeRegister);
    BOOL isRegister = (self.mode == SPAuthModeRegister);

    self.codeGroup.hidden = !showCode;
    if (!showCode) {
        self.codeHintButton.hidden = YES;
    }
    self.passwordGroup.hidden = !showPassword;
    self.forgotRow.hidden = !(isCloudAuth && !isRegister);
    self.strengthContainer.hidden = !isRegister;
    self.nicknameGroup.hidden = !isRegister;
    self.securityGroup.hidden = !(isCloudAuth && isRegister);

    if (self.mode == SPAuthModePasswordLogin || (isCloudAuth && self.mode == SPAuthModeCodeLogin)) {
        self.navTitleLabel.text = isCloudAuth ? NSLocalizedString(@"云端账号登录", nil) : NSLocalizedString(@"登录", nil);
        [self.submitButton setTitle:NSLocalizedString(@"登录", nil) forState:UIControlStateNormal];
        [self.switchModeButton setTitle:(isCloudAuth ? NSLocalizedString(@"还没有账号？去注册", nil) : NSLocalizedString(@"改用验证码登录", nil)) forState:UIControlStateNormal];
    } else if (self.mode == SPAuthModeCodeLogin) {
        self.navTitleLabel.text = NSLocalizedString(@"验证码登录", nil);
        [self.submitButton setTitle:NSLocalizedString(@"登录", nil) forState:UIControlStateNormal];
        [self.switchModeButton setTitle:NSLocalizedString(@"改用密码登录", nil) forState:UIControlStateNormal];
    } else {
        self.navTitleLabel.text = isCloudAuth ? NSLocalizedString(@"创建云端社交账号", nil) : NSLocalizedString(@"创建账号", nil);
        [self.submitButton setTitle:NSLocalizedString(@"创建账号", nil) forState:UIControlStateNormal];
        [self.switchModeButton setTitle:NSLocalizedString(@"已有账号？去登录", nil) forState:UIControlStateNormal];
    }
}

- (void)showError:(nullable NSString *)message {
    self.errorLabel.text = message;
    self.errorLabel.hidden = (message.length == 0);
}

#pragma mark - UITextFieldDelegate & Smooth Focus Transition

- (void)animateBox:(UIView *)box focused:(BOOL)focused {
    UIColor *targetBg = focused ? SPTheme.surfaceCardFocusedDarkColor : SPTheme.surfaceCardDarkColor;
    CGColorRef targetBorder = [UIColor colorWithWhite:1.0 alpha:(focused ? 0.60 : 0.16)].CGColor;
    CGFloat targetWidth = focused ? 1.25 : 1.0;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        box.backgroundColor = targetBg;
        box.layer.borderColor = targetBorder;
        box.layer.borderWidth = targetWidth;
        return;
    }
    CABasicAnimation *borderAnim = [CABasicAnimation animationWithKeyPath:@"borderColor"];
    borderAnim.fromValue = (__bridge id)box.layer.borderColor;
    borderAnim.toValue = (__bridge id)targetBorder;
    borderAnim.duration = 0.18;
    borderAnim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [box.layer addAnimation:borderAnim forKey:@"sp_borderColor"];
    box.layer.borderColor = targetBorder;
    box.layer.borderWidth = targetWidth;

    [UIView animateWithDuration:0.18
                          delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        box.backgroundColor = targetBg;
    } completion:nil];
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self showError:nil];
    [self animateBox:textField.superview focused:YES];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [self animateBox:textField.superview focused:NO];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.accountField) {
        if (!self.codeGroup.hidden) [self.codeField becomeFirstResponder];
        else if (!self.passwordGroup.hidden) [self.passwordField becomeFirstResponder];
    } else if (textField == self.passwordField && !self.nicknameGroup.hidden) {
        [self.nicknameField becomeFirstResponder];
    } else {
        [textField resignFirstResponder];
        [self submitTapped];
    }
    return YES;
}

#pragma mark - Keyboard

- (void)registerKeyboardNotifications {
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChange:)
                                                 name:UIKeyboardWillChangeFrameNotification
                                               object:nil];
}

- (void)keyboardWillChange:(NSNotification *)note {
    CGRect endFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect converted = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0, CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(converted));
    UIEdgeInsets insets = self.scrollView.contentInset;
    insets.bottom = overlap;
    self.scrollView.contentInset = insets;
    self.scrollView.scrollIndicatorInsets = insets;
}

- (void)dismissKeyboard { [self.view endEditing:YES]; }

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    UIView *v = touch.view;
    while (v && v != self.contentView) {
        if ([v isKindOfClass:UIControl.class]) return NO;
        v = v.superview;
    }
    return YES;
}

#pragma mark - Actions

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)switchModeTapped {
    [SPHaptics light];
    BOOL isCloudAuth = [[SPAuthService shared].provider isKindOfClass:SPCloudAuthProvider.class];
    SPAuthMode nextMode;
    if (isCloudAuth) {
        nextMode = (self.mode == SPAuthModeRegister) ? SPAuthModePasswordLogin : SPAuthModeRegister;
    } else {
        nextMode = (self.mode == SPAuthModeCodeLogin || self.mode == SPAuthModeRegister)
            ? SPAuthModePasswordLogin
            : SPAuthModeCodeLogin;
    }
    SPAuthViewController *replacement = [[SPAuthViewController alloc] initWithMode:nextMode context:self.context];
    replacement.prefilledAccount = self.accountField.text;
    replacement.authSuccessHandler = self.authSuccessHandler;

    NSMutableArray *stack = [self.navigationController.viewControllers mutableCopy];
    if (stack.count > 0) {
        [stack replaceObjectAtIndex:stack.count - 1 withObject:replacement];
        [self.navigationController setViewControllers:stack animated:YES];
    }
}

- (void)toggleSecureTapped {
    [SPHaptics light];
    NSString *existing = self.passwordField.text;
    self.passwordField.secureTextEntry = !self.passwordField.secureTextEntry;
    self.passwordField.font = [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
    if (existing.length > 0) {
        self.passwordField.text = @"";
        self.passwordField.text = existing;
    }
    NSString *sym = self.passwordField.secureTextEntry ? @"eye.slash" : @"eye";
    [self.eyeButton sp_setSymbol:sym size:17 weight:UIImageSymbolWeightRegular animated:YES];
}

- (void)passwordChanged {
    if (self.mode != SPAuthModeRegister) return;
    NSString *pwd = self.passwordField.text ?: @"";
    NSInteger level = [SPLocalAuthProvider passwordStrengthFor:pwd];
    UIColor *activeColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    NSString *tip = NSLocalizedString(@"密码至少 8 位且包含字母和数字", nil);
    if (pwd.length > 0 && level == 0) {
        activeColor = SPTheme.dangerSoftColor;
        tip = NSLocalizedString(@"强度不足：需满 8 位并包含字母与数字", nil);
    } else if (level == 1) {
        activeColor = SPTheme.socialAmberColor;
        tip = NSLocalizedString(@"密码强度：一般", nil);
    } else if (level == 2) {
        activeColor = SPTheme.brandGreenColor;
        tip = NSLocalizedString(@"密码强度：良好", nil);
    } else if (level >= 3) {
        activeColor = SPTheme.brandGreenColor;
        tip = NSLocalizedString(@"密码强度：极强", nil);
    }

    for (NSInteger i = 0; i < (NSInteger)self.strengthBars.count; i++) {
        BOOL lit = (pwd.length > 0) && (level == 0 ? i == 0 : i < level);
        self.strengthBars[i].backgroundColor = lit ? activeColor : [UIColor colorWithWhite:1.0 alpha:0.12];
    }
    self.strengthLabel.text = tip;
    self.strengthLabel.textColor = (pwd.length > 0 && level == 0) ? activeColor : [UIColor colorWithWhite:1.0 alpha:0.55];
}

- (void)sendCodeTapped {
    [SPHaptics light];
    [self showError:nil];
    NSString *account = self.accountField.text ?: @"";
    SPAuthCodePurpose purpose = (self.mode == SPAuthModeRegister) ? SPAuthCodePurposeRegister : SPAuthCodePurposeLogin;

    __weak typeof(self) weakSelf = self;
    [[SPAuthService shared] sendVerificationCodeToAccount:account
                                                  purpose:purpose
                                               completion:^(BOOL success, NSString *debugCode, NSError *error) {
        if (!success || error) {
            [weakSelf showError:error.localizedDescription ?: NSLocalizedString(@"验证码发送失败", nil)];
            return;
        }
        [weakSelf startCountdown];
        [weakSelf.codeField becomeFirstResponder];
        BOOL allowDebugCodeToast = NO;
#ifdef DEBUG
        allowDebugCodeToast = [NSProcessInfo.processInfo.arguments containsObject:@"-SPSelfTest"];
#endif
        if (debugCode.length > 0 && allowDebugCodeToast) {
            weakSelf.lastDebugCode = debugCode;
            NSString *hintTitle = [NSString stringWithFormat:NSLocalizedString(@"  验证码已发送：%@  ·  点击此处一键填入  ", nil), debugCode];
            [weakSelf.codeHintButton setTitle:hintTitle forState:UIControlStateNormal];
            weakSelf.codeHintButton.hidden = NO;
            [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"验证码已发送：%@", nil), debugCode]
                        duration:4.0
                        position:SPToastPositionTop];
        } else {
            weakSelf.lastDebugCode = debugCode;
            weakSelf.codeHintButton.hidden = YES;
            [SPToast showMessage:NSLocalizedString(@"验证码已发送，请注意查收", nil)
                        duration:3.5
                        position:SPToastPositionTop];
        }
    }];
}

- (void)fillDebugCodeTapped {
    if (self.lastDebugCode.length == 0) return;
    [SPHaptics selection];
    self.codeField.text = self.lastDebugCode;
    [self showError:nil];
}

- (void)startCountdown {
    [self.countdownTimer invalidate];
    self.countdownEndDate = [NSDate dateWithTimeIntervalSinceNow:60.0];
    self.countdownSeconds = 60;
    self.sendCodeButton.enabled = NO;
    self.sendCodeButton.alpha = 0.55;
    [self.sendCodeButton setTitle:NSLocalizedString(@"60s 后重发", nil) forState:UIControlStateNormal];

    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            [t invalidate];
            return;
        }
        NSInteger remaining = (NSInteger)ceil([strongSelf.countdownEndDate timeIntervalSinceNow]);
        strongSelf.countdownSeconds = MAX(0, remaining);
        if (strongSelf.countdownSeconds <= 0) {
            [t invalidate];
            strongSelf.countdownTimer = nil;
            strongSelf.countdownEndDate = nil;
            strongSelf.sendCodeButton.enabled = YES;
            strongSelf.sendCodeButton.alpha = 1.0;
            [strongSelf.sendCodeButton setTitle:NSLocalizedString(@"获取验证码", nil) forState:UIControlStateNormal];
        } else {
            [strongSelf.sendCodeButton setTitle:[NSString stringWithFormat:NSLocalizedString(@"%lds 后重发", nil), (long)strongSelf.countdownSeconds]
                                     forState:UIControlStateNormal];
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    self.countdownTimer = timer;
}

- (void)setSubmitting:(BOOL)submitting {
    _submitting = submitting;
    self.backButton.enabled = !submitting;
    self.backButton.alpha = submitting ? 0.45 : 1.0;
    self.submitButton.enabled = !submitting;
    self.submitButton.alpha = submitting ? 0.72 : 1.0;
    if (submitting) {
        [self.submitButton setTitle:@"" forState:UIControlStateNormal];
        [self.submitSpinner startAnimating];
    } else {
        [self.submitSpinner stopAnimating];
        [self.submitButton setTitle:(self.mode == SPAuthModeRegister) ? NSLocalizedString(@"创建账号", nil) : NSLocalizedString(@"登录", nil) forState:UIControlStateNormal];
    }
}

- (void)submitTapped {
    if (self.submitting) return;
    [SPHaptics medium];
    [self dismissKeyboard];
    [self showError:nil];

    NSString *account = self.accountField.text ?: @"";
    NSString *password = self.passwordField.text ?: @"";
    NSString *code = self.codeField.text ?: @"";
    NSString *nickname = self.nicknameField.text;

    self.submitting = YES;
    __weak typeof(self) weakSelf = self;
    void (^done)(SPUser *, NSError *) = ^(SPUser *user, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.submitting = NO;
        if (error || !user) {
            [strongSelf showError:error.localizedDescription ?: NSLocalizedString(@"操作失败", nil)];
            return;
        }
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"欢迎回来，%@", nil), user.nickname]];
        [SPCloudAuthProvider consumeLastIssuedRecoveryCode];
        if (strongSelf.context == SPAuthPresentationContextGate) {
            [[SceneDelegate shared] transitionToMainAppAnimated:YES];
        } else {
            void (^handler)(void) = [strongSelf.authSuccessHandler copy];
            [strongSelf.navigationController dismissViewControllerAnimated:YES completion:handler];
        }
    };

    BOOL isCloudAuth = [[SPAuthService shared].provider isKindOfClass:SPCloudAuthProvider.class];
    if (self.mode == SPAuthModePasswordLogin || (isCloudAuth && self.mode == SPAuthModeCodeLogin)) {
        [[SPAuthService shared] loginWithAccount:account password:password completion:done];
    } else if (self.mode == SPAuthModeCodeLogin) {
        [[SPAuthService shared] loginWithAccount:account verificationCode:code completion:done];
    } else {
        if (isCloudAuth && self.selectedSecurityQuestion.length > 0) {
            NSString *ans = [self.securityAnswerField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (ans.length == 0) {
                self.submitting = NO;
                [self showError:NSLocalizedString(@"你已选择密保问题，请填写密保答案（或取消选择密保问题）", nil)];
                return;
            }
            [SPCloudAuthProvider setPendingSecurityQuestion:self.selectedSecurityQuestion answer:ans];
        } else {
            [SPCloudAuthProvider setPendingSecurityQuestion:nil answer:nil];
        }
        [[SPAuthService shared] registerWithAccount:account
                                           password:password
                                   verificationCode:code
                                           nickname:nickname
                                         completion:done];
    }
}

- (void)pickSecurityQuestionTapped {
    [SPHaptics light];
    [self dismissKeyboard];
    NSArray<NSString *> *presets = @[
        NSLocalizedString(@"我最喜欢的歌手或乐队是？", nil),
        NSLocalizedString(@"我最喜欢的一首歌是？", nil),
        NSLocalizedString(@"我最喜欢的城市是？", nil),
        NSLocalizedString(@"我的第一只宠物叫什么？", nil),
    ];
    __weak typeof(self) weakSelf = self;
    NSMutableArray<SPBottomSheetOption *> *opts = [NSMutableArray array];
    for (NSString *q in presets) {
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"shield.lefthalf.filled"
                                                  iconColor:SPTheme.socialBlueColor
                                                      title:q
                                                   subtitle:nil
                                                   selected:[weakSelf.selectedSecurityQuestion isEqualToString:q]
                                                     action:^{
            weakSelf.selectedSecurityQuestion = q;
            weakSelf.securityQuestionLabel.text = q;
            weakSelf.securityQuestionLabel.textColor = UIColor.whiteColor;
            weakSelf.securityAnswerBox.hidden = NO;
            [weakSelf.securityAnswerField becomeFirstResponder];
        }]];
    }
    if (self.selectedSecurityQuestion.length > 0) {
        SPBottomSheetOption *clearOpt = [SPBottomSheetOption optionWithIcon:@"xmark.circle"
                                                                  iconColor:SPTheme.textSecondaryColor
                                                                      title:NSLocalizedString(@"暂不设置密保问题", nil)
                                                                   subtitle:NSLocalizedString(@"注册后可随时在「设置与隐私」补充", nil)
                                                                   selected:NO
                                                                     action:^{
            weakSelf.selectedSecurityQuestion = nil;
            weakSelf.securityAnswerField.text = @"";
            weakSelf.securityAnswerBox.hidden = YES;
            weakSelf.securityQuestionLabel.text = NSLocalizedString(@"轻触选择一个密保问题（忘记密码时秒级找回）", nil);
            weakSelf.securityQuestionLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.45];
        }];
        [opts addObject:clearOpt];
    }
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"选择密保问题", nil)
                                                                           subtitle:NSLocalizedString(@"忘记密码时只需回答该问题即可直接重设密码，无需记住复杂恢复码", nil)
                                                                         headerIcon:@"shield.lefthalf.filled"
                                                                    headerIconColor:SPTheme.socialBlueColor
                                                                            options:opts];
    [sheet presentFrom:self];
}

- (void)forgotPasswordTapped {
    [SPHaptics light];
    [self dismissKeyboard];

    NSString *prefill = [self.accountField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (prefill.length > 0) {
        [self lookupRecoveryOptionsForAccount:prefill];
        return;
    }

    SPBottomSheetField *accField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"用户名或邮箱", nil)
                                                          initialText:nil
                                                          placeholder:NSLocalizedString(@"输入你注册时的用户名或邮箱", nil)];
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *step1 = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"找回密码", nil)
                                                                        subtitle:NSLocalizedString(@"输入你的账号，系统将自动加载对应的密保问题", nil)
                                                                      headerIcon:@"person.badge.key.fill"
                                                                 headerIconColor:SPTheme.socialBlueColor
                                                                          fields:@[accField]
                                                                    primaryTitle:NSLocalizedString(@"下一步", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *acc = [(values.firstObject ?: @"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (acc.length == 0) {
            [SPToast showMessage:NSLocalizedString(@"请输入用户名或邮箱", nil)];
            return;
        }
        [weakSelf lookupRecoveryOptionsForAccount:acc];
    }];
    [step1 presentFrom:self];
}

- (void)lookupRecoveryOptionsForAccount:(NSString *)account {
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchRecoveryOptionsForAccount:account completion:^(BOOL hasQ, NSString *question, BOOL hasCode, NSError *err) {
        if (err) {
            [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"未找到该账号", nil)];
            return;
        }
        if (hasQ && question.length > 0) {
            [weakSelf presentSecurityQuestionResetForAccount:account question:question];
        } else {
            [weakSelf presentRecoveryCodeResetForAccount:account];
        }
    }];
}

- (void)presentSecurityQuestionResetForAccount:(NSString *)account question:(NSString *)question {
    SPBottomSheetField *ansField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"密保答案", nil)
                                                          initialText:nil
                                                          placeholder:NSLocalizedString(@"输入你设置的密保答案", nil)];
    SPBottomSheetField *pwdField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"设置新密码", nil)
                                                          initialText:nil
                                                          placeholder:NSLocalizedString(@"至少 6 位新密码", nil)];
    pwdField.secureTextEntry = YES;

    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"回答密保问题重置密码", nil)
                                                                        subtitle:[NSString stringWithFormat:NSLocalizedString(@"密保问题：%@", nil), question]
                                                                      headerIcon:@"shield.lefthalf.filled"
                                                                 headerIconColor:SPTheme.socialBlueColor
                                                                          fields:@[ansField, pwdField]
                                                                    primaryTitle:NSLocalizedString(@"确认重置密码", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *ans = [values[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *npwd = values[1] ?: @"";
        if (ans.length == 0 || npwd.length < 6) {
            [SPToast showMessage:NSLocalizedString(@"请填写密保答案及至少 6 位新密码", nil)];
            return;
        }
        [[SPSocialAPIClient shared] resetPasswordWithAccount:account
                                              securityAnswer:ans
                                                recoveryCode:nil
                                                 newPassword:npwd
                                                  completion:^(NSString *newCode, NSString *msg, NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"密保答案不正确", nil)];
                return;
            }
            weakSelf.accountField.text = account;
            weakSelf.passwordField.text = npwd;
            [SPToast showMessage:NSLocalizedString(@"密码重置成功，可直接点击登录", nil)];
        }];
    }];
    [sheet presentFrom:self];
}

- (void)presentRecoveryCodeResetForAccount:(NSString *)account {
    SPBottomSheetField *codeField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"备用 12 位账户恢复码", nil)
                                                           initialText:nil
                                                           placeholder:NSLocalizedString(@"如：SPFY-8K4M-9X2P", nil)];
    codeField.monospaced = YES;
    codeField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;

    SPBottomSheetField *pwdField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"设置新密码", nil)
                                                          initialText:nil
                                                          placeholder:NSLocalizedString(@"至少 6 位新密码", nil)];
    pwdField.secureTextEntry = YES;

    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"使用备用恢复码重置", nil)
                                                                        subtitle:[NSString stringWithFormat:NSLocalizedString(@"账号「%@」暂未设置密保问题，可凭恢复码重置（登录后建议配置密保）", nil), account]
                                                                      headerIcon:@"key.viewfinder"
                                                                 headerIconColor:SPTheme.socialBlueColor
                                                                          fields:@[codeField, pwdField]
                                                                    primaryTitle:NSLocalizedString(@"立即重置密码", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *rec = [values[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *npwd = values[1] ?: @"";
        if (rec.length < 6 || npwd.length < 6) {
            [SPToast showMessage:NSLocalizedString(@"请填写有效恢复码及至少 6 位新密码", nil)];
            return;
        }
        [[SPSocialAPIClient shared] resetPasswordWithAccount:account
                                              securityAnswer:nil
                                                recoveryCode:rec
                                                 newPassword:npwd
                                                  completion:^(NSString *newCode, NSString *msg, NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"恢复码不正确", nil)];
                return;
            }
            weakSelf.accountField.text = account;
            weakSelf.passwordField.text = npwd;
            [SPToast showMessage:NSLocalizedString(@"密码已重置，建议登录后在设置里配置密保问题", nil)];
        }];
    }];
    [sheet presentFrom:self];
}

@end
