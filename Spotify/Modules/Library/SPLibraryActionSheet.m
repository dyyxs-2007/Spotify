//
//  SPLibraryActionSheet.m
//  Spotify
//

#import "SPLibraryActionSheet.h"
#import "SPLibraryStore.h"
#import "SPBottomSheetController.h"
#import "SPHaptics.h"
#import "SPToast.h"

@implementation SPLibraryActionSheet

+ (void)presentCreatePlaylistAlertFrom:(UIViewController *)vc
                            completion:(void (^ _Nullable)(SPPlaylist *created))completion {
    if (!vc) return;
    [SPHaptics light];
    SPBottomSheetField *nameField = [SPBottomSheetField fieldWithLabel:SPText(@"歌单名称")
                                                           initialText:nil
                                                           placeholder:SPText(@"例如：深夜微醺 / 通勤循环")];
    SPBottomSheetField *descField = [SPBottomSheetField fieldWithLabel:SPText(@"歌单简介（可选）")
                                                           initialText:nil
                                                           placeholder:SPText(@"记录这份歌单的氛围或故事")];
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:SPText(@"新建个人歌单")
                                                                        subtitle:SPText(@"为你的私人歌单取一个名字")
                                                                      headerIcon:@"music.note.list"
                                                                 headerIconColor:SPTheme.accentColor
                                                                          fields:@[nameField, descField]
                                                                    primaryTitle:SPText(@"创建歌单")
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *name = values.count > 0 ? values[0] : @"";
        NSString *desc = values.count > 1 ? values[1] : nil;
        SPPlaylist *created = [[SPLibraryStore shared] createPlaylistWithName:name desc:desc];
        [SPHaptics medium];
        [SPToast showMessage:[NSString stringWithFormat:SPText(@"已创建歌单「%@」"), created.name]];
        if (completion) completion(created);
    }];
    [sheet presentFrom:vc];
}

+ (void)presentAddTrack:(SPTrack *)track toPlaylistFrom:(UIViewController *)vc {
    if (!vc || !track) return;
    [SPHaptics light];

    SPLibraryStore *store = [SPLibraryStore shared];
    BOOL liked = [store isTrackLiked:track.identifier];
    NSMutableArray<SPBottomSheetOption *> *options = [NSMutableArray array];

    [options addObject:[SPBottomSheetOption optionWithIcon:(liked ? @"heart.fill" : @"heart")
                                                 iconColor:SPTheme.accentColor
                                                     title:SPText(@"已点赞的歌曲")
                                                  subtitle:[NSString stringWithFormat:SPText(@"%lu 首歌曲"), (unsigned long)store.likedTracks.count]
                                                  selected:liked
                                                    action:^{
        if ([store addTrack:track toPlaylistId:SPLikedSongsPlaylistId]) {
            [SPHaptics medium];
            [SPToast showMessage:SPText(@"已添加到「已点赞的歌曲」")];
        } else {
            [SPToast showMessage:SPText(@"该歌曲已在「已点赞的歌曲」中")];
        }
    }]];

    for (SPPlaylist *pl in store.userPlaylists) {
        BOOL contains = NO;
        for (SPTrack *t in pl.tracks) {
            if ([t.identifier isEqualToString:track.identifier]) { contains = YES; break; }
        }
        [options addObject:[SPBottomSheetOption optionWithIcon:@"music.note.list"
                                                     iconColor:SPTheme.textPrimaryColor
                                                         title:pl.name ?: SPText(@"自建歌单")
                                                      subtitle:[NSString stringWithFormat:SPText(@"%lu 首歌曲"), (unsigned long)pl.tracks.count]
                                                      selected:contains
                                                        action:^{
            if ([store addTrack:track toPlaylistId:pl.identifier]) {
                [SPHaptics medium];
                [SPToast showMessage:[NSString stringWithFormat:SPText(@"已添加到「%@」"), pl.name]];
            } else {
                [SPToast showMessage:[NSString stringWithFormat:SPText(@"歌曲已在「%@」中"), pl.name]];
            }
        }]];
    }

    __weak UIViewController *weakVC = vc;
    [options addObject:[SPBottomSheetOption optionWithIcon:@"plus.circle"
                                                 iconColor:SPTheme.socialBlueColor
                                                     title:SPText(@"新建歌单并添加")
                                                  subtitle:SPText(@"创建新歌单并立即收入此曲")
                                                  selected:NO
                                                    action:^{
        UIViewController *host = weakVC;
        if (!host) return;
        [self presentCreatePlaylistAlertFrom:host completion:^(SPPlaylist *created) {
            [[SPLibraryStore shared] addTrack:track toPlaylistId:created.identifier];
            [SPToast showMessage:[NSString stringWithFormat:SPText(@"已加入新歌单「%@」"), created.name]];
        }];
    }]];

    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:SPText(@"添加到歌单")
                                                                           subtitle:[NSString stringWithFormat:@"%@ · %@", track.name ?: @"", [track artistNames]]
                                                                         headerIcon:@"text.badge.plus"
                                                                    headerIconColor:SPTheme.accentColor
                                                                            options:options];
    [sheet presentFrom:vc];
}

@end
