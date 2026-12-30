#import "SPLanguage.h"
#import "SPBottomSheetController.h"
#import "SceneDelegate.h"

static NSString *const Preference = @"SPInterfaceLanguage";

static NSString *Selection(void) {
    NSString *code = [NSUserDefaults.standardUserDefaults stringForKey:Preference];
    return [code isEqual:@"en"] || [code isEqual:@"zh-Hans"] ? code : @"system";
}

NSString *SPLanguageCode(void) {
    NSString *code = Selection();
    if (![code isEqual:@"system"]) return code;
    return [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"en"] ? @"en" : @"zh-Hans";
}

NSString *SPText(NSString *key) {
    if (!key.length) return key ?: @"";
    static NSBundle *english;
    static NSBundle *chinese;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        english = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:@"en" ofType:@"lproj"]];
        chinese = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:@"zh-Hans" ofType:@"lproj"]];
    });
    NSBundle *bundle = [SPLanguageCode() isEqual:@"en"] ? english : chinese;
    return [bundle localizedStringForKey:key value:key table:nil] ?: key;
}

static NSString *Name(NSString *code) {
    if ([code isEqual:@"en"]) return @"English";
    if ([code isEqual:@"zh-Hans"]) return @"简体中文";
    return SPText(@"跟随系统");
}

NSString *SPLanguageName(void) { return Name(Selection()); }

void SPChooseLanguage(UIViewController *presenter) {
    NSMutableArray *options = [NSMutableArray array];
    for (NSString *code in @[@"system", @"zh-Hans", @"en"]) {
        [options addObject:[SPBottomSheetOption optionWithIcon:[code isEqual:@"system"] ? @"iphone" : @"globe"
            iconColor:SPTheme.textPrimaryColor title:Name(code) subtitle:nil selected:[code isEqual:Selection()]
            action:^{
                if ([code isEqual:Selection()]) return;
                [NSUserDefaults.standardUserDefaults setObject:code forKey:Preference];
                [[SceneDelegate shared] refreshInterfaceLanguage];
            }]];
    }
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:SPText(@"语言")
        subtitle:nil headerIcon:@"globe" headerIconColor:SPTheme.textPrimaryColor options:options];
    [sheet presentFrom:presenter];
}

UIButton *SPLanguageButton(UIViewController *presenter) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *style = [UIButtonConfiguration grayButtonConfiguration];
    style.image = [UIImage systemImageNamed:@"globe"];
    style.imagePadding = 5;
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.baseForegroundColor = UIColor.whiteColor;
    style.title = [SPLanguageCode() isEqual:@"en"] ? @"EN" : @"中文";
    style.contentInsets = NSDirectionalEdgeInsetsMake(6, 10, 6, 10);
    button.configuration = style;
    button.accessibilityLabel = SPText(@"语言");
    button.accessibilityValue = SPLanguageName();
    __weak UIViewController *weakPresenter = presenter;
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
        if (weakPresenter) SPChooseLanguage(weakPresenter);
    }] forControlEvents:UIControlEventTouchUpInside];
    return button;
}
