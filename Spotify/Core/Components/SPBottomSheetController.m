//
//  SPBottomSheetController.m
//  Spotify
//
//

#import "SPBottomSheetController.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"
#import "SPToast.h"
#import <CoreImage/CoreImage.h>

static UIImage *SPGenerateQRCodeImage(NSString *content, CGFloat dimension) {
    if (content.length == 0) return nil;
    NSData *data = [content dataUsingEncoding:NSUTF8StringEncoding];
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:data forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *ci = filter.outputImage;
    if (!ci) return nil;
    CGFloat scale = dimension / MAX(1.0, CGRectGetWidth(ci.extent));
    CIImage *scaled = [ci imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CIContext *ctx = [CIContext contextWithOptions:nil];
    CGImageRef cg = [ctx createCGImage:scaled fromRect:scaled.extent];
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return img;
}

@implementation SPBottomSheetOption
+ (instancetype)optionWithIcon:(NSString *)icon
                     iconColor:(nullable UIColor *)iconColor
                         title:(NSString *)title
                      subtitle:(nullable NSString *)subtitle
                      selected:(BOOL)selected
                        action:(void (^ _Nullable)(void))action {
    SPBottomSheetOption *opt = [SPBottomSheetOption new];
    opt.iconName = icon;
    opt.iconColor = iconColor ?: SPTheme.accentColor;
    opt.title = title;
    opt.subtitle = subtitle;
    opt.selected = selected;
    opt.action = action;
    return opt;
}
@end

@implementation SPBottomSheetField
+ (instancetype)fieldWithLabel:(NSString *)label
                   initialText:(nullable NSString *)initialText
                   placeholder:(nullable NSString *)placeholder {
    SPBottomSheetField *f = [SPBottomSheetField new];
    f.label = label;
    f.initialText = initialText;
    f.placeholder = placeholder;
    f.keyboardType = UIKeyboardTypeDefault;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    return f;
}
@end

#pragma mark - Option Card

@interface SPBottomSheetOptionCard : UIControl
@property (nonatomic, strong) SPBottomSheetOption *option;
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *checkView;
@property (nonatomic, copy, nullable) void (^onTap)(void);
- (instancetype)initWithOption:(SPBottomSheetOption *)option;
- (void)refreshAppearance;
@end

@implementation SPBottomSheetOptionCard

- (instancetype)initWithOption:(SPBottomSheetOption *)option {
    if (self = [super initWithFrame:CGRectZero]) {
        _option = option;
        self.layer.cornerRadius = SPRadiusMD;
        self.layer.cornerCurve = kCACornerCurveContinuous;

        UIColor *tint = option.destructive ? SPTheme.dangerColor : option.iconColor;

        _iconBox = [UIView new];
        _iconBox.userInteractionEnabled = NO;
        _iconBox.layer.cornerRadius = SPRadiusSM;
        _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_iconBox];

        UIImageView *iv = [[UIImageView alloc] initWithImage:[SPTheme symbol:option.iconName size:16 weight:UIImageSymbolWeightSemibold]];
        iv.userInteractionEnabled = NO;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.tintColor = tint;
        [_iconBox addSubview:iv];

        UILabel *titleLabel = [UILabel new];
        titleLabel.userInteractionEnabled = NO;
        titleLabel.text = option.title;
        titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
        titleLabel.textColor = option.destructive ? SPTheme.dangerColor : SPTheme.textPrimaryColor;
        titleLabel.numberOfLines = 1;

        UILabel *subLabel = [UILabel new];
        subLabel.userInteractionEnabled = NO;
        subLabel.text = option.subtitle;
        subLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
        subLabel.textColor = SPTheme.textSecondaryColor;
        subLabel.numberOfLines = 2;
        subLabel.hidden = (option.subtitle.length == 0);

        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subLabel]];
        textStack.userInteractionEnabled = NO;
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.spacing = 2;
        [self addSubview:textStack];

        _checkView = [UIImageView new];
        _checkView.userInteractionEnabled = NO;
        _checkView.contentMode = UIViewContentModeScaleAspectFit;
        if (option.selected) {
            _checkView.image = [SPTheme symbol:@"checkmark.circle.fill" size:20 weight:UIImageSymbolWeightSemibold];
            _checkView.tintColor = SPTheme.accentColor;
        } else {
            _checkView.image = [SPTheme symbol:@"chevron.right" size:13 weight:UIImageSymbolWeightSemibold];
            _checkView.tintColor = SPTheme.textTertiaryColor;
        }
        [self addSubview:_checkView];

        [_iconBox mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self).offset(12);
            make.centerY.equalTo(self);
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
        [iv mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(self.iconBox);
            make.size.mas_equalTo(CGSizeMake(19, 19));
        }];
        [_checkView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self).offset(-12);
            make.centerY.equalTo(self);
            make.size.mas_equalTo(CGSizeMake(20, 20));
        }];
        [textStack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.iconBox.mas_right).offset(12);
            make.right.equalTo(self.checkView.mas_left).offset(-10);
            make.top.equalTo(self).offset(12);
            make.bottom.equalTo(self).offset(-12);
        }];
        [self mas_makeConstraints:^(MASConstraintMaker *make) {
            make.height.mas_greaterThanOrEqualTo(56);
        }];
        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
        [self refreshAppearance];
    }
    return self;
}

- (void)refreshAppearance {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *tint = self.option.destructive ? SPTheme.dangerColor : self.option.iconColor;
    self.iconBox.backgroundColor = [tint colorWithAlphaComponent:(isLight ? 0.14 : 0.18)];
    if (self.option.selected) {
        self.backgroundColor = [SPTheme.accentColor colorWithAlphaComponent:(isLight ? 0.10 : 0.14)];
        self.layer.borderWidth = 1.5;
        self.layer.borderColor = [[SPTheme.accentColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:(isLight ? 0.65 : 0.78)].CGColor;
    } else {
        self.backgroundColor = SPTheme.highlightColor;
        self.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    }
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:SPMotionQuick delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
        self.alpha = highlighted ? 0.90 : 1.0;
    } completion:nil];
}

- (void)handleTap {
    if (self.onTap) self.onTap();
}

@end

#pragma mark - SPBottomSheetController

typedef NS_ENUM(NSInteger, SPBottomSheetMode) {
    SPBottomSheetModeOptions = 0,
    SPBottomSheetModeForm,
    SPBottomSheetModeConfirm,
};

@interface SPBottomSheetController () <UITextFieldDelegate>
@property (nonatomic, assign) SPBottomSheetMode mode;
@property (nonatomic, copy) NSString *sheetTitle;
@property (nonatomic, copy, nullable) NSString *sheetSubtitle;
@property (nonatomic, copy, nullable) NSString *headerIconName;
@property (nonatomic, strong, nullable) UIColor *headerIconColor;
@property (nonatomic, copy, nullable) NSArray<SPBottomSheetOption *> *options;
@property (nonatomic, copy, nullable) NSArray<SPBottomSheetField *> *fields;
@property (nonatomic, copy, nullable) NSString *highlightCode;
@property (nonatomic, copy, nullable) NSString *primaryTitle;
@property (nonatomic, assign) BOOL primaryDestructive;
@property (nonatomic, copy, nullable) void (^confirmAction)(void);
@property (nonatomic, copy, nullable) void (^formSubmitAction)(NSArray<NSString *> *values, NSInteger segmentIdx);

@property (nonatomic, strong) UIView *backdropView;
@property (nonatomic, strong) UIView *sheetView;
@property (nonatomic, strong) MASConstraint *sheetBottomConstraint;
@property (nonatomic, strong) NSMutableArray<SPBottomSheetOptionCard *> *optionCards;
@property (nonatomic, strong) NSMutableArray<UIView *> *fieldContainers;
@property (nonatomic, strong) NSMutableArray<UITextField *> *textFields;
@property (nonatomic, strong, nullable) UISegmentedControl *segmentControl;
@property (nonatomic, strong, nullable) UIView *highlightCodeBox;
@property (nonatomic, assign) BOOL hasAnimatedIn;
@property (nonatomic, assign) BOOL isDismissing;
@end

@implementation SPBottomSheetController

+ (instancetype)optionsSheetWithTitle:(NSString *)title
                             subtitle:(nullable NSString *)subtitle
                           headerIcon:(nullable NSString *)iconName
                      headerIconColor:(nullable UIColor *)iconColor
                              options:(NSArray<SPBottomSheetOption *> *)options {
    SPBottomSheetController *vc = [SPBottomSheetController new];
    vc.mode = SPBottomSheetModeOptions;
    vc.sheetTitle = title;
    vc.sheetSubtitle = subtitle;
    vc.headerIconName = iconName;
    vc.headerIconColor = iconColor;
    vc.options = options;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return vc;
}

+ (instancetype)formSheetWithTitle:(NSString *)title
                          subtitle:(nullable NSString *)subtitle
                        headerIcon:(nullable NSString *)iconName
                   headerIconColor:(nullable UIColor *)iconColor
                            fields:(NSArray<SPBottomSheetField *> *)fields
                      primaryTitle:(NSString *)primaryTitle
                          onSubmit:(void (^)(NSArray<NSString *> *, NSInteger))onSubmit {
    SPBottomSheetController *vc = [SPBottomSheetController new];
    vc.mode = SPBottomSheetModeForm;
    vc.sheetTitle = title;
    vc.sheetSubtitle = subtitle;
    vc.headerIconName = iconName;
    vc.headerIconColor = iconColor;
    vc.fields = fields;
    vc.primaryTitle = primaryTitle;
    vc.formSubmitAction = onSubmit;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return vc;
}

+ (instancetype)confirmSheetWithTitle:(NSString *)title
                             subtitle:(nullable NSString *)subtitle
                           headerIcon:(nullable NSString *)iconName
                      headerIconColor:(nullable UIColor *)iconColor
                        highlightCode:(nullable NSString *)highlightCode
                         primaryTitle:(NSString *)primaryTitle
                          destructive:(BOOL)destructive
                               action:(void (^ _Nullable)(void))action {
    SPBottomSheetController *vc = [SPBottomSheetController new];
    vc.mode = SPBottomSheetModeConfirm;
    vc.sheetTitle = title;
    vc.sheetSubtitle = subtitle;
    vc.headerIconName = iconName;
    vc.headerIconColor = iconColor;
    vc.highlightCode = highlightCode;
    vc.primaryTitle = primaryTitle;
    vc.primaryDestructive = destructive;
    vc.confirmAction = action;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return vc;
}

- (void)presentFrom:(UIViewController *)vc {
    UIViewController *presenter = vc.view.window.rootViewController ?: vc;
    while (presenter.presentedViewController) {
        presenter = presenter.presentedViewController;
    }
    [presenter presentViewController:self animated:NO completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    if (self.overrideUserInterfaceStyle == UIUserInterfaceStyleUnspecified) {
        self.overrideUserInterfaceStyle = SPTheme.interfaceStyle;
    }
    _optionCards = [NSMutableArray array];
    _fieldContainers = [NSMutableArray array];
    _textFields = [NSMutableArray array];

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

    UIStackView *contentStack = [UIStackView new];
    contentStack.axis = UILayoutConstraintAxisVertical;
    contentStack.spacing = 12;
    [_sheetView addSubview:contentStack];

    // Header
    UIView *headerWrap = [UIView new];
    UIView *badgeView = nil;
    if (self.headerIconName.length > 0) {
        UIColor *tint = self.headerIconColor ?: SPTheme.accentColor;
        badgeView = [UIView new];
        badgeView.backgroundColor = [tint colorWithAlphaComponent:0.15];
        badgeView.layer.cornerRadius = SPRadiusSM;
        badgeView.layer.cornerCurve = kCACornerCurveContinuous;
        UIImageView *iv = [[UIImageView alloc] initWithImage:[SPTheme symbol:self.headerIconName size:17 weight:UIImageSymbolWeightSemibold]];
        iv.tintColor = tint;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        [badgeView addSubview:iv];
        [iv mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(badgeView);
            make.size.mas_equalTo(CGSizeMake(20, 20));
        }];
        [headerWrap addSubview:badgeView];
        [badgeView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.top.equalTo(headerWrap);
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
    }

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = self.sheetTitle;
    titleLabel.font = [SPTheme fontOfSize:18 weight:UIFontWeightBold];
    titleLabel.textColor = SPTheme.textPrimaryColor;
    titleLabel.numberOfLines = 0;

    UILabel *subLabel = [UILabel new];
    subLabel.text = self.sheetSubtitle;
    subLabel.font = [SPTheme fontOfSize:13 weight:UIFontWeightRegular];
    subLabel.textColor = SPTheme.textSecondaryColor;
    subLabel.numberOfLines = 0;
    subLabel.hidden = (self.sheetSubtitle.length == 0);

    UIStackView *headerText = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subLabel]];
    headerText.axis = UILayoutConstraintAxisVertical;
    headerText.spacing = 3;
    [headerWrap addSubview:headerText];
    [headerText mas_makeConstraints:^(MASConstraintMaker *make) {
        if (badgeView) {
            make.left.equalTo(badgeView.mas_right).offset(12);
            make.top.equalTo(headerWrap);
            make.bottom.greaterThanOrEqualTo(badgeView.mas_bottom);
        } else {
            make.left.top.equalTo(headerWrap);
        }
        make.right.bottom.equalTo(headerWrap);
    }];
    [contentStack addArrangedSubview:headerWrap];
    [contentStack setCustomSpacing:16 afterView:headerWrap];

    __weak typeof(self) weakSelf = self;
    UIColor *primaryBg = SPTheme.selectedChipBackgroundColor;
    UIColor *primaryFg = SPTheme.selectedChipTextColor;

    if (self.mode == SPBottomSheetModeOptions) {
        UIStackView *optStack = [UIStackView new];
        optStack.axis = UILayoutConstraintAxisVertical;
        optStack.spacing = 9;
        for (SPBottomSheetOption *opt in self.options) {
            SPBottomSheetOptionCard *card = [[SPBottomSheetOptionCard alloc] initWithOption:opt];
            card.onTap = ^{
                [SPHaptics light];
                void (^act)(void) = opt.action;
                [weakSelf dismissSheetWithCompletion:act];
            };
            [self.optionCards addObject:card];
            [optStack addArrangedSubview:card];
        }
        if (self.options.count > 5) {
            UIScrollView *scroll = [UIScrollView new];
            scroll.showsVerticalScrollIndicator = NO;
            [scroll addSubview:optStack];
            [optStack mas_makeConstraints:^(MASConstraintMaker *make) {
                make.edges.equalTo(scroll);
                make.width.equalTo(scroll);
            }];
            [scroll mas_makeConstraints:^(MASConstraintMaker *make) {
                make.height.mas_equalTo(310);
            }];
            [contentStack addArrangedSubview:scroll];
            [contentStack setCustomSpacing:14 afterView:scroll];
        } else {
            [contentStack addArrangedSubview:optStack];
            [contentStack setCustomSpacing:14 afterView:optStack];
        }

        SPScaleButton *cancelBtn = [self makePillTitle:NSLocalizedString(@"取消", nil) bg:SPTheme.highlightColor fg:SPTheme.textPrimaryColor height:46];
        [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];
        [contentStack addArrangedSubview:cancelBtn];
    } else if (self.mode == SPBottomSheetModeForm) {
        for (NSInteger i = 0; i < (NSInteger)self.fields.count; i++) {
            SPBottomSheetField *spec = self.fields[i];
            UIStackView *fieldGroup = [UIStackView new];
            fieldGroup.axis = UILayoutConstraintAxisVertical;
            fieldGroup.spacing = 6;

            if (spec.label.length > 0) {
                UILabel *lbl = [UILabel new];
                lbl.text = spec.label;
                lbl.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
                lbl.textColor = SPTheme.textSecondaryColor;
                [fieldGroup addArrangedSubview:lbl];
            }

            UIView *box = [UIView new];
            box.backgroundColor = SPTheme.highlightColor;
            box.layer.cornerRadius = SPRadiusSM;
            box.layer.cornerCurve = kCACornerCurveContinuous;
            box.layer.borderWidth = 1.5;

            UITextField *tf = [UITextField new];
            tf.tag = i;
            tf.text = spec.initialText;
            tf.placeholder = spec.placeholder;
            tf.font = spec.monospaced
                ? [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightSemibold]
                : [SPTheme fontOfSize:15 weight:UIFontWeightMedium];
            tf.textColor = SPTheme.textPrimaryColor;
            tf.tintColor = SPTheme.accentColor;
            tf.secureTextEntry = spec.secureTextEntry;
            tf.keyboardType = spec.keyboardType;
            tf.autocapitalizationType = spec.autocapitalizationType;
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
            tf.clearButtonMode = UITextFieldViewModeWhileEditing;
            tf.returnKeyType = (i == (NSInteger)self.fields.count - 1) ? UIReturnKeyDone : UIReturnKeyNext;
            tf.delegate = self;
            [box addSubview:tf];
            [tf mas_makeConstraints:^(MASConstraintMaker *make) {
                make.left.equalTo(box).offset(14);
                make.right.equalTo(box).offset(-10);
                make.top.bottom.equalTo(box);
                make.height.mas_equalTo(46);
            }];

            [self.fieldContainers addObject:box];
            [self.textFields addObject:tf];
            [fieldGroup addArrangedSubview:box];
            [contentStack addArrangedSubview:fieldGroup];
        }

        if (self.segmentItems.count > 0) {
            UIStackView *segGroup = [UIStackView new];
            segGroup.axis = UILayoutConstraintAxisVertical;
            segGroup.spacing = 6;
            if (self.segmentTitle.length > 0) {
                UILabel *sl = [UILabel new];
                sl.text = self.segmentTitle;
                sl.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
                sl.textColor = SPTheme.textSecondaryColor;
                [segGroup addArrangedSubview:sl];
            }
            _segmentControl = [[UISegmentedControl alloc] initWithItems:self.segmentItems];
            _segmentControl.selectedSegmentIndex = MAX(0, MIN(self.initialSegmentIndex, (NSInteger)self.segmentItems.count - 1));
            _segmentControl.selectedSegmentTintColor = primaryBg;
            [_segmentControl setTitleTextAttributes:@{
                NSFontAttributeName: [SPTheme fontOfSize:13 weight:UIFontWeightMedium],
                NSForegroundColorAttributeName: SPTheme.textSecondaryColor
            } forState:UIControlStateNormal];
            [_segmentControl setTitleTextAttributes:@{
                NSFontAttributeName: [SPTheme fontOfSize:13 weight:UIFontWeightBold],
                NSForegroundColorAttributeName: primaryFg
            } forState:UIControlStateSelected];
            [_segmentControl mas_makeConstraints:^(MASConstraintMaker *make) {
                make.height.mas_equalTo(36);
            }];
            [segGroup addArrangedSubview:_segmentControl];
            [contentStack addArrangedSubview:segGroup];
        }

        [contentStack setCustomSpacing:16 afterView:contentStack.arrangedSubviews.lastObject];

        SPScaleButton *cancelBtn = [self makePillTitle:NSLocalizedString(@"取消", nil) bg:SPTheme.highlightColor fg:SPTheme.textPrimaryColor height:46];
        [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];

        SPScaleButton *submitBtn = [self makePillTitle:(self.primaryTitle ?: NSLocalizedString(@"确定", nil)) bg:primaryBg fg:primaryFg height:46];
        [submitBtn addTarget:self action:@selector(handleFormSubmit) forControlEvents:UIControlEventTouchUpInside];

        UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[cancelBtn, submitBtn]];
        btnRow.axis = UILayoutConstraintAxisHorizontal;
        btnRow.distribution = UIStackViewDistributionFillEqually;
        btnRow.spacing = 10;
        [contentStack addArrangedSubview:btnRow];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(keyboardWillChangeFrame:)
                                                     name:UIKeyboardWillChangeFrameNotification
                                                   object:nil];
    } else if (self.mode == SPBottomSheetModeConfirm) {
        if (self.qrContentURL.length > 0) {
            UIImage *qrImg = SPGenerateQRCodeImage(self.qrContentURL, 360.0);
            if (qrImg) {
                UIView *qrWrap = [UIView new];
                UIView *qrCard = [UIView new];
                qrCard.backgroundColor = UIColor.whiteColor;
                qrCard.layer.cornerRadius = SPRadiusMD;
                qrCard.layer.cornerCurve = kCACornerCurveContinuous;
                [qrWrap addSubview:qrCard];

                UIImageView *qrIV = [[UIImageView alloc] initWithImage:qrImg];
                qrIV.contentMode = UIViewContentModeScaleAspectFit;
                qrIV.layer.magnificationFilter = kCAFilterNearest;
                [qrCard addSubview:qrIV];

                [qrCard mas_makeConstraints:^(MASConstraintMaker *make) {
                    make.top.bottom.centerX.equalTo(qrWrap);
                    make.size.mas_equalTo(CGSizeMake(176, 176));
                }];
                [qrIV mas_makeConstraints:^(MASConstraintMaker *make) {
                    make.edges.equalTo(qrCard).insets(UIEdgeInsetsMake(12, 12, 12, 12));
                }];
                [contentStack addArrangedSubview:qrWrap];
                [contentStack setCustomSpacing:14 afterView:qrWrap];
            }
        }
        if (self.highlightCode.length > 0) {
            SPScaleButton *codeBox = [SPScaleButton buttonWithType:UIButtonTypeCustom];
            codeBox.backgroundColor = [SPTheme.accentColor colorWithAlphaComponent:0.12];
            codeBox.layer.cornerRadius = SPRadiusMD;
            codeBox.layer.cornerCurve = kCACornerCurveContinuous;
            codeBox.layer.borderWidth = 1.2;
            [codeBox addTarget:self action:@selector(copyHighlightCode) forControlEvents:UIControlEventTouchUpInside];
            self.highlightCodeBox = codeBox;

            UILabel *codeLbl = [UILabel new];
            codeLbl.text = self.highlightCode;
            codeLbl.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightBold];
            codeLbl.textColor = SPTheme.accentColor;
            codeLbl.textAlignment = NSTextAlignmentCenter;
            codeLbl.userInteractionEnabled = NO;

            UILabel *copyTip = [UILabel new];
            copyTip.text = (self.qrContentURL.length > 0)
                ? NSLocalizedString(@"轻触复制 · 扫码或通过链接直达", nil)
                : NSLocalizedString(@"轻触复制 · 请截图或保存到备忘录", nil);
            copyTip.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
            copyTip.textColor = SPTheme.textSecondaryColor;
            copyTip.textAlignment = NSTextAlignmentCenter;
            copyTip.userInteractionEnabled = NO;

            UIStackView *cs = [[UIStackView alloc] initWithArrangedSubviews:@[codeLbl, copyTip]];
            cs.axis = UILayoutConstraintAxisVertical;
            cs.spacing = 4;
            cs.userInteractionEnabled = NO;
            [codeBox addSubview:cs];
            [cs mas_makeConstraints:^(MASConstraintMaker *make) {
                make.edges.equalTo(codeBox).insets(UIEdgeInsetsMake(14, 14, 14, 14));
            }];
            [contentStack addArrangedSubview:codeBox];
            [contentStack setCustomSpacing:16 afterView:codeBox];
        }

        UIColor *bg = self.primaryDestructive ? SPTheme.dangerColor : primaryBg;
        UIColor *fg = self.primaryDestructive ? UIColor.whiteColor : primaryFg;
        SPScaleButton *primaryBtn = [self makePillTitle:(self.primaryTitle ?: NSLocalizedString(@"确定", nil)) bg:bg fg:fg height:48];
        [primaryBtn addTarget:self action:@selector(handleConfirm) forControlEvents:UIControlEventTouchUpInside];
        [contentStack addArrangedSubview:primaryBtn];

        if (self.highlightCode.length == 0) {
            [contentStack setCustomSpacing:10 afterView:primaryBtn];
            SPScaleButton *cancelBtn = [self makePillTitle:NSLocalizedString(@"取消", nil) bg:SPTheme.highlightColor fg:SPTheme.textPrimaryColor height:46];
            [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];
            [contentStack addArrangedSubview:cancelBtn];
        }
    }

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
    [contentStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(grabber.mas_bottom).offset(14);
        make.left.equalTo(self.sheetView).offset(16);
        make.right.equalTo(self.sheetView).offset(-16);
        make.bottom.equalTo(self.sheetView).offset(-16);
    }];

    [self applyAppearance];
}

- (SPScaleButton *)makePillTitle:(NSString *)title bg:(UIColor *)bg fg:(UIColor *)fg height:(CGFloat)h {
    SPScaleButton *btn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:fg forState:UIControlStateNormal];
    btn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    btn.backgroundColor = bg;
    btn.layer.cornerRadius = h * 0.5;
    btn.layer.cornerCurve = kCACornerCurveContinuous;
    [btn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(h);
    }];
    return btn;
}

- (void)applyAppearance {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.backdropView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:(isLight ? 0.34 : 0.56)];
    self.sheetView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.sheetView.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.sheetView.layer.shadowOpacity = isLight ? 0.16f : 0.42f;
    for (NSInteger i = 0; i < (NSInteger)self.fieldContainers.count; i++) {
        BOOL active = self.textFields[i].isFirstResponder;
        UIColor *ring = active ? SPTheme.textPrimaryColor : SPTheme.separatorColor;
        self.fieldContainers[i].layer.borderColor = [ring resolvedColorWithTraitCollection:tc].CGColor;
        self.fieldContainers[i].layer.borderWidth = active ? 1.5 : (1.0 / UIScreen.mainScreen.scale);
    }
    for (SPBottomSheetOptionCard *card in self.optionCards) {
        [card refreshAppearance];
    }
    if (self.highlightCodeBox) {
        UIColor *codeAccent = [SPTheme.accentColor resolvedColorWithTraitCollection:tc];
        self.highlightCodeBox.layer.borderColor = [codeAccent colorWithAlphaComponent:0.45].CGColor;
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applyAppearance];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.hasAnimatedIn) return;
    self.hasAnimatedIn = YES;
    self.sheetView.transform = CGAffineTransformMakeTranslation(0, 44);
    [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0.2 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.backdropView.alpha = 1.0;
        self.sheetView.alpha = 1.0;
        self.sheetView.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) {
        if (self.mode == SPBottomSheetModeForm && self.textFields.count > 0) {
            [self.textFields.firstObject becomeFirstResponder];
            [self applyAppearance];
        }
    }];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    CGPoint trans = [pan translationInView:self.view];
    CGPoint vel = [pan velocityInView:self.view];
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGFloat dy = trans.y >= 0 ? trans.y : trans.y * 0.14;
        self.sheetView.transform = CGAffineTransformMakeTranslation(0, dy);
        CGFloat p = MIN(MAX(trans.y / 180.0, 0.0), 1.0);
        self.backdropView.alpha = 1.0 - p * 0.45;
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (trans.y > 68.0 || vel.y > 650.0) {
            [self dismissSheet];
        } else {
            [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
                self.sheetView.transform = CGAffineTransformIdentity;
                self.backdropView.alpha = 1.0;
            } completion:nil];
        }
    }
}

- (void)keyboardWillChangeFrame:(NSNotification *)note {
    CGRect endFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    NSTimeInterval duration = [note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    CGRect localEnd = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0.0, CGRectGetHeight(self.view.bounds) - CGRectGetMinY(localEnd));
    CGFloat bottomInset = self.view.safeAreaInsets.bottom;
    CGFloat offset = overlap > bottomInset ? -(overlap - bottomInset + 10.0) : -8.0;
    [self.sheetBottomConstraint setOffset:offset];
    [UIView animateWithDuration:(duration > 0 ? duration : 0.25) animations:^{
        [self.view layoutIfNeeded];
    }];
}

- (void)copyHighlightCode {
    if (self.highlightCode.length == 0) return;
    [SPHaptics light];
    UIPasteboard.generalPasteboard.string = self.highlightCode;
    NSString *msg = (self.qrContentURL.length > 0) ? NSLocalizedString(@"已复制到剪贴板", nil) : NSLocalizedString(@"恢复码已复制到剪贴板", nil);
    [SPToast showMessage:msg];
}

- (void)handleConfirm {
    [SPHaptics medium];
    void (^act)(void) = self.confirmAction;
    [self dismissSheetWithCompletion:act];
}

- (void)handleFormSubmit {
    [SPHaptics medium];
    NSMutableArray<NSString *> *values = [NSMutableArray arrayWithCapacity:self.textFields.count];
    for (UITextField *tf in self.textFields) {
        [values addObject:tf.text ?: @""];
    }
    NSInteger segIdx = self.segmentControl ? self.segmentControl.selectedSegmentIndex : 0;
    void (^submit)(NSArray<NSString *> *, NSInteger) = self.formSubmitAction;
    [self dismissSheetWithCompletion:^{
        if (submit) submit(values, segIdx);
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    NSInteger next = textField.tag + 1;
    if (next < (NSInteger)self.textFields.count) {
        [self.textFields[next] becomeFirstResponder];
    } else {
        [self handleFormSubmit];
    }
    return YES;
}

- (void)textFieldDidBeginEditing:(UITextField *)textField { [self applyAppearance]; }
- (void)textFieldDidEndEditing:(UITextField *)textField { [self applyAppearance]; }

- (void)dismissSheet { [self dismissSheetWithCompletion:nil]; }

- (void)dismissSheetWithCompletion:(void (^ _Nullable)(void))completion {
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
