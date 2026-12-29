//
//  SPSettingsViewController.m
//  Spotify
//

#import "SPSettingsViewController.h"
#import "SPScaleButton.h"
#import "SPToggleSwitch.h"
#import "SPOnboardingViewController.h"
#import "SPAuthService.h"
#import "SPPlayerService.h"
#import "SPAudioCacheManager.h"
#import "SPMusicRepository.h"
#import "SPMockMusicSource.h"
#import "SPNeteaseMusicSource.h"
#import "SPNeteaseSession.h"
#import "SPCloudAuthProvider.h"
#import "SPSocialAPIClient.h"
#import "SPSocialManager.h"
#import "SPBottomSheetController.h"
#import "SPLocalAuthProvider.h"
#import "SPNeteaseAuthProvider.h"
#import "SPRootViewController.h"
#import "UIImage+SPDominantColor.h"
#import "SceneDelegate.h"
#import "SPHaptics.h"
#import "SPToast.h"
#import <TargetConditionals.h>

typedef NS_ENUM(NSInteger, SPSettingsAccessoryType) {
    SPSettingsAccessoryTypeNone = 0,
    SPSettingsAccessoryTypeDisclosure,
    SPSettingsAccessoryTypeSwitch,
    SPSettingsAccessoryTypeBadgeText,
};

#pragma mark - Row / Section Models

@interface SPSettingsRow : NSObject
@property (nonatomic, copy) NSString *iconName;
@property (nonatomic, strong) UIColor *iconTintColor;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, strong) UIColor *titleColor;
@property (nonatomic, assign) SPSettingsAccessoryType accessoryType;
@property (nonatomic, copy, nullable) NSString *trailingText;
@property (nonatomic, assign) BOOL switchOn;
@property (nonatomic, copy, nullable) void (^switchHandler)(BOOL isOn);
@property (nonatomic, copy, nullable) void (^action)(void);
@end

@implementation SPSettingsRow
+ (instancetype)rowWithIcon:(NSString *)icon
                  iconColor:(UIColor *)iconColor
                      title:(NSString *)title
                   subtitle:(nullable NSString *)subtitle {
    SPSettingsRow *r = [SPSettingsRow new];
    r.iconName = icon;
    r.iconTintColor = iconColor ?: SPTheme.accentColor;
    r.title = title;
    r.subtitle = subtitle;
    r.titleColor = SPTheme.textPrimaryColor;
    return r;
}
@end

@interface SPSettingsSection : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSArray<SPSettingsRow *> *rows;
@end

@implementation SPSettingsSection
@end

#pragma mark - Spacious Custom Settings Cell

@interface SPSettingsCell : UITableViewCell
@property (nonatomic, strong) UIView *iconContainer;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) SPToggleSwitch *toggleSwitch;
@property (nonatomic, strong) UILabel *trailingLabel;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic, copy, nullable) void (^switchHandler)(BOOL isOn);
@end

@implementation SPSettingsCell

+ (NSString *)reuseId { return NSStringFromClass(self); }

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = SPTheme.elevatedColor;
        UIView *selected = [UIView new];
        selected.backgroundColor = SPTheme.highlightColor;
        self.selectedBackgroundView = selected;

        _iconContainer = [UIView new];
        _iconContainer.layer.cornerRadius = 7;
        _iconContainer.layer.cornerCurve = kCACornerCurveContinuous;
        [self.contentView addSubview:_iconContainer];

        _iconView = [UIImageView new];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        [_iconContainer addSubview:_iconView];

        _titleLabel = [UILabel new];
        _titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
        _titleLabel.textColor = SPTheme.textPrimaryColor;
        _titleLabel.numberOfLines = 0;

        _subtitleLabel = [UILabel new];
        _subtitleLabel.font = [SPTheme monospacedDigitFontOfSize:12 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = SPTheme.textSecondaryColor;
        _subtitleLabel.numberOfLines = 2;
        _subtitleLabel.lineBreakStrategy = NSLineBreakStrategyStandard;

        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _subtitleLabel]];
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.spacing = 3;
        [self.contentView addSubview:textStack];

        _toggleSwitch = [SPToggleSwitch new];
        [_toggleSwitch addTarget:self action:@selector(switchValueChanged:) forControlEvents:UIControlEventValueChanged];
        [_toggleSwitch setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_toggleSwitch setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        _trailingLabel = [UILabel new];
        _trailingLabel.font = [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightMedium];
        _trailingLabel.textColor = SPTheme.textSecondaryColor;
        _trailingLabel.textAlignment = NSTextAlignmentRight;
        [_trailingLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_trailingLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        _chevronView = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"chevron.right" size:13 weight:UIImageSymbolWeightSemibold]];
        _chevronView.tintColor = SPTheme.textTertiaryColor;
        _chevronView.contentMode = UIViewContentModeScaleAspectFit;
        [_chevronView setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UIStackView *trailingStack = [[UIStackView alloc] initWithArrangedSubviews:@[_trailingLabel, _chevronView, _toggleSwitch]];
        trailingStack.axis = UILayoutConstraintAxisHorizontal;
        trailingStack.alignment = UIStackViewAlignmentCenter;
        trailingStack.spacing = 8;
        [trailingStack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:trailingStack];

        [_iconContainer mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.contentView).offset(16);
            make.centerY.equalTo(self.contentView);
            make.size.mas_equalTo(CGSizeMake(24, 24));
        }];
        [_iconView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(self.iconContainer);
            make.size.mas_equalTo(CGSizeMake(20, 20));
        }];
        [_toggleSwitch mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(51, 31));
        }];
        [trailingStack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self.contentView).offset(-16);
            make.centerY.equalTo(self.contentView);
        }];
        [textStack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.iconContainer.mas_right).offset(14);
            make.right.lessThanOrEqualTo(trailingStack.mas_left).offset(-12);
            make.top.equalTo(self.contentView).offset(12);
            make.bottom.equalTo(self.contentView).offset(-12);
            make.height.mas_greaterThanOrEqualTo(30);
        }];
    }
    return self;
}

- (void)configureWithRow:(SPSettingsRow *)row {
    // Spotify 单色线性风格：去掉彩色图标底块，仅危险项保留红色
    self.iconContainer.backgroundColor = UIColor.clearColor;
    self.iconView.image = [SPTheme symbol:row.iconName size:18 weight:UIImageSymbolWeightRegular];
    self.iconView.tintColor = row.iconTintColor ?: SPTheme.textPrimaryColor;

    self.titleLabel.text = row.title;
    self.titleLabel.textColor = row.titleColor;
    self.subtitleLabel.text = row.subtitle;
    self.subtitleLabel.hidden = (row.subtitle.length == 0);

    self.toggleSwitch.hidden = (row.accessoryType != SPSettingsAccessoryTypeSwitch);
    self.chevronView.hidden = (row.accessoryType != SPSettingsAccessoryTypeDisclosure);
    self.trailingLabel.hidden = (row.trailingText.length == 0);
    self.trailingLabel.text = row.trailingText;

    if (row.accessoryType == SPSettingsAccessoryTypeSwitch) {
        self.toggleSwitch.onTintColor = [SPTheme.accentColor colorWithAlphaComponent:0.82];
        [self.toggleSwitch setOn:row.switchOn animated:NO];
        self.switchHandler = row.switchHandler;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        self.switchHandler = nil;
        self.selectionStyle = row.action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    }
}

- (void)switchValueChanged:(SPToggleSwitch *)sender {
    if (self.switchHandler) self.switchHandler(sender.isOn);
    [SPHaptics selection];
}

@end

#pragma mark - Spotify-Style Settings Bottom Sheet

@interface SPSettingsSheetOption : NSObject
@property (nonatomic, copy) NSString *iconName;
@property (nonatomic, strong) UIColor *iconColor;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, assign) BOOL selected;
@property (nonatomic, copy, nullable) void (^action)(void);
@property (nonatomic, copy, nullable) NSString *accessoryIconName;
@property (nonatomic, copy, nullable) NSString *accessoryAccessibilityLabel;
@property (nonatomic, copy, nullable) void (^accessoryAction)(void);
@end

@implementation SPSettingsSheetOption
+ (instancetype)optionWithIcon:(NSString *)icon
                     iconColor:(UIColor *)iconColor
                         title:(NSString *)title
                      subtitle:(nullable NSString *)subtitle
                      selected:(BOOL)selected
                        action:(void (^)(void))action {
    SPSettingsSheetOption *opt = [SPSettingsSheetOption new];
    opt.iconName = icon;
    opt.iconColor = iconColor ?: SPTheme.accentColor;
    opt.title = title;
    opt.subtitle = subtitle;
    opt.selected = selected;
    opt.action = action;
    return opt;
}
@end

@interface SPSettingsOptionCard : UIControl
@property (nonatomic, strong) SPSettingsSheetOption *option;
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong, nullable) SPScaleButton *accessoryButton;
@property (nonatomic, strong) UIImageView *checkView;
@property (nonatomic, copy, nullable) void (^onTap)(void);
@property (nonatomic, copy, nullable) void (^onAccessoryTap)(void);
- (instancetype)initWithOption:(SPSettingsSheetOption *)option;
- (void)refreshAppearance;
@end

@implementation SPSettingsOptionCard

- (instancetype)initWithOption:(SPSettingsSheetOption *)option {
    if (self = [super initWithFrame:CGRectZero]) {
        _option = option;
        self.layer.cornerRadius = SPRadiusMD;
        self.layer.cornerCurve = kCACornerCurveContinuous;

        _iconBox = [UIView new];
        _iconBox.userInteractionEnabled = NO;
        _iconBox.layer.cornerRadius = SPRadiusSM;
        _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_iconBox];

        _iconView = [UIImageView new];
        _iconView.userInteractionEnabled = NO;
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.image = [SPTheme symbol:option.iconName size:17 weight:UIImageSymbolWeightSemibold];
        _iconView.tintColor = option.iconColor;
        [_iconBox addSubview:_iconView];

        _titleLabel = [UILabel new];
        _titleLabel.userInteractionEnabled = NO;
        _titleLabel.text = option.title;
        _titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightSemibold];
        _titleLabel.textColor = SPTheme.textPrimaryColor;
        _titleLabel.numberOfLines = 1;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _subtitleLabel = [UILabel new];
        _subtitleLabel.userInteractionEnabled = NO;
        _subtitleLabel.text = option.subtitle;
        _subtitleLabel.font = [SPTheme monospacedDigitFontOfSize:12 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = SPTheme.textSecondaryColor;
        _subtitleLabel.numberOfLines = 2;
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        _subtitleLabel.hidden = (option.subtitle.length == 0);

        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _subtitleLabel]];
        textStack.userInteractionEnabled = NO;
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.spacing = 2;
        [self addSubview:textStack];

        _checkView = [UIImageView new];
        _checkView.userInteractionEnabled = NO;
        _checkView.contentMode = UIViewContentModeScaleAspectFit;
        _checkView.image = [SPTheme symbol:(option.selected ? @"checkmark.circle.fill" : @"circle")
                                      size:20
                                    weight:(option.selected ? UIImageSymbolWeightSemibold : UIImageSymbolWeightRegular)];
        _checkView.tintColor = option.selected ? SPTheme.accentColor : SPTheme.textTertiaryColor;
        [self addSubview:_checkView];

        if (option.accessoryIconName.length > 0 && option.accessoryAction) {
            _accessoryButton = [SPScaleButton buttonWithType:UIButtonTypeSystem];
            [_accessoryButton sp_setSymbol:option.accessoryIconName size:15 weight:UIImageSymbolWeightMedium animated:NO];
            _accessoryButton.tintColor = SPTheme.textSecondaryColor;
            _accessoryButton.backgroundColor = [SPTheme.elevatedColor colorWithAlphaComponent:0.85];
            _accessoryButton.layer.cornerRadius = 18.0;
            _accessoryButton.layer.cornerCurve = kCACornerCurveContinuous;
            _accessoryButton.accessibilityLabel = option.accessoryAccessibilityLabel ?: NSLocalizedString(@"编辑", nil);
            [_accessoryButton addTarget:self action:@selector(handleAccessoryTap) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:_accessoryButton];
        }

        [_iconBox mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self).offset(12);
            make.centerY.equalTo(self);
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
        [_iconView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(self.iconBox);
            make.size.mas_equalTo(CGSizeMake(20, 20));
        }];
        [_checkView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.right.equalTo(self).offset(-12);
            make.centerY.equalTo(self);
            make.size.mas_equalTo(CGSizeMake(22, 22));
        }];
        if (_accessoryButton) {
            [_accessoryButton mas_makeConstraints:^(MASConstraintMaker *make) {
                make.right.equalTo(self.checkView.mas_left).offset(-8);
                make.centerY.equalTo(self);
                make.size.mas_equalTo(CGSizeMake(36, 36));
            }];
        }
        [textStack mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.iconBox.mas_right).offset(12);
            make.right.equalTo(self.accessoryButton ? self.accessoryButton.mas_left : self.checkView.mas_left).offset(-10);
            make.top.equalTo(self).offset(12);
            make.bottom.equalTo(self).offset(-12);
        }];
        [self mas_makeConstraints:^(MASConstraintMaker *make) {
            make.height.mas_greaterThanOrEqualTo(60);
        }];

        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
        [self refreshAppearance];
    }
    return self;
}

- (void)refreshAppearance {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.iconBox.backgroundColor = [self.option.iconColor colorWithAlphaComponent:(isLight ? 0.14 : 0.18)];
    if (self.option.selected) {
        self.backgroundColor = [SPTheme.accentColor colorWithAlphaComponent:(isLight ? 0.10 : 0.14)];
        self.layer.borderWidth = 1.5;
        self.layer.borderColor = [[SPTheme.accentColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:(isLight ? 0.65 : 0.78)].CGColor;
    } else {
        self.backgroundColor = SPTheme.highlightColor;
        self.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    }
    if (self.accessoryButton) {
        self.accessoryButton.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.accessoryButton.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self refreshAppearance];
    }
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.14
                          delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                     animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
        self.alpha = highlighted ? 0.90 : 1.0;
    } completion:nil];
}

- (void)handleTap {
    if (self.onTap) self.onTap();
}

- (void)handleAccessoryTap {
    if (self.onAccessoryTap) self.onAccessoryTap();
}

@end

typedef NS_ENUM(NSInteger, SPSettingsSheetMode) {
    SPSettingsSheetModeOptions = 0,
    SPSettingsSheetModeConfirm,
    SPSettingsSheetModeTextInput,
};

@interface SPSettingsSheetController : UIViewController <UITextFieldDelegate>
@property (nonatomic, assign) SPSettingsSheetMode mode;
@property (nonatomic, copy) NSString *sheetTitle;
@property (nonatomic, copy, nullable) NSString *sheetSubtitle;
@property (nonatomic, copy, nullable) NSString *headerIconName;
@property (nonatomic, strong, nullable) UIColor *headerIconColor;
@property (nonatomic, copy, nullable) NSArray<SPSettingsSheetOption *> *options;
@property (nonatomic, copy, nullable) NSString *primaryTitle;
@property (nonatomic, assign) BOOL primaryDestructive;
@property (nonatomic, copy, nullable) void (^primaryAction)(void);
@property (nonatomic, copy, nullable) NSString *initialText;
@property (nonatomic, copy, nullable) NSString *placeholderText;
@property (nonatomic, copy, nullable) NSString *resetDefaultText;
@property (nonatomic, copy, nullable) void (^textSubmitAction)(NSString *value);

@property (nonatomic, strong) UIView *backdropView;
@property (nonatomic, strong) UIView *sheetView;
@property (nonatomic, strong) MASConstraint *sheetBottomConstraint;
@property (nonatomic, strong, nullable) UIView *inputContainer;
@property (nonatomic, strong, nullable) UITextField *inputField;
@property (nonatomic, strong) NSMutableArray<SPSettingsOptionCard *> *optionCards;
@property (nonatomic, assign) BOOL hasAnimatedIn;
@property (nonatomic, assign) BOOL isDismissing;
@end

@implementation SPSettingsSheetController

+ (instancetype)optionsSheetWithTitle:(NSString *)title
                             subtitle:(nullable NSString *)subtitle
                           headerIcon:(nullable NSString *)iconName
                      headerIconColor:(nullable UIColor *)iconColor
                              options:(NSArray<SPSettingsSheetOption *> *)options {
    SPSettingsSheetController *vc = [SPSettingsSheetController new];
    vc.mode = SPSettingsSheetModeOptions;
    vc.sheetTitle = title;
    vc.sheetSubtitle = subtitle;
    vc.headerIconName = iconName;
    vc.headerIconColor = iconColor;
    vc.options = options;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return vc;
}

+ (instancetype)confirmSheetWithTitle:(NSString *)title
                             subtitle:(nullable NSString *)subtitle
                           headerIcon:(nullable NSString *)iconName
                      headerIconColor:(nullable UIColor *)iconColor
                         primaryTitle:(NSString *)primaryTitle
                          destructive:(BOOL)destructive
                               action:(void (^)(void))action {
    SPSettingsSheetController *vc = [SPSettingsSheetController new];
    vc.mode = SPSettingsSheetModeConfirm;
    vc.sheetTitle = title;
    vc.sheetSubtitle = subtitle;
    vc.headerIconName = iconName;
    vc.headerIconColor = iconColor;
    vc.primaryTitle = primaryTitle;
    vc.primaryDestructive = destructive;
    vc.primaryAction = action;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return vc;
}

+ (instancetype)inputSheetWithTitle:(NSString *)title
                           subtitle:(nullable NSString *)subtitle
                        initialText:(nullable NSString *)initialText
                        placeholder:(nullable NSString *)placeholder
                   resetDefaultText:(nullable NSString *)resetDefaultText
                       primaryTitle:(NSString *)primaryTitle
                           onSubmit:(void (^)(NSString *value))onSubmit {
    SPSettingsSheetController *vc = [SPSettingsSheetController new];
    vc.mode = SPSettingsSheetModeTextInput;
    vc.sheetTitle = title;
    vc.sheetSubtitle = subtitle;
    vc.headerIconName = @"link";
    vc.headerIconColor = SPTheme.socialBlueColor;
    vc.initialText = initialText;
    vc.placeholderText = placeholder;
    vc.resetDefaultText = resetDefaultText;
    vc.primaryTitle = primaryTitle;
    vc.textSubmitAction = onSubmit;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return vc;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.overrideUserInterfaceStyle = SPTheme.interfaceStyle;
    _optionCards = [NSMutableArray array];

    _backdropView = [UIView new];
    _backdropView.alpha = 0.0;
    UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissSheet)];
    [_backdropView addGestureRecognizer:dismissTap];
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
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleSheetPan:)];
    [_sheetView addGestureRecognizer:pan];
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
    if (self.mode == SPSettingsSheetModeOptions) {
        UIStackView *optStack = [UIStackView new];
        optStack.axis = UILayoutConstraintAxisVertical;
        optStack.spacing = 10;
        for (SPSettingsSheetOption *opt in self.options) {
            SPSettingsOptionCard *card = [[SPSettingsOptionCard alloc] initWithOption:opt];
            card.onTap = ^{
                [SPHaptics light];
                void (^act)(void) = opt.action;
                [weakSelf dismissSheetWithCompletion:act];
            };
            if (opt.accessoryAction) {
                card.onAccessoryTap = ^{
                    [SPHaptics light];
                    void (^acc)(void) = opt.accessoryAction;
                    [weakSelf dismissSheetWithCompletion:acc];
                };
            }
            [self.optionCards addObject:card];
            [optStack addArrangedSubview:card];
        }
        [contentStack addArrangedSubview:optStack];
        [contentStack setCustomSpacing:14 afterView:optStack];

        SPScaleButton *cancelBtn = [self makePillButtonWithTitle:NSLocalizedString(@"取消", nil)
                                                      background:SPTheme.highlightColor
                                                      titleColor:SPTheme.textPrimaryColor
                                                          height:46];
        [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];
        [contentStack addArrangedSubview:cancelBtn];
    } else if (self.mode == SPSettingsSheetModeConfirm) {
        UIColor *bg = self.primaryDestructive ? SPTheme.dangerColor : SPTheme.selectedChipBackgroundColor;
        UIColor *fg = self.primaryDestructive
            ? UIColor.whiteColor
            : [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
                return (tc.userInterfaceStyle == UIUserInterfaceStyleLight) ? UIColor.whiteColor : UIColor.blackColor;
            }];
        SPScaleButton *primaryBtn = [self makePillButtonWithTitle:(self.primaryTitle ?: NSLocalizedString(@"确定", nil))
                                                       background:bg
                                                       titleColor:fg
                                                           height:48];
        [primaryBtn addTarget:self action:@selector(handlePrimaryConfirm) forControlEvents:UIControlEventTouchUpInside];
        [contentStack addArrangedSubview:primaryBtn];
        [contentStack setCustomSpacing:10 afterView:primaryBtn];

        SPScaleButton *cancelBtn = [self makePillButtonWithTitle:NSLocalizedString(@"取消", nil)
                                                      background:SPTheme.highlightColor
                                                      titleColor:SPTheme.textPrimaryColor
                                                          height:46];
        [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];
        [contentStack addArrangedSubview:cancelBtn];
    } else if (self.mode == SPSettingsSheetModeTextInput) {
        _inputContainer = [UIView new];
        _inputContainer.backgroundColor = SPTheme.highlightColor;
        _inputContainer.layer.cornerRadius = SPRadiusSM;
        _inputContainer.layer.cornerCurve = kCACornerCurveContinuous;
        _inputContainer.layer.borderWidth = 1.5;

        _inputField = [UITextField new];
        _inputField.text = self.initialText;
        _inputField.placeholder = self.placeholderText;
        _inputField.font = [SPTheme monospacedDigitFontOfSize:15 weight:UIFontWeightMedium];
        _inputField.textColor = SPTheme.textPrimaryColor;
        _inputField.tintColor = SPTheme.accentColor;
        _inputField.keyboardType = UIKeyboardTypeURL;
        _inputField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        _inputField.autocorrectionType = UITextAutocorrectionTypeNo;
        _inputField.clearButtonMode = UITextFieldViewModeWhileEditing;
        _inputField.returnKeyType = UIReturnKeyDone;
        _inputField.delegate = self;
        [_inputContainer addSubview:_inputField];
        [_inputField mas_makeConstraints:^(MASConstraintMaker *make) {
            make.left.equalTo(self.inputContainer).offset(14);
            make.right.equalTo(self.inputContainer).offset(-10);
            make.top.bottom.equalTo(self.inputContainer);
            make.height.mas_equalTo(48);
        }];
        [contentStack addArrangedSubview:_inputContainer];

        if (self.resetDefaultText.length > 0) {
            SPScaleButton *resetBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
            [resetBtn setTitle:NSLocalizedString(@"恢复默认地址", nil) forState:UIControlStateNormal];
            [resetBtn setImage:[SPTheme symbol:@"arrow.counterclockwise" size:12 weight:UIImageSymbolWeightSemibold] forState:UIControlStateNormal];
            resetBtn.tintColor = SPTheme.accentColor;
            resetBtn.titleLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightSemibold];
            resetBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
            [resetBtn addTarget:self action:@selector(handleResetDefault) forControlEvents:UIControlEventTouchUpInside];
            UIView *resetRow = [UIView new];
            [resetRow addSubview:resetBtn];
            [resetBtn mas_makeConstraints:^(MASConstraintMaker *make) {
                make.left.equalTo(resetRow).offset(2);
                make.top.bottom.equalTo(resetRow);
                make.height.mas_equalTo(28);
            }];
            [contentStack addArrangedSubview:resetRow];
        }

        UIColor *primaryTextColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return (tc.userInterfaceStyle == UIUserInterfaceStyleLight) ? UIColor.whiteColor : UIColor.blackColor;
        }];
        SPScaleButton *saveBtn = [self makePillButtonWithTitle:(self.primaryTitle ?: NSLocalizedString(@"保存并切换", nil))
                                                    background:SPTheme.accentColor
                                                    titleColor:primaryTextColor
                                                        height:48];
        [saveBtn addTarget:self action:@selector(handleTextSubmit) forControlEvents:UIControlEventTouchUpInside];

        SPScaleButton *cancelBtn = [self makePillButtonWithTitle:NSLocalizedString(@"取消", nil)
                                                      background:SPTheme.highlightColor
                                                      titleColor:SPTheme.textPrimaryColor
                                                          height:48];
        [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];

        UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[cancelBtn, saveBtn]];
        btnRow.axis = UILayoutConstraintAxisHorizontal;
        btnRow.distribution = UIStackViewDistributionFillEqually;
        btnRow.spacing = 10;
        [contentStack addArrangedSubview:btnRow];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(keyboardWillChangeFrame:)
                                                     name:UIKeyboardWillChangeFrameNotification
                                                   object:nil];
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
        make.left.equalTo(self.sheetView).offset(14);
        make.right.equalTo(self.sheetView).offset(-14);
        make.bottom.equalTo(self.sheetView).offset(-14);
    }];

    [self applySheetAppearance];
}

- (SPScaleButton *)makePillButtonWithTitle:(NSString *)title
                                background:(UIColor *)background
                                titleColor:(UIColor *)titleColor
                                    height:(CGFloat)height {
    SPScaleButton *btn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:titleColor forState:UIControlStateNormal];
    btn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    btn.backgroundColor = background;
    btn.layer.cornerRadius = height * 0.5;
    btn.layer.cornerCurve = kCACornerCurveContinuous;
    [btn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(height);
    }];
    return btn;
}

- (void)applySheetAppearance {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    self.backdropView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:(isLight ? 0.34 : 0.56)];
    self.sheetView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.sheetView.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    self.sheetView.layer.shadowOpacity = isLight ? 0.16f : 0.42f;
    if (self.inputContainer) {
        UIColor *ring = self.inputField.isFirstResponder ? SPTheme.accentColor : SPTheme.separatorColor;
        self.inputContainer.layer.borderColor = [ring resolvedColorWithTraitCollection:tc].CGColor;
    }
    for (SPSettingsOptionCard *card in self.optionCards) {
        [card refreshAppearance];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applySheetAppearance];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.hasAnimatedIn) return;
    self.hasAnimatedIn = YES;
    self.sheetView.transform = CGAffineTransformMakeTranslation(0, 44);
    [UIView animateWithDuration:0.32
                          delay:0
         usingSpringWithDamping:0.88
          initialSpringVelocity:0.2
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self.backdropView.alpha = 1.0;
        self.sheetView.alpha = 1.0;
        self.sheetView.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) {
        if (self.mode == SPSettingsSheetModeTextInput) {
            [self.inputField becomeFirstResponder];
            [self applySheetAppearance];
        }
    }];
}

- (void)handleSheetPan:(UIPanGestureRecognizer *)pan {
    CGPoint trans = [pan translationInView:self.view];
    CGPoint vel = [pan velocityInView:self.view];
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGFloat dy = trans.y >= 0 ? trans.y : trans.y * 0.14;
        self.sheetView.transform = CGAffineTransformMakeTranslation(0, dy);
        CGFloat progress = MIN(MAX(trans.y / 180.0, 0.0), 1.0);
        self.backdropView.alpha = 1.0 - progress * 0.45;
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (trans.y > 68.0 || vel.y > 650.0) {
            [self dismissSheet];
        } else {
            [UIView animateWithDuration:0.28
                                  delay:0
                 usingSpringWithDamping:0.85
                  initialSpringVelocity:0
                                options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                             animations:^{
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

- (void)handlePrimaryConfirm {
    [SPHaptics medium];
    void (^act)(void) = self.primaryAction;
    [self dismissSheetWithCompletion:act];
}

- (void)handleResetDefault {
    [SPHaptics light];
    self.inputField.text = self.resetDefaultText;
}

- (void)handleTextSubmit {
    [SPHaptics medium];
    NSString *value = self.inputField.text ?: @"";
    void (^submit)(NSString *) = self.textSubmitAction;
    [self dismissSheetWithCompletion:^{
        if (submit) submit(value);
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self handleTextSubmit];
    return YES;
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self applySheetAppearance];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [self applySheetAppearance];
}

- (void)dismissSheet {
    [self dismissSheetWithCompletion:nil];
}

- (void)dismissSheetWithCompletion:(void (^ _Nullable)(void))completion {
    if (self.isDismissing) return;
    self.isDismissing = YES;
    [self.view endEditing:YES];
    [UIView animateWithDuration:0.20
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        self.backdropView.alpha = 0.0;
        self.sheetView.alpha = 0.0;
        self.sheetView.transform = CGAffineTransformMakeTranslation(0, 28);
    } completion:^(BOOL finished) {
        [self dismissViewControllerAnimated:NO completion:completion];
    }];
}

@end

#pragma mark - SPSettingsViewController

@interface SPSettingsViewController () <UITableViewDataSource, UITableViewDelegate, SPAuthObserver>
@property (nonatomic, strong) UIView *navBar;
@property (nonatomic, strong) UIView *navDivider;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray<SPSettingsSection *> *sections;
@property (nonatomic, copy, nullable) NSString *lastAPILatencyText;
@end

@implementation SPSettingsViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    [self setupViews];
    [[SPAuthService shared] addObserver:self];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rebuildSections)
                                                 name:SPAuthUserProfileDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rebuildSections)
                                                 name:SPSocialStateDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange)
                                                 name:SPThemeDidChangeNotification
                                               object:nil];
    [self rebuildSections];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuildSections];
}

- (void)themeDidChange {
    [UIView performWithoutAnimation:^{
        [self setNeedsStatusBarAppearanceUpdate];
        self.view.backgroundColor = SPTheme.backgroundColor;
        self.navBar.backgroundColor = SPTheme.backgroundColor;
        self.tableView.backgroundColor = SPTheme.backgroundColor;
        self.tableView.separatorColor = SPTheme.separatorColor;
        [self rebuildSections];
        [self.tableView layoutIfNeeded];
    }];
}

- (void)setupViews {
    _navBar = [UIView new];
    _navBar.backgroundColor = SPTheme.backgroundColor;
    [self.view addSubview:_navBar];

    SPScaleButton *backBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [backBtn sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    backBtn.tintColor = SPTheme.textPrimaryColor;
    [backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [_navBar addSubview:backBtn];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = NSLocalizedString(@"设置与隐私", nil);
    titleLabel.font = SPTheme.title1Font;
    titleLabel.textColor = SPTheme.textPrimaryColor;
    [_navBar addSubview:titleLabel];

    _navDivider = [UIView new];
    _navDivider.backgroundColor = SPTheme.separatorColor;
    _navDivider.alpha = 0.0;
    [_navBar addSubview:_navDivider];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _tableView.backgroundColor = SPTheme.backgroundColor;
    _tableView.separatorColor = SPTheme.separatorColor;
    _tableView.separatorInset = UIEdgeInsetsMake(0, 54, 0, 16);
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 66;
    _tableView.contentInset = UIEdgeInsetsMake(8, 0, 16, 0);
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPSettingsCell.class forCellReuseIdentifier:[SPSettingsCell reuseId]];
    [self.view addSubview:_tableView];

    [_navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(48);
    }];
    [backBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.navBar).offset(8);
        make.bottom.equalTo(self.navBar).offset(-2);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(backBtn.mas_right).offset(4);
        make.centerY.equalTo(backBtn);
    }];
    [_navDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.navBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.navBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
}

- (void)rebuildSections {
    __weak typeof(self) weakSelf = self;
    SPAuthService *auth = [SPAuthService shared];
    SPAudioCacheManager *audioCache = [SPAudioCacheManager shared];
    SPMusicRepository *repo = [SPMusicRepository shared];
    SPPlayerService *player = [SPPlayerService shared];

    // 1. 体验（深色开关已保留在抽屉栏，避免重复；所有图标统一为 Spotify 单色线性）
    SPSettingsRow *hapticRow = [SPSettingsRow rowWithIcon:@"hand.tap"
                                                iconColor:SPTheme.textPrimaryColor
                                                    title:NSLocalizedString(@"触感反馈", nil)
                                                 subtitle:nil];
    hapticRow.accessoryType = SPSettingsAccessoryTypeSwitch;
    hapticRow.switchOn = SPHaptics.isEnabled;
    hapticRow.switchHandler = ^(BOOL isOn) {
        SPHaptics.enabled = isOn;
    };

    SPSettingsRow *onboardingRow = [SPSettingsRow rowWithIcon:@"sparkles.rectangle.stack"
                                                    iconColor:SPTheme.textPrimaryColor
                                                        title:NSLocalizedString(@"重新查看新手引导", nil)
                                                     subtitle:nil];
    onboardingRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
    onboardingRow.action = ^{ [weakSelf openOnboardingReplay]; };

    SPSettingsSection *secAppearance = [SPSettingsSection new];
    secAppearance.title = NSLocalizedString(@"体验", nil);
    secAppearance.rows = @[hapticRow, onboardingRow];

    // 2. 账号与安全
    SPSettingsSection *secAuth = [SPSettingsSection new];
    secAuth.title = NSLocalizedString(@"账号与安全", nil);
    if (auth.isLoggedIn) {
        SPUser *u = auth.currentUser;
        SPSocialUser *meProfile = [SPSocialManager shared].meProfile;
        NSString *displayNick = (meProfile.nickname.length > 0) ? meProfile.nickname : u.nickname;
        NSString *displaySub = (meProfile.username.length > 0)
            ? [NSString stringWithFormat:@"@%@", meProfile.username]
            : u.displayHandle;
        SPSettingsRow *profileRow = [SPSettingsRow rowWithIcon:@"person.crop.circle"
                                                     iconColor:SPTheme.textPrimaryColor
                                                         title:displayNick
                                                      subtitle:displaySub];
        profileRow.trailingText = u.planName ?: @"Premium";

        SPSettingsRow *logoutRow = [SPSettingsRow rowWithIcon:@"rectangle.portrait.and.arrow.right"
                                                    iconColor:SPTheme.dangerColor
                                                        title:NSLocalizedString(@"退出当前账号", nil)
                                                     subtitle:nil];
        logoutRow.titleColor = SPTheme.dangerColor;
        logoutRow.action = ^{ [weakSelf confirmLogout]; };

        if ([SPSocialManager shared].isCloudSessionActive) {
            SPSocialUser *me = [SPSocialManager shared].meProfile;
            SPSettingsRow *secQRow = [SPSettingsRow rowWithIcon:@"shield"
                                                      iconColor:SPTheme.textPrimaryColor
                                                          title:NSLocalizedString(@"密保问题", nil)
                                                       subtitle:(me.hasSecurityQuestion && me.securityQuestion.length > 0
                                                                 ? me.securityQuestion
                                                                 : NSLocalizedString(@"未设置", nil))];
            secQRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
            secQRow.action = ^{ [weakSelf promptConfigureSecurityQuestion]; };

            SPSettingsRow *chgPwdRow = [SPSettingsRow rowWithIcon:@"lock.rotation"
                                                        iconColor:SPTheme.textPrimaryColor
                                                            title:NSLocalizedString(@"修改登录密码", nil)
                                                         subtitle:nil];
            chgPwdRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
            chgPwdRow.action = ^{ [weakSelf promptChangePassword]; };

            SPSettingsRow *recoveryRow = [SPSettingsRow rowWithIcon:@"key.viewfinder"
                                                          iconColor:SPTheme.textPrimaryColor
                                                              title:NSLocalizedString(@"备用恢复码", nil)
                                                           subtitle:nil];
            recoveryRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
            recoveryRow.action = ^{ [weakSelf promptRegenerateRecoveryCode]; };

            secAuth.rows = @[profileRow, secQRow, chgPwdRow, recoveryRow, logoutRow];
        } else {
            secAuth.rows = @[profileRow, logoutRow];
        }
    } else {
        SPSettingsRow *loginRow = [SPSettingsRow rowWithIcon:@"person.badge.plus"
                                                   iconColor:SPTheme.textPrimaryColor
                                                       title:NSLocalizedString(@"登录 / 注册", nil)
                                                    subtitle:NSLocalizedString(@"游客模式", nil)];
        loginRow.titleColor = SPTheme.textPrimaryColor;
        loginRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
        loginRow.action = ^{ [weakSelf openAuthPage]; };
        secAuth.rows = @[loginRow];
    }

    // 3. 播放
    SPSettingsRow *preloadRow = [SPSettingsRow rowWithIcon:@"bolt"
                                                 iconColor:SPTheme.textPrimaryColor
                                                     title:NSLocalizedString(@"上下首预加载", nil)
                                                  subtitle:nil];
    preloadRow.accessoryType = SPSettingsAccessoryTypeSwitch;
    preloadRow.switchOn = player.isPreloadEnabled;
    preloadRow.switchHandler = ^(BOOL isOn) {
        player.preloadEnabled = isOn;
    };

    SPSettingsRow *bgRow = [SPSettingsRow rowWithIcon:@"hifispeaker.2"
                                            iconColor:SPTheme.textPrimaryColor
                                                title:NSLocalizedString(@"后台播放与灵动岛", nil)
                                             subtitle:nil];
    bgRow.trailingText = NSLocalizedString(@"已启用", nil);

    SPSettingsSection *secPlayback = [SPSettingsSection new];
    secPlayback.title = NSLocalizedString(@"播放", nil);
    secPlayback.rows = @[preloadRow, bgRow];

    // 4. 存储与缓存
    double hitRate = audioCache.totalRequestCount > 0
        ? (audioCache.totalHitCount * 100.0 / audioCache.totalRequestCount) : 0.0;

    SPSettingsRow *l1Row = [SPSettingsRow rowWithIcon:@"memorychip"
                                            iconColor:SPTheme.textPrimaryColor
                                                title:NSLocalizedString(@"内存缓存", nil)
                                             subtitle:[NSString stringWithFormat:NSLocalizedString(@"%lu 首 · %lu 条地址", nil),
                                                       (unsigned long)audioCache.memoryAssetCount,
                                                       (unsigned long)audioCache.resolvedURLCount]];
    SPSettingsRow *l2Row = [SPSettingsRow rowWithIcon:@"internaldrive"
                                            iconColor:SPTheme.textPrimaryColor
                                                title:NSLocalizedString(@"磁盘音频缓存", nil)
                                             subtitle:[NSString stringWithFormat:NSLocalizedString(@"%lu 首 · 命中 %.0f%%", nil),
                                                       (unsigned long)audioCache.diskCachedTrackCount, hitRate]];
    l2Row.trailingText = [NSString stringWithFormat:@"%.1f MB", audioCache.diskCacheBytes / (1024.0 * 1024.0)];

    SPSettingsRow *l3Row = [SPSettingsRow rowWithIcon:@"square.stack.3d.up"
                                            iconColor:SPTheme.textPrimaryColor
                                                title:NSLocalizedString(@"元数据缓存", nil)
                                             subtitle:[NSString stringWithFormat:NSLocalizedString(@"%lu 条 · 命中 %lu 次", nil),
                                                       (unsigned long)repo.cachedEntryCount,
                                                       (unsigned long)repo.cacheHitCount]];

    SPSettingsRow *clearRow = [SPSettingsRow rowWithIcon:@"trash"
                                               iconColor:SPTheme.dangerColor
                                                   title:NSLocalizedString(@"清空全部缓存", nil)
                                                subtitle:nil];
    clearRow.titleColor = SPTheme.dangerColor;
    clearRow.action = ^{ [weakSelf clearAllCaches]; };

    SPSettingsSection *secCache = [SPSettingsSection new];
    secCache.title = NSLocalizedString(@"缓存", nil);
    secCache.rows = @[l1Row, l2Row, l3Row, clearRow];

    // 5. 服务与数据源
    SPSettingsRow *srcRow = [SPSettingsRow rowWithIcon:@"antenna.radiowaves.left.and.right"
                                             iconColor:SPTheme.textPrimaryColor
                                                 title:NSLocalizedString(@"音乐数据源", nil)
                                              subtitle:repo.sourceName];
    srcRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
    srcRow.action = ^{ [weakSelf chooseMusicSource]; };

    SPSettingsRow *latencyRow = [SPSettingsRow rowWithIcon:@"speedometer"
                                                 iconColor:SPTheme.textPrimaryColor
                                                     title:NSLocalizedString(@"测试当前 API 连接与延迟", nil)
                                                  subtitle:(self.lastAPILatencyText ?: NSLocalizedString(@"点按探测音乐源实时响应速度", nil))];
    latencyRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
    latencyRow.action = ^{ [weakSelf testMusicAPILatency]; };

    SPSettingsRow *authSrcRow = [SPSettingsRow rowWithIcon:@"key"
                                                 iconColor:SPTheme.textPrimaryColor
                                                     title:NSLocalizedString(@"认证通道", nil)
                                                  subtitle:auth.provider.providerName];
    authSrcRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
    authSrcRow.action = ^{ [weakSelf chooseAuthProvider]; };

    SPSettingsRow *socialServerRow = [SPSettingsRow rowWithIcon:@"server.rack"
                                                      iconColor:SPTheme.textPrimaryColor
                                                          title:NSLocalizedString(@"云端社交服务器", nil)
                                                       subtitle:[SPSocialAPIClient baseURLString]];
    socialServerRow.accessoryType = SPSettingsAccessoryTypeDisclosure;
    socialServerRow.action = ^{ [weakSelf promptSocialBaseURL]; };

    SPSettingsSection *secSource = [SPSettingsSection new];
    secSource.title = NSLocalizedString(@"服务", nil);
    secSource.rows = @[srcRow, latencyRow, authSrcRow, socialServerRow];

    self.sections = @[secAppearance, secAuth, secPlayback, secCache, secSource];
    [self.tableView reloadData];
}

#pragma mark - Actions

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)openOnboardingReplay {
    [SPHaptics light];
    SPOnboardingViewController *onboarding = [SPOnboardingViewController new];
    onboarding.replayMode = YES;
    onboarding.modalPresentationStyle = UIModalPresentationFullScreen;
    UIViewController *presenter = self.view.window.rootViewController ?: self;
    while (presenter.presentedViewController) {
        presenter = presenter.presentedViewController;
    }
    [presenter presentViewController:onboarding animated:YES completion:nil];
}

- (void)openAuthPage {
    [SPHaptics light];
    UIViewController *root = self.view.window.rootViewController;
    if ([root isKindOfClass:SPRootViewController.class]) {
        [(SPRootViewController *)root presentAuthFlow];
    }
}

- (void)presentSheet:(SPSettingsSheetController *)sheet {
    UIViewController *presenter = self.view.window.rootViewController ?: self;
    while (presenter.presentedViewController) {
        presenter = presenter.presentedViewController;
    }
    [presenter presentViewController:sheet animated:NO completion:nil];
}

- (void)confirmLogout {
    [SPHaptics medium];
    SPSettingsSheetController *sheet = [SPSettingsSheetController
        confirmSheetWithTitle:NSLocalizedString(@"退出当前账号", nil)
                     subtitle:NSLocalizedString(@"退出后将停止当前播放并返回登录欢迎页，你的本地歌单与收听统计会安全保留。", nil)
                   headerIcon:@"rectangle.portrait.and.arrow.right"
              headerIconColor:SPTheme.dangerColor
                 primaryTitle:NSLocalizedString(@"退出登录", nil)
                  destructive:YES
                       action:^{
        [[SPAuthService shared] logout];
        [SceneDelegate setHasEnteredGuestMode:NO];
        [[SceneDelegate shared] transitionToAuthWelcomeAnimated:YES];
    }];
    [self presentSheet:sheet];
}

- (void)clearAllCaches {
    [SPHaptics medium];
    [[SPAudioCacheManager shared] clearAllCaches];
    [[SPMusicRepository shared] clearMetadataCaches];
    [UIImage sp_clearDominantColorCache];
    [SDImageCache.sharedImageCache clearMemory];
    __weak typeof(self) weakSelf = self;
    [SDImageCache.sharedImageCache clearDiskOnCompletion:^{
        [weakSelf rebuildSections];
    }];
    [self rebuildSections];
    [SPToast showMessage:NSLocalizedString(@"全部缓存已清空", nil)];
}

- (void)chooseMusicSource {
    [SPHaptics light];
    BOOL isNetease = [[SPMusicRepository shared].source isKindOfClass:SPNeteaseMusicSource.class];
    NSString *currentBaseURL = [SPNeteaseSession baseURLString];

    __weak typeof(self) weakSelf = self;
    SPSettingsSheetOption *neteaseOption = [SPSettingsSheetOption
        optionWithIcon:@"antenna.radiowaves.left.and.right"
             iconColor:SPTheme.accentColor
                 title:NSLocalizedString(@"默认网易云 API", nil)
              subtitle:currentBaseURL
              selected:isNetease
                action:^{
        [[NSUserDefaults standardUserDefaults] setObject:@"netease" forKey:@"sp_music_source_type_v1"];
        [SPNeteaseSession shared].anonymousCookie = nil;
        [[SPPlayerService shared] resetToEmptyState];
        [SPMusicRepository shared].source = [SPNeteaseMusicSource new];
        [weakSelf rebuildSections];
        [SPToast showMessage:NSLocalizedString(@"已切换至网易云音乐 API", nil)];
    }];
    neteaseOption.accessoryIconName = @"pencil";
    neteaseOption.accessoryAccessibilityLabel = NSLocalizedString(@"修改 API 地址", nil);
    neteaseOption.accessoryAction = ^{
        [weakSelf promptCustomBaseURL];
    };

    SPSettingsSheetOption *mockOption = [SPSettingsSheetOption
        optionWithIcon:@"music.note.list"
             iconColor:SPTheme.socialBlueColor
                 title:NSLocalizedString(@"本地 Mock 数据", nil)
              subtitle:NSLocalizedString(@"内置离线示例歌单与音频，无网络时可用", nil)
              selected:!isNetease
                action:^{
        [[NSUserDefaults standardUserDefaults] setObject:@"mock" forKey:@"sp_music_source_type_v1"];
        [[SPPlayerService shared] resetToEmptyState];
        [SPMusicRepository shared].source = [SPMockMusicSource new];
        [weakSelf rebuildSections];
        [SPToast showMessage:NSLocalizedString(@"已切换至本地 Mock 数据", nil)];
    }];

    SPSettingsSheetController *sheet = [SPSettingsSheetController
        optionsSheetWithTitle:NSLocalizedString(@"切换音乐数据源", nil)
                     subtitle:NSLocalizedString(@"点击右侧编辑图标可自定义网易云 API 服务地址", nil)
                   headerIcon:@"waveform.path"
              headerIconColor:SPTheme.socialBlueColor
                      options:@[neteaseOption, mockOption]];
    [self presentSheet:sheet];
}

- (void)testMusicAPILatency {
    NSString *base = [SPNeteaseSession baseURLString];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/playlist/hot", base]];
    if (!url) {
        [SPToast showMessage:NSLocalizedString(@"音乐源地址格式无效", nil)];
        return;
    }
    self.lastAPILatencyText = NSLocalizedString(@"正在探测连接速度…", nil);
    [self rebuildSections];
    [SPToast showMessage:NSLocalizedString(@"正在测试音乐源连接…", nil)];
    NSTimeInterval start = CFAbsoluteTimeGetCurrent();
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8.0];
    __weak typeof(self) weakSelf = self;
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger ms = (NSInteger)llround((CFAbsoluteTimeGetCurrent() - start) * 1000.0);
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *result;
            if (error || status < 200 || status >= 400) {
                result = [NSString stringWithFormat:NSLocalizedString(@"暂不可用（HTTP %ld）", nil), (long)status];
                [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"音乐源%@", nil), result]];
            } else {
                result = [NSString stringWithFormat:NSLocalizedString(@"连接正常 · 延迟 %ld ms", nil), (long)ms];
                [SPToast showMessage:result];
            }
            weakSelf.lastAPILatencyText = result;
            [weakSelf rebuildSections];
        });
    }] resume];
}

- (void)promptCustomBaseURL {
    __weak typeof(self) weakSelf = self;
    SPSettingsSheetController *sheet = [SPSettingsSheetController
        inputSheetWithTitle:NSLocalizedString(@"修改网易云 API 地址", nil)
                   subtitle:NSLocalizedString(@"输入 NeteaseCloudMusicApi 服务根地址", nil)
                initialText:[SPNeteaseSession baseURLString]
                placeholder:SPNeteaseDefaultBaseURL
           resetDefaultText:SPNeteaseDefaultBaseURL
               primaryTitle:NSLocalizedString(@"保存并切换", nil)
                   onSubmit:^(NSString *input) {
        SPNeteaseSession.baseURLString = input;
        NSString *resolved = [SPNeteaseSession baseURLString];
        [[NSUserDefaults standardUserDefaults] setObject:@"netease" forKey:@"sp_music_source_type_v1"];
        [SPNeteaseSession shared].anonymousCookie = nil;
        [[SPPlayerService shared] resetToEmptyState];
        [SPMusicRepository shared].source = [[SPNeteaseMusicSource alloc] initWithBaseURLString:resolved];
        [weakSelf rebuildSections];
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"已切换 API：%@", nil), resolved]];
    }];
    [self presentSheet:sheet];
}

- (void)chooseAuthProvider {
    [SPHaptics light];
    id<SPAuthProvider> provider = [SPAuthService shared].provider;
    BOOL isCloudAuth = [provider isKindOfClass:SPCloudAuthProvider.class];
    BOOL isLocalAuth = [provider isKindOfClass:SPLocalAuthProvider.class];

    __weak typeof(self) weakSelf = self;
    SPSettingsSheetOption *cloudOption = [SPSettingsSheetOption
        optionWithIcon:@"icloud.and.arrow.up.fill"
             iconColor:SPTheme.accentColor
                 title:NSLocalizedString(@"云端社交账号（推荐）", nil)
              subtitle:[NSString stringWithFormat:NSLocalizedString(@"支持好友、私聊、状态与一起听 · %@", nil), [SPSocialAPIClient baseURLString]]
              selected:isCloudAuth
                action:^{
        [[NSUserDefaults standardUserDefaults] setObject:@"cloud" forKey:@"sp_auth_provider_type_v1"];
        [SPAuthService shared].provider = [SPCloudAuthProvider new];
        [[SPSocialManager shared] syncWithCurrentAuthUser];
        [weakSelf rebuildSections];
        [SPToast showMessage:NSLocalizedString(@"已切换为云端社交账号", nil)];
    }];
    cloudOption.accessoryIconName = @"pencil";
    cloudOption.accessoryAccessibilityLabel = NSLocalizedString(@"修改社交服务器地址", nil);
    cloudOption.accessoryAction = ^{
        [weakSelf promptSocialBaseURL];
    };

    SPSettingsSheetOption *localOption = [SPSettingsSheetOption
        optionWithIcon:@"checkmark.shield.fill"
             iconColor:SPTheme.socialBlueColor
                 title:NSLocalizedString(@"本地安全认证（离线）", nil)
              subtitle:NSLocalizedString(@"仅本地 Keychain 校验，无需服务器", nil)
              selected:isLocalAuth
                action:^{
        [[NSUserDefaults standardUserDefaults] setObject:@"local" forKey:@"sp_auth_provider_type_v1"];
        [SPAuthService shared].provider = [SPLocalAuthProvider new];
        [[SPSocialManager shared] syncWithCurrentAuthUser];
        [weakSelf rebuildSections];
        [SPToast showMessage:NSLocalizedString(@"已切换为本地安全认证", nil)];
    }];

    SPSettingsSheetOption *neteaseAuthOption = [SPSettingsSheetOption
        optionWithIcon:@"qrcode.viewfinder"
             iconColor:SPTheme.socialAmberColor
                 title:NSLocalizedString(@"网易云账号认证", nil)
              subtitle:NSLocalizedString(@"支持扫码登录并同步网易云个人歌单", nil)
              selected:(!isCloudAuth && !isLocalAuth)
                action:^{
        [[NSUserDefaults standardUserDefaults] setObject:@"netease" forKey:@"sp_auth_provider_type_v1"];
        [SPAuthService shared].provider = [SPNeteaseAuthProvider new];
        [[SPSocialManager shared] syncWithCurrentAuthUser];
        [weakSelf rebuildSections];
        [SPToast showMessage:NSLocalizedString(@"已切换为网易云账号认证", nil)];
    }];

    SPSettingsSheetController *sheet = [SPSettingsSheetController
        optionsSheetWithTitle:NSLocalizedString(@"切换认证通道", nil)
                     subtitle:NSLocalizedString(@"点击右侧编辑图标可修改自建云端社交后端地址（如 Sealos 域名）", nil)
                   headerIcon:@"key.fill"
              headerIconColor:SPTheme.socialBlueColor
                      options:@[cloudOption, localOption, neteaseAuthOption]];
    [self presentSheet:sheet];
}

- (void)promptSocialBaseURL {
    __weak typeof(self) weakSelf = self;
    SPSettingsSheetController *sheet = [SPSettingsSheetController
        inputSheetWithTitle:NSLocalizedString(@"云端社交服务器地址", nil)
                   subtitle:NSLocalizedString(@"本地开发可用 Mac 局域网地址；部署至 Sealos 后填入 https://xxx.bja.sealos.run", nil)
                initialText:[SPSocialAPIClient baseURLString]
                placeholder:SPSocialDefaultBaseURL
           resetDefaultText:SPSocialDefaultBaseURL
               primaryTitle:NSLocalizedString(@"保存地址", nil)
                   onSubmit:^(NSString *input) {
        SPSocialAPIClient.baseURLString = input;
        NSString *resolved = [SPSocialAPIClient baseURLString];
        [[SPSocialManager shared] syncWithCurrentAuthUser];
        [weakSelf rebuildSections];
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"社交服务地址已更新：%@", nil), resolved]];
    }];
    [self presentSheet:sheet];
}

- (void)promptConfigureSecurityQuestion {
    [SPHaptics light];
    NSArray<NSString *> *presets = @[
        NSLocalizedString(@"我最喜欢的歌手或乐队是？", nil),
        NSLocalizedString(@"我最喜欢的一首歌是？", nil),
        NSLocalizedString(@"我最喜欢的城市是？", nil),
        NSLocalizedString(@"我的第一只宠物叫什么？", nil),
    ];
    __weak typeof(self) weakSelf = self;
    NSString *currentQ = [SPSocialManager shared].meProfile.securityQuestion;
    NSMutableArray<SPBottomSheetOption *> *opts = [NSMutableArray array];
    for (NSString *q in presets) {
        [opts addObject:[SPBottomSheetOption optionWithIcon:@"shield.lefthalf.filled"
                                                  iconColor:SPTheme.socialBlueColor
                                                      title:q
                                                   subtitle:nil
                                                   selected:[currentQ isEqualToString:q]
                                                     action:^{
            [weakSelf promptSecurityQuestionAnswerForQuestion:q];
        }]];
    }
    SPBottomSheetController *picker = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"设置密保问题", nil)
                                                                            subtitle:NSLocalizedString(@"选择一个你最容易记住的问题，忘记密码时无需恢复码即可重置", nil)
                                                                          headerIcon:@"shield.lefthalf.filled"
                                                                     headerIconColor:SPTheme.socialBlueColor
                                                                             options:opts];
    [picker presentFrom:self];
}

- (void)promptSecurityQuestionAnswerForQuestion:(NSString *)question {
    SPBottomSheetField *pwdF = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"当前登录密码", nil) initialText:nil placeholder:NSLocalizedString(@"验证你的账号身份", nil)];
    pwdF.secureTextEntry = YES;
    SPBottomSheetField *ansF = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"密保答案", nil) initialText:nil placeholder:NSLocalizedString(@"输入密保答案（不区分大小写）", nil)];

    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"填写密保答案", nil)
                                                                        subtitle:[NSString stringWithFormat:NSLocalizedString(@"问题：%@", nil), question]
                                                                      headerIcon:@"shield.lefthalf.filled"
                                                                 headerIconColor:SPTheme.socialBlueColor
                                                                          fields:@[pwdF, ansF]
                                                                    primaryTitle:NSLocalizedString(@"保存密保", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *pwd = values[0] ?: @"";
        NSString *ans = [values[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (pwd.length == 0 || ans.length == 0) {
            [SPToast showMessage:NSLocalizedString(@"请填写当前密码与密保答案", nil)];
            return;
        }
        [[SPSocialAPIClient shared] setSecurityQuestion:question answer:ans currentPassword:pwd completion:^(SPSocialUser *updated, NSError *err) {
            if (err) {
                [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"设置密保失败", nil)];
                return;
            }
            [[SPSocialManager shared] refreshProfileAndCounts:^(SPSocialUser *me) {
                [weakSelf rebuildSections];
            }];
            [SPToast showMessage:NSLocalizedString(@"密保问题设置成功", nil)];
        }];
    }];
    [sheet presentFrom:self];
}

- (void)promptChangePassword {
    [SPHaptics light];
    SPBottomSheetField *oldF = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"当前密码", nil) initialText:nil placeholder:NSLocalizedString(@"输入当前登录密码", nil)];
    oldF.secureTextEntry = YES;
    SPBottomSheetField *newF = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"新密码", nil) initialText:nil placeholder:NSLocalizedString(@"至少 6 位新密码", nil)];
    newF.secureTextEntry = YES;
    SPBottomSheetField *cfmF = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"确认新密码", nil) initialText:nil placeholder:NSLocalizedString(@"再次输入新密码", nil)];
    cfmF.secureTextEntry = YES;

    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"修改登录密码", nil)
                                                                        subtitle:NSLocalizedString(@"修改后请使用新密码登录云端社交账号", nil)
                                                                      headerIcon:@"lock.rotation"
                                                                 headerIconColor:SPTheme.socialBlueColor
                                                                          fields:@[oldF, newF, cfmF]
                                                                    primaryTitle:NSLocalizedString(@"确认修改", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *oldPwd = values[0] ?: @"";
        NSString *newPwd = values[1] ?: @"";
        NSString *cfmPwd = values[2] ?: @"";
        if (newPwd.length < 6) {
            [SPToast showMessage:NSLocalizedString(@"新密码至少需要 6 位", nil)];
            return;
        }
        if (![newPwd isEqualToString:cfmPwd]) {
            [SPToast showMessage:NSLocalizedString(@"两次输入的新密码不一致", nil)];
            return;
        }
        [[SPSocialAPIClient shared] changePasswordFromOldPassword:oldPwd newPassword:newPwd completion:^(BOOL ok, NSError *err) {
            [SPToast showMessage:ok ? NSLocalizedString(@"登录密码修改成功", nil) : (err.localizedDescription ?: NSLocalizedString(@"修改失败", nil))];
        }];
    }];
    [sheet presentFrom:self];
}

- (void)promptRegenerateRecoveryCode {
    [SPHaptics light];
    __weak typeof(self) weakSelf = self;
    SPBottomSheetController *confirm = [SPBottomSheetController confirmSheetWithTitle:NSLocalizedString(@"生成新的账户恢复码", nil)
                                                                             subtitle:NSLocalizedString(@"生成后旧恢复码将立即失效。当你忘记密码时，可在登录页凭恢复码重置密码。", nil)
                                                                           headerIcon:@"key.viewfinder"
                                                                      headerIconColor:SPTheme.socialAmberColor
                                                                        highlightCode:nil
                                                                         primaryTitle:NSLocalizedString(@"立即生成", nil)
                                                                          destructive:NO
                                                                               action:^{
        [[SPSocialAPIClient shared] regenerateRecoveryCodeWithCompletion:^(NSString *code, NSError *err) {
            if (err || code.length == 0) {
                [SPToast showMessage:err.localizedDescription ?: NSLocalizedString(@"生成恢复码失败", nil)];
                return;
            }
            SPBottomSheetController *showSheet = [SPBottomSheetController confirmSheetWithTitle:NSLocalizedString(@"你的新账户恢复码", nil)
                                                                                       subtitle:NSLocalizedString(@"仅展示这一次，请轻触下方复制或截图保存，忘记密码时使用。", nil)
                                                                                     headerIcon:@"key.fill"
                                                                                headerIconColor:SPTheme.accentColor
                                                                                  highlightCode:code
                                                                                   primaryTitle:NSLocalizedString(@"我已妥善保存", nil)
                                                                                    destructive:NO
                                                                                         action:nil];
            [showSheet presentFrom:weakSelf];
        }];
    }];
    [confirm presentFrom:self];
}

#pragma mark - SPAuthObserver

- (void)authServiceDidChangeUser:(SPAuthService *)authService {
    [self rebuildSections];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].rows.count;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *header = [UIView new];
    UILabel *label = [UILabel new];
    label.text = self.sections[section].title;
    label.font = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
    label.textColor = SPTheme.textSecondaryColor;
    [header addSubview:label];
    [label mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(header).offset(6);
        make.right.equalTo(header).offset(-6);
        make.bottom.equalTo(header).offset(-8);
        make.top.equalTo(header).offset(16);
    }];
    return header;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 44.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return 14.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    return [UIView new];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SPSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPSettingsCell reuseId] forIndexPath:indexPath];
    [cell configureWithRow:self.sections[indexPath.section].rows[indexPath.row]];
    return cell;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    CGFloat offsetY = MAX(0.0, scrollView.contentOffset.y + scrollView.adjustedContentInset.top);
    self.navDivider.alpha = MIN(MAX(offsetY / 16.0, 0.0), 1.0);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SPSettingsRow *row = self.sections[indexPath.section].rows[indexPath.row];
    if (row.action) row.action();
}

@end
