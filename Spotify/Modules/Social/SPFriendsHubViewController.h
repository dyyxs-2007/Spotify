//
//  SPFriendsHubViewController.h
//  Spotify
//
//  好友与动态中心：好友正在听动态流、互关好友、关注、粉丝、实时按用户名搜人。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SPFriendsHubViewController : UIViewController
/// 初始分栏：0=好友动态 1=互关好友 2=关注 3=粉丝
@property (nonatomic, assign) NSInteger initialTab;
@end

NS_ASSUME_NONNULL_END
