#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString *SPText(NSString *key) NS_FORMAT_ARGUMENT(1);
FOUNDATION_EXPORT NSString *SPLanguageCode(void);
FOUNDATION_EXPORT NSString *SPLanguageName(void);
FOUNDATION_EXPORT void SPChooseLanguage(UIViewController *presenter);
FOUNDATION_EXPORT UIButton *SPLanguageButton(UIViewController *presenter);
NS_ASSUME_NONNULL_END
