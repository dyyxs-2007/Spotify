//
//  SPRoomSongPickerSheet.h
//  Spotify
//
//  一起听房间单页一体化点歌面板：顶部实时搜索框 + 快捷推荐（我的喜欢/最近播放）+ 下方即时滚动结果列表。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SPRoomSongPickerSheet : UIViewController

/// 从当前页面以原生大/中段圆角 Sheet 形式弹出点歌面板
+ (void)presentFromViewController:(UIViewController *)presentingVC;

@end

NS_ASSUME_NONNULL_END
