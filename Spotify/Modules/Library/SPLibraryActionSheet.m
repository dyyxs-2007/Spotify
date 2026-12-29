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
    SPBottomSheetField *nameField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"歌单名称", nil)
                                                           initialText:nil
                                                           placeholder:NSLocalizedString(@"例如：深夜微醺 / 通勤循环", nil)];
    SPBottomSheetField *descField = [SPBottomSheetField fieldWithLabel:NSLocalizedString(@"歌单简介（可选）", nil)
                                                           initialText:nil
                                                           placeholder:NSLocalizedString(@"记录这份歌单的氛围或故事", nil)];
    SPBottomSheetController *sheet = [SPBottomSheetController formSheetWithTitle:NSLocalizedString(@"新建个人歌单", nil)
                                                                        subtitle:NSLocalizedString(@"为你的私人歌单取一个名字", nil)
                                                                      headerIcon:@"music.note.list"
                                                                 headerIconColor:SPTheme.accentColor
                                                                          fields:@[nameField, descField]
                                                                    primaryTitle:NSLocalizedString(@"创建歌单", nil)
                                                                        onSubmit:^(NSArray<NSString *> *values, NSInteger segIdx) {
        NSString *name = values.count > 0 ? values[0] : @"";
        NSString *desc = values.count > 1 ? values[1] : nil;
        SPPlaylist *created = [[SPLibraryStore shared] createPlaylistWithName:name desc:desc];
        [SPHaptics medium];
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"已创建歌单「%@」", nil), created.name]];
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
                                                     title:NSLocalizedString(@"已点赞的歌曲", nil)
                                                  subtitle:[NSString stringWithFormat:NSLocalizedString(@"%lu 首歌曲", nil), (unsigned long)store.likedTracks.count]
                                                  selected:liked
                                                    action:^{
        if ([store addTrack:track toPlaylistId:SPLikedSongsPlaylistId]) {
            [SPHaptics medium];
            [SPToast showMessage:NSLocalizedString(@"已添加到「已点赞的歌曲」", nil)];
        } else {
            [SPToast showMessage:NSLocalizedString(@"该歌曲已在「已点赞的歌曲」中", nil)];
        }
    }]];

    for (SPPlaylist *pl in store.userPlaylists) {
        BOOL contains = NO;
        for (SPTrack *t in pl.tracks) {
            if ([t.identifier isEqualToString:track.identifier]) { contains = YES; break; }
        }
        [options addObject:[SPBottomSheetOption optionWithIcon:@"music.note.list"
                                                     iconColor:SPTheme.textPrimaryColor
                                                         title:pl.name ?: NSLocalizedString(@"自建歌单", nil)
                                                      subtitle:[NSString stringWithFormat:NSLocalizedString(@"%lu 首歌曲", nil), (unsigned long)pl.tracks.count]
                                                      selected:contains
                                                        action:^{
            if ([store addTrack:track toPlaylistId:pl.identifier]) {
                [SPHaptics medium];
                [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"已添加到「%@」", nil), pl.name]];
            } else {
                [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"歌曲已在「%@」中", nil), pl.name]];
            }
        }]];
    }

    __weak UIViewController *weakVC = vc;
    [options addObject:[SPBottomSheetOption optionWithIcon:@"plus.circle"
                                                 iconColor:SPTheme.socialBlueColor
                                                     title:NSLocalizedString(@"新建歌单并添加", nil)
                                                  subtitle:NSLocalizedString(@"创建新歌单并立即收入此曲", nil)
                                                  selected:NO
                                                    action:^{
        UIViewController *host = weakVC;
        if (!host) return;
        [self presentCreatePlaylistAlertFrom:host completion:^(SPPlaylist *created) {
            [[SPLibraryStore shared] addTrack:track toPlaylistId:created.identifier];
            [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"已加入新歌单「%@」", nil), created.name]];
        }];
    }]];

    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:NSLocalizedString(@"添加到歌单", nil)
                                                                           subtitle:[NSString stringWithFormat:@"%@ · %@", track.name ?: @"", [track artistNames]]
                                                                         headerIcon:@"text.badge.plus"
                                                                    headerIconColor:SPTheme.accentColor
                                                                            options:options];
    [sheet presentFrom:vc];
}

@end
