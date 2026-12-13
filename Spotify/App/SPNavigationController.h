//
//  SPNavigationController.h
//  Spotify
//
//  隐藏系统导航栏（每个页面自绘顶部栏以实现渐变/透明效果），同时保留侧滑返回。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SPNavigationController : UINavigationController
/// 当导航栈即将/完成切换顶部控制器时回调（供根容器自动显隐底部 Dock 与 MiniPlayer）
@property (nonatomic, copy, nullable) void (^onVisibleViewControllerChanged)(UIViewController *viewController, BOOL animated);
@end

NS_ASSUME_NONNULL_END
