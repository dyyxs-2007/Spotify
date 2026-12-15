//
//  SPBottomSheetController.h
//  Spotify
//
//  全 App 统一的 Spotify 风格底部悬浮弹窗：选项列表、单/多字段优雅表单输入、确认与高亮密钥卡片。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SPBottomSheetOption : NSObject
@property (nonatomic, copy) NSString *iconName;
@property (nonatomic, strong) UIColor *iconColor;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, assign) BOOL selected;
@property (nonatomic, assign) BOOL destructive;
@property (nonatomic, copy, nullable) void (^action)(void);

+ (instancetype)optionWithIcon:(NSString *)icon
                     iconColor:(nullable UIColor *)iconColor
                         title:(NSString *)title
                      subtitle:(nullable NSString *)subtitle
                      selected:(BOOL)selected
                        action:(void (^ _Nullable)(void))action;
@end

@interface SPBottomSheetField : NSObject
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy, nullable) NSString *initialText;
@property (nonatomic, copy, nullable) NSString *placeholder;
@property (nonatomic, assign) BOOL secureTextEntry;
@property (nonatomic, assign) BOOL monospaced;
@property (nonatomic, assign) UIKeyboardType keyboardType;
@property (nonatomic, assign) UITextAutocapitalizationType autocapitalizationType;

+ (instancetype)fieldWithLabel:(NSString *)label
                   initialText:(nullable NSString *)initialText
                   placeholder:(nullable NSString *)placeholder;
@end

@interface SPBottomSheetController : UIViewController

/// 可选分段选择器（如表单内的控制权限切换），提交时回调 selectedSegmentIndex
@property (nonatomic, copy, nullable) NSString *segmentTitle;
@property (nonatomic, copy, nullable) NSArray<NSString *> *segmentItems;
@property (nonatomic, assign) NSInteger initialSegmentIndex;
/// 可选二维码内容 URL（配置后将在确认弹窗内渲染高清原生二维码卡片）
@property (nonatomic, copy, nullable) NSString *qrContentURL;

+ (instancetype)optionsSheetWithTitle:(NSString *)title
                             subtitle:(nullable NSString *)subtitle
                           headerIcon:(nullable NSString *)iconName
                      headerIconColor:(nullable UIColor *)iconColor
                              options:(NSArray<SPBottomSheetOption *> *)options;

+ (instancetype)formSheetWithTitle:(NSString *)title
                          subtitle:(nullable NSString *)subtitle
                        headerIcon:(nullable NSString *)iconName
                   headerIconColor:(nullable UIColor *)iconColor
                            fields:(NSArray<SPBottomSheetField *> *)fields
                      primaryTitle:(NSString *)primaryTitle
                          onSubmit:(void (^)(NSArray<NSString *> *values, NSInteger selectedSegmentIndex))onSubmit;

+ (instancetype)confirmSheetWithTitle:(NSString *)title
                             subtitle:(nullable NSString *)subtitle
                           headerIcon:(nullable NSString *)iconName
                      headerIconColor:(nullable UIColor *)iconColor
                        highlightCode:(nullable NSString *)highlightCode
                         primaryTitle:(NSString *)primaryTitle
                          destructive:(BOOL)destructive
                               action:(void (^ _Nullable)(void))action;

- (void)presentFrom:(UIViewController *)vc;

@end

NS_ASSUME_NONNULL_END
