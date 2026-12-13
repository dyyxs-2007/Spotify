//
//  SPStatusEditorSheet.h
//  Spotify
//
//  GitHub 风格个人状态设置底部弹窗：Emoji + 文案 + 忙碌开关 + 自动清除时间 + 快捷预设。
//

#import <UIKit/UIKit.h>
#import "SPSocialModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface SPStatusEditorSheet : UIViewController

@property (nonatomic, copy, nullable) void (^onStatusSaved)(SPSocialStatus *_Nullable status);

+ (void)presentFrom:(UIViewController *)vc
      currentStatus:(nullable SPSocialStatus *)currentStatus
         completion:(void (^ _Nullable)(SPSocialStatus *_Nullable status))completion;

@end

NS_ASSUME_NONNULL_END
