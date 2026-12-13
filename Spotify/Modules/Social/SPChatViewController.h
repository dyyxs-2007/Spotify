//
//  SPChatViewController.h
//  Spotify
//
//  实时私聊界面：文字气泡、歌曲分享卡片、一起听房间邀请卡片、已读回执、正在输入提示、本地 SQLite 秒开与离线补拉。
//

#import <UIKit/UIKit.h>
#import "SPSocialModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface SPChatViewController : UIViewController

- (instancetype)initWithConversation:(SPSocialConversation *)conversation;

@end

NS_ASSUME_NONNULL_END
