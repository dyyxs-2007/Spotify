//
//  SPUserProfileViewController.h
//  Spotify
//
//  个人主页 / 好友主页：头像与在线点、GitHub 风格状态、互关好友关系、正在播放与一键听同款、私聊与一起听入口。
//

#import <UIKit/UIKit.h>
#import "SPSocialModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface SPUserProfileViewController : UIViewController

/// 传入 nil 或当前用户 ID 表示展示“我的主页”
- (instancetype)initWithUserId:(nullable NSString *)userId;
- (instancetype)initWithUser:(SPSocialUser *)user;

@end

NS_ASSUME_NONNULL_END
