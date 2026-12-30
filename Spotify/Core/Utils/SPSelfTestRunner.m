//
//  SPSelfTestRunner.m
//  Spotify
//

#import "SPSelfTestRunner.h"
#import "SPRootViewController.h"
#import "SPMiniPlayerView.h"
#import "SPGradientView.h"
#import "SceneDelegate.h"
#import "SPHomeViewController.h"
#import "SPSearchViewController.h"
#import "SPLibraryViewController.h"
#import "SPDetailViewController.h"
#import "SPNowPlayingViewController.h"
#import "SPCoverPreviewViewController.h"
#import "SPFullScreenLyricsViewController.h"
#import "SPLyricModel.h"
#import "SPNavigationController.h"
#import "SPOnboardingViewController.h"
#import "SPAuthWelcomeViewController.h"
#import "SPAuthViewController.h"
#import "SPNeteaseQRLoginViewController.h"
#import "SPNeteaseAuthProvider.h"
#import "SPActivityViewController.h"
#import "SPHistoryViewController.h"
#import "SPListeningStatsViewController.h"
#import "SPMoodRoamViewController.h"
#import "SPSettingsViewController.h"
#import "SPUserAvatarButton.h"
#import "UIImage+SPDominantColor.h"
#import "SPHaptics.h"
#import "SPLRUCache.h"
#import "SPPlayQueue.h"
#import "SPAudioCacheManager.h"
#import "SPMusicRepository.h"
#import "SPLibraryStore.h"
#import "SPNeteaseMusicSource.h"
#import "SPNeteaseSession.h"
#import "SPMockMusicSource.h"
#import "SPHistoryStore.h"
#import "SPListeningStatsStore.h"
#import "SPAuthService.h"
#import "SPCloudAuthProvider.h"
#import "SPLocalAuthProvider.h"
#import "SPSocialAPIClient.h"
#import "SPSocialManager.h"
#import "SPSocialDatabase.h"
#import "SPFriendsHubViewController.h"
#import "SPUserProfileViewController.h"
#import "SPRoomsLobbyViewController.h"
#import "SPChatViewController.h"
#import "SPConversationsViewController.h"
#import "SPListenRoomViewController.h"
#import "SPRoomSongPickerSheet.h"
#import "SPStatusEditorSheet.h"
#import "SPAudioRouteHelper.h"
#import "SPPlayerService.h"
#import "SPPlaylist.h"
#import "SPToast.h"
#import <MediaPlayer/MediaPlayer.h>

static CGFloat SPDockScrimBottomLuminance(SPRootViewController *rootVC) {
    for (UIView *sub in rootVC.contentContainer.subviews) {
        if ([sub isKindOfClass:SPGradientView.class]) {
            NSArray *cgColors = ((CAGradientLayer *)sub.layer).colors;
            if (cgColors.count == 0) return -1.0;
            CGColorRef lastCG = (__bridge CGColorRef)cgColors.lastObject;
            UIColor *c = [UIColor colorWithCGColor:lastCG];
            CGFloat r = 0, g = 0, b = 0, a = 0;
            if ([c getRed:&r green:&g blue:&b alpha:&a]) {
                return 0.2126 * r + 0.7152 * g + 0.0722 * b;
            }
            CGFloat w = 0;
            if ([c getWhite:&w alpha:&a]) {
                return w;
            }
        }
    }
    return -1.0;
}

@implementation SPSelfTestRunner

+ (BOOL)shouldCaptureSnapshots {
    return [NSProcessInfo.processInfo.arguments containsObject:@"-SPCaptureSnapshots"];
}

+ (void)captureWindow:(UIWindow *)window named:(NSString *)name {
    if (![self shouldCaptureSnapshots] || !window) return;
    [window layoutIfNeeded];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:window.bounds];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:YES];
    }];
    NSData *data = UIImagePNGRepresentation(image);
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    [data writeToFile:[docs stringByAppendingPathComponent:name] atomically:YES];
}

+ (void)runWithRootViewController:(SPRootViewController *)rootVC
                       completion:(void (^)(BOOL, NSString *))completion {
    NSMutableArray<NSString *> *logs = [NSMutableArray array];
    __block NSInteger passCount = 0;
    __block NSInteger failCount = 0;

    void (^assertCheck)(BOOL, NSString *) = ^(BOOL cond, NSString *name) {
        if (cond) {
            passCount += 1;
            [logs addObject:[NSString stringWithFormat:@"[PASS] %@", name]];
        } else {
            failCount += 1;
            [logs addObject:[NSString stringWithFormat:@"[FAIL] %@", name]];
        }
    };

    // 1. SPLRUCache 算法测试
    {
        NSMutableArray *evicted = [NSMutableArray array];
        SPLRUCache<NSString *, NSString *> *lru = [[SPLRUCache alloc] initWithMaxCount:3];
        lru.evictionHandler = ^(NSString *key, NSString *obj) {
            [evicted addObject:key];
        };
        [lru setObject:@"1" forKey:@"a"];
        [lru setObject:@"2" forKey:@"b"];
        [lru setObject:@"3" forKey:@"c"];
        NSString *hitA = [lru objectForKey:@"a"];
        NSString *missZ = [lru objectForKey:@"z"];
        [lru setObject:@"4" forKey:@"d"];

        assertCheck([hitA isEqualToString:@"1"] && missZ == nil, @"SPLRUCache 读写与命中/未命中统计");
        assertCheck([evicted isEqualToArray:@[@"b"]], @"SPLRUCache 容量淘汰顺序 (淘汰 b)");
        assertCheck([[lru allKeysInMRUOrder] isEqualToArray:@[@"d", @"a", @"c"]], @"SPLRUCache MRU 顺序维护");
        assertCheck(lru.hitCount == 1 && lru.missCount == 1, @"SPLRUCache hitCount/missCount 精确计数");

        SPLRUCache<NSString *, NSNumber *> *costCache = [[SPLRUCache alloc] initWithMaxCount:10 maxCost:100];
        [costCache setObject:@1 forKey:@"k1" cost:60];
        [costCache setObject:@2 forKey:@"k2" cost:60];
        assertCheck(costCache.count == 1 && [costCache peekObjectForKey:@"k1"] == nil && costCache.totalCost == 60,
                    @"SPLRUCache maxCost 字节上限淘汰");
    }

    // 2. SPPlayQueue 测试
    {
        NSMutableArray<SPTrack *> *sample = [NSMutableArray array];
        for (int i = 1; i <= 5; i++) {
            SPTrack *t = [SPTrack new];
            t.identifier = [NSString stringWithFormat:@"q%d", i];
            t.name = [NSString stringWithFormat:@"Song %d", i];
            t.duration = 180;
            [sample addObject:t];
        }
        SPPlayQueue *queue = [SPPlayQueue new];
        [queue replaceWithTracks:sample startIndex:2];
        assertCheck([queue.currentTrack.identifier isEqualToString:@"q3"] &&
                    [queue.previousTrack.identifier isEqualToString:@"q2"] &&
                    [queue.nextTrack.identifier isEqualToString:@"q4"],
                    @"SPPlayQueue 初始索引与前后预读曲目定位");

        queue.shuffleEnabled = YES;
        assertCheck(queue.currentIndex == 0 && [queue.currentTrack.identifier isEqualToString:@"q3"] && queue.playOrderTracks.count == 5,
                    @"SPPlayQueue 开启随机保持当前歌曲在首位");

        queue.shuffleEnabled = NO;
        assertCheck(queue.currentIndex == 2 && [queue.currentTrack.identifier isEqualToString:@"q3"],
                    @"SPPlayQueue 关闭随机还原原始下标");

        SPTrack *inserted = [SPTrack new];
        inserted.identifier = @"q99";
        inserted.name = @"Inserted";
        [queue insertNextTrack:inserted];
        assertCheck([queue.upNextTracks.firstObject.identifier isEqualToString:@"q99"],
                    @"SPPlayQueue 下一首插队逻辑");

        SPLyricDocument *sampleLRC = [SPLyricDocument parseLRC:@"[00:12.00][01:24.50]Chorus line\n[00:18.500]Second line\n"
                                                translationLRC:@"[00:12.00]副歌句\n[00:18.50]第二句\n"];
        assertCheck(sampleLRC.isSynced && sampleLRC.lines.count == 3 && sampleLRC.hasTranslation
                    && [sampleLRC.lines[1].translation isEqualToString:@"第二句"]
                    && [sampleLRC activeLineIndexForTime:19.0] == 1,
                    @"SPLyricDocument LRC 多时间轴解析、双语合并与实时索引正确");
    }

    // 3. 认证与 Keychain 闭环测试
    [self runAuthTestWithAssert:assertCheck completion:^{
        // 4. 阶段四真实网易云 API 全链路 + 三级 LRU 缓存 + 预加载秒切 + 热切换验证
        SPMusicRepository *repo = [SPMusicRepository shared];
        BOOL isNetease = [repo.source isKindOfClass:SPNeteaseMusicSource.class];
        assertCheck(isNetease, @"默认数据源已切换为真实网易云音乐 API");
        if (!isNetease) {
            repo.source = [SPNeteaseMusicSource new];
        }

        [repo fetchHomeSectionsWithCompletion:^(NSArray<SPHomeSection *> *sections, NSError *homeErr) {
            assertCheck(!homeErr && sections.count >= 4, @"真实网易云首页多分区拉取成功");

            SPPlaylist *firstPlaylist = nil;
            SPAlbum *firstAlbum = nil;
            SPArtist *firstArtist = nil;
            for (SPHomeSection *sec in sections) {
                for (id<SPMediaItem> item in sec.items) {
                    if (!firstPlaylist && [item isKindOfClass:SPPlaylist.class]) firstPlaylist = (SPPlaylist *)item;
                    if (!firstAlbum && [item isKindOfClass:SPAlbum.class]) firstAlbum = (SPAlbum *)item;
                    if (!firstArtist && [item isKindOfClass:SPArtist.class]) firstArtist = (SPArtist *)item;
                }
            }
            assertCheck(firstPlaylist && firstAlbum && firstArtist && [firstPlaylist.coverURL hasPrefix:@"https://"],
                        @"网易云首页解析出真实歌单/专辑/艺人及 HTTPS 高清封面");

            if (!firstPlaylist) {
                [self finishReport:logs pass:passCount fail:failCount completion:completion];
                return;
            }

            dispatch_group_t metaGroup = dispatch_group_create();
            __block NSArray<SPSearchCategory *> *hotCats = @[];
            __block SPAlbum *loadedAlbum = nil;
            __block NSArray<SPTrack *> *artistTracks = @[];
            __block NSArray<SPHomeSection *> *moreSections = @[];
            __block BOOL moreHasMore = NO;
            __block NSInteger qrCheckCode = 0;
            __block NSString *qrUnikey = nil;
            __block NSString *qrURLStr = nil;

            dispatch_group_enter(metaGroup);
            [repo fetchSearchCategoriesWithCompletion:^(NSArray<SPSearchCategory *> *cats, NSError *catErr) {
                if (!catErr && cats) hotCats = cats;
                dispatch_group_leave(metaGroup);
            }];

            dispatch_group_enter(metaGroup);
            [repo fetchHomeMoreSectionsForPage:1 completion:^(NSArray<SPHomeSection *> *more, BOOL hasMore, NSError *moreErr) {
                if (!moreErr && more) {
                    moreSections = more;
                    moreHasMore = hasMore;
                }
                dispatch_group_leave(metaGroup);
            }];

            SPNeteaseAuthProvider *qrAuth = [SPNeteaseAuthProvider new];
            dispatch_group_enter(metaGroup);
            [qrAuth createQRCodeWithCompletion:^(NSString *unikey, NSString *qrURL, NSError *qrErr) {
                qrUnikey = unikey;
                qrURLStr = qrURL;
                if (!qrErr && unikey.length > 0) {
                    [qrAuth checkQRStatusForKey:unikey completion:^(NSInteger statusCode, NSString *msg, NSString *cookie, NSError *chkErr) {
                        qrCheckCode = statusCode;
                        dispatch_group_leave(metaGroup);
                    }];
                } else {
                    dispatch_group_leave(metaGroup);
                }
            }];

            if (firstAlbum) {
                dispatch_group_enter(metaGroup);
                [repo fetchAlbumWithId:firstAlbum.identifier completion:^(SPAlbum *al, NSError *alErr) {
                    if (!alErr) loadedAlbum = al;
                    dispatch_group_leave(metaGroup);
                }];
            }

            if (firstArtist) {
                dispatch_group_enter(metaGroup);
                [repo fetchArtistTopTracksWithId:firstArtist.identifier completion:^(SPArtist *ar, NSArray<SPTrack *> *tracks, NSError *arErr) {
                    if (!arErr && tracks) artistTracks = tracks;
                    dispatch_group_leave(metaGroup);
                }];
            }

            __block SPPlaylist *playlist = nil;
            dispatch_group_enter(metaGroup);
            [repo fetchPlaylistWithId:firstPlaylist.identifier completion:^(SPPlaylist *pl, NSError *plErr) {
                playlist = pl;
                dispatch_group_leave(metaGroup);
            }];

            __block NSArray<SPHomeSection *> *musicSections = @[];
            dispatch_group_enter(metaGroup);
            [repo fetchHomeSectionsForCategory:SPHomeCategoryMusic completion:^(NSArray<SPHomeSection *> *secs, NSError *mErr) {
                if (!mErr && secs) musicSections = secs;
                dispatch_group_leave(metaGroup);
            }];

            __block NSArray<SPHomeSection *> *podcastSections = @[];
            __block SPPlaylist *podcastDetail = nil;
            __block NSURL *podcastAudioURL = nil;
            dispatch_group_enter(metaGroup);
            [repo fetchHomeSectionsForCategory:SPHomeCategoryPodcast completion:^(NSArray<SPHomeSection *> *secs, NSError *pErr) {
                if (!pErr && secs) podcastSections = secs;
                SPPlaylist *firstRadio = nil;
                for (SPHomeSection *sec in podcastSections) {
                    for (id<SPMediaItem> item in sec.items) {
                        if ([item isKindOfClass:SPPlaylist.class] && ((SPPlaylist *)item).isPodcast) {
                            firstRadio = (SPPlaylist *)item;
                            break;
                        }
                    }
                    if (firstRadio) break;
                }
                if (firstRadio) {
                    [repo fetchPlaylistWithId:firstRadio.identifier completion:^(SPPlaylist *pl, NSError *dErr) {
                        podcastDetail = pl;
                        SPTrack *ep = pl.tracks.firstObject;
                        if (ep) {
                            [repo fetchPlayURLForTrack:ep completion:^(NSURL *url, NSError *uErr) {
                                podcastAudioURL = url;
                                dispatch_group_leave(metaGroup);
                            }];
                        } else {
                            dispatch_group_leave(metaGroup);
                        }
                    }];
                } else {
                    dispatch_group_leave(metaGroup);
                }
            }];

            dispatch_group_notify(metaGroup, dispatch_get_main_queue(), ^{
                assertCheck(hotCats.count >= 6, @"网易云热门搜索分类 (/playlist/hot) 拉取成功");
                assertCheck(moreSections.count >= 2 && moreHasMore, @"网易云首页下滑分页扩展分区 (page=1) 拉取成功");
                assertCheck(musicSections.count >= 3 && [musicSections.firstObject.items.firstObject isKindOfClass:SPPlaylist.class]
                            && ![musicSections.firstObject.items.firstObject.identifier isEqualToString:firstPlaylist.identifier],
                            @"首页「音乐」标签返回独立音乐/新碟歌单分区");
                assertCheck(podcastSections.count >= 3 && podcastDetail.isPodcast && podcastDetail.tracks.count > 0 && podcastAudioURL.absoluteString.length > 0,
                            @"首页「播客」标签拉取真实网易云 DJ 播客节目并解析可播音频 URL");
                assertCheck(qrUnikey.length > 0 && qrURLStr.length > 0 && qrCheckCode == 801,
                            @"网易云扫码登录二维码生成与状态轮询 (code=801) 闭环通过");
                assertCheck(loadedAlbum != nil && loadedAlbum.tracks.count > 0, @"网易云专辑详情 (/album) 拉取曲目成功");
                assertCheck(artistTracks.count > 0, @"网易云艺人热门歌曲 (/artists) 拉取成功");
                assertCheck(playlist.tracks.count >= 5, @"网易云歌单详情 (/playlist/track/all) 拉取完整曲目");

                SPPlaylist *syncCached = [repo cachedPlaylistForId:firstPlaylist.identifier];
                assertCheck(syncCached != nil && repo.cacheHitCount >= 1,
                            @"L3 SPMusicRepository 同步 LRU 缓存命中网易云歌单");

                // 个人音乐库（点赞/自建歌单/关注艺人）持久化闭环校验（自动清理恢复）
                if (playlist.tracks.count > 0) {
                    SPLibraryStore *lib = [SPLibraryStore shared];
                    SPTrack *sampleTrack = playlist.tracks.firstObject;
                    BOOL origLiked = [lib isTrackLiked:sampleTrack.identifier];
                    BOOL toggledLike = [lib toggleLikeTrack:sampleTrack];
                    assertCheck(toggledLike == !origLiked && ([lib isTrackLiked:sampleTrack.identifier] == !origLiked),
                                @"SPLibraryStore 点赞歌曲状态持久化切换正常");
                    [lib toggleLikeTrack:sampleTrack];

                    SPPlaylist *tmpPl = [lib createPlaylistWithName:@"__自检临时歌单__" desc:nil];
                    BOOL addedTmp = [lib addTrack:sampleTrack toPlaylistId:tmpPl.identifier];
                    SPPlaylist *fetchedTmp = [lib localPlaylistWithId:tmpPl.identifier];
                    BOOL deletedTmp = [lib deletePlaylistWithId:tmpPl.identifier];
                    assertCheck(addedTmp && fetchedTmp.tracks.count == 1 && deletedTmp && [lib localPlaylistWithId:tmpPl.identifier] == nil,
                                @"SPLibraryStore 新建歌单/加歌/删歌单全链路正常");

                    if (firstArtist) {
                        BOOL origFollow = [lib isArtistFollowed:firstArtist.identifier];
                        BOOL nowFollow = [lib toggleFollowArtist:firstArtist];
                        assertCheck(nowFollow == !origFollow, @"SPLibraryStore 关注艺人切换与持久化正常");
                        [lib toggleFollowArtist:firstArtist];
                    }

                    // 多账号音乐库、收听历史与网易云会话隔离校验
                    SPUser *origUser = [SPAuthService shared].currentUser;
                    SPUser *userA = [SPUser new];
                    userA.userId = @"u_iso_test_a";
                    userA.account = @"iso_a@spotify.local";
                    userA.nickname = @"隔离账号A";
                    userA.cookie = @"MUSIC_U=fake_cookie_a";
                    [[SPAuthService shared] adoptAuthenticatedUser:userA];
                    NSString *pathA = lib.currentStorageFilePath;
                    [lib toggleLikeTrack:sampleTrack];
                    SPPlaylist *plA = [lib createPlaylistWithName:@"账号A私密歌单" desc:nil];
                    [[SPListeningStatsStore shared] clearCurrentUserStats];
                    [[SPHistoryStore shared] recordTrack:sampleTrack];
                    BOOL noFakeFromHistory = ([[SPListeningStatsStore shared] currentSnapshot].totalPlayCount == 0);
                    [[SPListeningStatsStore shared] recordTrackPlay:sampleTrack sessionId:777];
                    [[SPListeningStatsStore shared] recordTrackPlay:sampleTrack sessionId:777];
                    NSUInteger dedupedPlayCount = [[SPListeningStatsStore shared] currentSnapshot].totalPlayCount;
                    [[SPListeningStatsStore shared] recordListeningSeconds:420.0 forTrack:sampleTrack atDate:[NSDate date] countPlay:NO];

                    SPUser *userB = [SPUser new];
                    userB.userId = @"u_iso_test_b";
                    userB.account = @"iso_b@spotify.local";
                    userB.nickname = @"隔离账号B";
                    [[SPAuthService shared] adoptAuthenticatedUser:userB];
                    [[SPListeningStatsStore shared] clearCurrentUserStats];
                    NSString *pathB = lib.currentStorageFilePath;
                    BOOL bIsolatedFromA = ![pathA isEqualToString:pathB]
                        && ![lib isTrackLiked:sampleTrack.identifier]
                        && ([lib localPlaylistWithId:plA.identifier] == nil)
                        && ![[SPHistoryStore shared].recentTracks containsObject:sampleTrack]
                        && ([[SPListeningStatsStore shared] currentSnapshot].totalPlayCount == 0)
                        && ([SPNeteaseSession shared].userCookie == nil);

                    [[SPAuthService shared] adoptAuthenticatedUser:userA];
                    SPListeningStatsSnapshot *snapA = [[SPListeningStatsStore shared] currentSnapshot];
                    BOOL aRestoredIntact = [lib isTrackLiked:sampleTrack.identifier]
                        && ([lib localPlaylistWithId:plA.identifier] != nil)
                        && [[SPHistoryStore shared].recentTracks containsObject:sampleTrack]
                        && noFakeFromHistory
                        && (dedupedPlayCount == 1)
                        && (snapA.totalPlayCount == 1 && snapA.totalMinutes >= 6.9);
                    assertCheck(bIsolatedFromA && aRestoredIntact,
                                @"不同登录账号之间音乐库、收听历史、听歌统计隔离且单次播放严格只计 1 次");

                    [[SPHistoryStore shared] clearHistory];
                    [[SPListeningStatsStore shared] clearCurrentUserStats];
                    [[NSFileManager defaultManager] removeItemAtPath:pathA error:nil];
                    [[NSFileManager defaultManager] removeItemAtPath:pathB error:nil];
                    if (origUser) {
                        [[SPAuthService shared] adoptAuthenticatedUser:origUser];
                    } else {
                        [[SPAuthService shared] logout];
                    }
                }

                if (playlist.tracks.count < 2) {
                    [self finishReport:logs pass:passCount fail:failCount completion:completion];
                    return;
                }

                // 挑出 2 首有合法播放地址的真实网易云歌曲用于播放器 + 缓存闭环测试
                NSUInteger probeLimit = MIN((NSUInteger)8, playlist.tracks.count);
                dispatch_group_t urlGroup = dispatch_group_create();
                NSMutableArray<SPTrack *> *playableTracks = [NSMutableArray array];
                NSMutableDictionary<NSString *, NSURL *> *resolvedURLs = [NSMutableDictionary dictionary];

                for (NSUInteger i = 0; i < probeLimit; i++) {
                    SPTrack *cand = playlist.tracks[i];
                    dispatch_group_enter(urlGroup);
                    [repo fetchPlayURLForTrack:cand completion:^(NSURL *url, NSError *urlErr) {
                        @synchronized (playableTracks) {
                            if (url.absoluteString.length > 0 && !urlErr) {
                                resolvedURLs[cand.identifier] = url;
                                [playableTracks addObject:cand];
                            }
                        }
                        dispatch_group_leave(urlGroup);
                    }];
                }

                dispatch_group_notify(urlGroup, dispatch_get_main_queue(), ^{
                    assertCheck(playableTracks.count >= 2,
                                [NSString stringWithFormat:@"网易云 /song/url/v1 解析到可播放歌曲 (%lu/%lu)",
                                 (unsigned long)playableTracks.count, (unsigned long)probeLimit]);

                    if (playableTracks.count < 2) {
                        [self finishReport:logs pass:passCount fail:failCount completion:completion];
                        return;
                    }

                    // 保持歌单原始相对顺序
                    NSMutableArray<SPTrack *> *orderedPlayable = [NSMutableArray array];
                    for (SPTrack *t in playlist.tracks) {
                        if (resolvedURLs[t.identifier]) [orderedPlayable addObject:t];
                    }
                    SPTrack *track0 = orderedPlayable[0];
                    SPTrack *track1 = orderedPlayable[1];

                    SPPlayerService *player = [SPPlayerService shared];
                    if (player.isShuffleEnabled) [player toggleShuffle];
                    [player playTracks:orderedPlayable startIndex:0 contextTitle:playlist.name];

                    [self pollOnMainWithInterval:0.25 maxAttempts:24 condition:^BOOL{
                        return [[SPAudioCacheManager shared] hasCachedTrack:track1]
                            && [[SPHistoryStore shared].recentTracks.firstObject isEqual:track0];
                    } completion:^{
                        NSUInteger playsBeforeReplayTap = [[SPListeningStatsStore shared] currentSnapshot].totalPlayCount;
                        [player playTracks:orderedPlayable startIndex:0 contextTitle:playlist.name];
                        BOOL replayTapDeduped = ([[SPListeningStatsStore shared] currentSnapshot].totalPlayCount == playsBeforeReplayTap);

                        assertCheck([[SPAudioCacheManager shared] hasCachedTrack:track1],
                                    @"播放真实网易云第 1 首时已后台预加载第 2 首到 L1/L2 缓存");
                        assertCheck([[SPHistoryStore shared].recentTracks.firstObject isEqual:track0] && replayTapDeduped,
                                    @"SPHistoryStore 实时记录真实网易云曲目且重按在播歌曲不重复计数");

                        NSDictionary *nowInfo = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
                        assertCheck([nowInfo[MPMediaItemPropertyTitle] isEqualToString:track0.name] &&
                                    [nowInfo[MPNowPlayingInfoPropertyMediaType] integerValue] == MPNowPlayingInfoMediaTypeAudio,
                                    @"锁屏/灵动岛 MPNowPlayingInfoCenter 真实网易云元数据已注入");

                        [player next];
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            assertCheck([player.currentTrack isEqual:track1] && player.lastPlaybackUsedCache,
                                        @"切下一首网易云歌曲成功且命中预加载缓存");

                            SPTrack *lyricProbe = [SPTrack new];
                            lyricProbe.identifier = @"2155422573";
                            lyricProbe.name = @"LyricProbe";
                            NSUInteger hitsBeforeLyric = repo.cacheHitCount;
                            [repo fetchLyricsForTrack:lyricProbe completion:^(SPLyricDocument *doc1, NSError *lErr) {
                                BOOL hasSynced = (!lErr && doc1.isSynced && doc1.lines.count > 5);
                                [repo fetchLyricsForTrack:lyricProbe completion:^(SPLyricDocument *doc2, NSError *lErr2) {
                                    assertCheck(hasSynced && doc2 != nil && repo.cacheHitCount > hitsBeforeLyric,
                                                [NSString stringWithFormat:@"网易云 /lyric 解析同步歌词 (%lu 句) 与 L3 LRU 缓存命中成功",
                                                 (unsigned long)doc1.lines.count]);

                                    CFTimeInterval t0 = CFAbsoluteTimeGetCurrent();
                                    [[SPAudioCacheManager shared] resolvePlayableAssetForTrack:track0
                                                                                    completion:^(AVURLAsset *asset, BOOL isCacheHit, NSError *err) {
                                        double elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
                                        assertCheck(asset != nil && isCacheHit && elapsedMs < 20.0,
                                                    [NSString stringWithFormat:@"切回上一首立即命中缓存 (isHit=%d, 耗时=%.2fms)", isCacheHit, elapsedMs]);

                                        [player seekToTime:10.0];
                                        [player skipToPreviousTrack];
                                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                            assertCheck([player.currentTrack isEqual:track0] && player.lastPlaybackUsedCache,
                                                        @"左/右滑交互提交 skipToPreviousTrack 直接回退上一首并命中缓存秒切");

                                            [self runUIFlowTestWithRootVC:rootVC
                                                                 playlist:playlist
                                                              assertCheck:assertCheck
                                                               completion:^{
                                                // 验证数据源热切换（Netease -> Mock -> Netease）
                                                id<SPMusicDataSource> origSrc = repo.source;
                                                repo.source = [SPMockMusicSource new];
                                                assertCheck([repo.sourceName isEqualToString:@"Mock"], @"设置切换 Mock 数据源正常");
                                                repo.source = origSrc;
                                                assertCheck([repo.source isKindOfClass:SPNeteaseMusicSource.class], @"热切回网易云 API 数据源正常");
                                                [self runSocialTestWithRootVC:rootVC
                                                                  sampleTrack:track0
                                                                  assertCheck:assertCheck
                                                                   completion:^{
                                                    [self finishReport:logs pass:passCount fail:failCount completion:completion];
                                                }];
                                            }];
                                        });
                                    }];
                                }];
                            }];
                        });
                    }];
                });
            });
        }];
    }];
}

+ (void)runAuthTestWithAssert:(void (^)(BOOL, NSString *))assertCheck
                   completion:(void (^)(void))completion {
    SPAuthService *auth = [SPAuthService shared];
    SPUser *originalUser = auth.currentUser;
    id<SPAuthProvider> originalProvider = auth.provider;
    assertCheck([originalProvider isKindOfClass:SPCloudAuthProvider.class], @"默认认证通道已切换为云端社交账号 (SPCloudAuthProvider)");
    auth.provider = [SPLocalAuthProvider new];
    NSString *testAccount = [NSString stringWithFormat:@"test_%u@spotify.local", arc4random_uniform(900000) + 100000];

    [auth sendVerificationCodeToAccount:testAccount
                                purpose:SPAuthCodePurposeRegister
                             completion:^(BOOL success, NSString *debugCode, NSError *error) {
        assertCheck(success && debugCode.length == 6 && !error, @"SPAuthService 生成 6 位注册验证码");
        if (!success || debugCode.length != 6) {
            auth.provider = originalProvider;
            if (completion) completion();
            return;
        }
        [auth registerWithAccount:testAccount
                         password:@"SpotifyTest9"
                 verificationCode:debugCode
                         nickname:@"测试听友"
                       completion:^(SPUser *user, NSError *regErr) {
            assertCheck(user != nil && !regErr && auth.isLoggedIn, @"SPAuthService 注册并自动登录持久化会话");
            [auth logout];
            assertCheck(!auth.isLoggedIn, @"SPAuthService 登出清理会话");

            [auth loginWithAccount:testAccount password:@"WrongPass1" completion:^(SPUser *badUser, NSError *badErr) {
                assertCheck(badUser == nil && badErr != nil, @"SPAuthService 错误密码拦截");

                [auth loginWithAccount:testAccount password:@"SpotifyTest9" completion:^(SPUser *okUser, NSError *okErr) {
                    assertCheck(okUser != nil && !okErr && [okUser.nickname isEqualToString:@"测试听友"],
                                @"SPAuthService SHA-256 加盐密码校验登录成功");

                    [auth sendVerificationCodeToAccount:testAccount
                                                purpose:SPAuthCodePurposeLogin
                                             completion:^(BOOL codeOK, NSString *loginCode, NSError *codeErr) {
                        assertCheck(codeOK && loginCode.length == 6 && !codeErr, @"SPAuthService 生成登录验证码");
                        [auth logout];
                        [auth loginWithAccount:testAccount verificationCode:loginCode completion:^(SPUser *codeUser, NSError *loginErr) {
                            assertCheck(codeUser != nil && !loginErr, @"SPAuthService 验证码登录闭环通过");
                            if (!originalUser) [auth logout];
                            auth.provider = originalProvider;
                            if (completion) completion();
                        }];
                    }];
                }];
            }];
        }];
    }];
}

+ (void)runSocialTestWithRootVC:(SPRootViewController *)rootVC
                    sampleTrack:(SPTrack *)sampleTrack
                    assertCheck:(void (^)(BOOL, NSString *))assertCheck
                     completion:(void (^)(void))completion {
    NSString *savedSocialBase = [SPSocialAPIClient baseURLString];
    [SPSocialAPIClient setBaseURLString:@"http://127.0.0.1:3100"];
    void (^finishAndRestore)(void) = ^{
        [SPSocialAPIClient setBaseURLString:savedSocialBase];
        if (completion) completion();
    };

    // 额外验证 #4 精简 Cookie 压缩与 #12 音频路由检测
    NSString *bloatCookie = @"MUSIC_A=abc123; Max-Age=2147483647; Expires=Fri, 14 Dec 2035 00:00:00 GMT; Path=/;; NMTID=xyz789; Expires=Fri, 14 Dec 2035 00:00:00 GMT; Path=/;; __csrf=tok111; Path=/";
    NSString *compactCookie = [SPNeteaseSession compactCookieStringFromRaw:bloatCookie];
    assertCheck(compactCookie.length > 0 && compactCookie.length < 80
                && [compactCookie containsString:@"MUSIC_A=abc123"]
                && [compactCookie containsString:@"NMTID=xyz789"]
                && ![compactCookie containsString:@"Expires="],
                @"网易云冗长 Set-Cookie 自动精简为紧凑认证字段 (#4)");
    assertCheck([SPAudioRouteHelper currentOutputName].length > 0 && [SPAudioRouteHelper currentOutputSymbolName].length > 0,
                @"音频输出路由实时检测返回有效设备名与图标 (#12)");

    SPAuthService *auth = [SPAuthService shared];
    auth.provider = [SPCloudAuthProvider new];
    SPSocialAPIClient *api = [SPSocialAPIClient shared];
    SPSocialManager *mgr = [SPSocialManager shared];

    uint32_t rnd = arc4random_uniform(900000) + 100000;
    NSString *bobUser = [NSString stringWithFormat:@"bob_%u", rnd];
    NSString *aliceUser = [NSString stringWithFormat:@"alice_%u", rnd];

    // 1. 注册 Bob 账号，设置 Bob 个人状态与正在播放，再切到 Alice 账号验证互关好友、好友动态、私聊、SQLite 缓存与一起听房间
    [api registerWithUsername:bobUser password:@"Spotify123" nickname:@"Bob 音乐人" email:nil completion:^(NSDictionary *bobJson, NSError *bobErr) {
        NSString *bobId = bobJson[@"user"][@"id"];
        NSString *bobAccess = bobJson[@"accessToken"];
        assertCheck(!bobErr && bobId.length > 0 && bobAccess.length > 0, @"云端社交后端注册测试账号 Bob 成功");
        if (bobErr || bobId.length == 0) {
            finishAndRestore();
            return;
        }
        api.accessToken = bobAccess;
        [api updateStatusEmoji:@"🎧" text:@"写代码中 · 勿扰" isBusy:YES clearAfter:@"1h" completion:^(SPSocialStatus *bStatus, NSError *stErr) {
            [api reportNowPlayingTrack:sampleTrack isPlaying:YES positionMs:18000 visibility:@"friends" incognito:@(NO) completion:^(NSError *npErr) {
                api.accessToken = nil;
                assertCheck(!stErr && [bStatus.emoji isEqualToString:@"🎧"] && bStatus.isBusy && !npErr,
                            @"云端 GitHub 风格个人状态与正在播放歌曲上报成功");

                // 2. 通过 SPAuthService 注册并登录 Alice（正式挂载云端会话 + SQLite + WebSocket）
                [auth registerWithAccount:aliceUser password:@"Spotify123" verificationCode:@"" nickname:@"Alice 听友" completion:^(SPUser *aliceSPUser, NSError *aliceErr) {
                    assertCheck(!aliceErr && aliceSPUser != nil && mgr.isCloudSessionActive,
                                @"SPCloudAuthProvider 注册登录并激活 SPSocialManager + SQLite 会话");
                    if (aliceErr || !aliceSPUser) {
                        finishAndRestore();
                        return;
                    }
                    NSString *aliceId = aliceSPUser.userId;
                    NSString *aliceAccess = api.accessToken;

                    // 3. Alice 设置个人状态，然后 Alice 关注 Bob，Bob 回关 Alice -> 自动成为互关好友
                    [api updateStatusEmoji:@"☕" text:@"深夜听歌写方案" isBusy:NO clearAfter:@"4h" completion:^(SPSocialStatus *aSt, NSError *aStErr) {
                        [api followUserId:bobId completion:^(BOOL isFollowing1, BOOL isFriend1, NSString *msg1, NSError *f1Err) {
                            assertCheck(!f1Err && isFollowing1 && !isFriend1, @"单向关注成功且尚未互关不是好友");

                            // 临时用 Bob 的 token 回关 Alice
                            api.accessToken = bobAccess;
                            [api followUserId:aliceId completion:^(BOOL isFollowing2, BOOL isFriend2, NSString *msg2, NSError *f2Err) {
                                api.accessToken = aliceAccess;
                                assertCheck(!f2Err && isFollowing2 && isFriend2, @"双方互相关注自动建立好友关系");

                                // 4. 拉取好友列表、好友动态（可见 Bob 正在播放歌曲）
                                [mgr refreshProfileAndCounts:^(SPSocialUser *me) {
                                    [mgr refreshFriendsAndActivity:^{
                                        SPSocialUser *bobInActivity = nil;
                                        for (SPSocialUser *u in mgr.activityFeed) {
                                            if ([u.userId isEqualToString:bobId]) {
                                                bobInActivity = u;
                                                break;
                                            }
                                        }
                                        assertCheck(mgr.friends.count >= 1
                                                    && bobInActivity != nil
                                                    && [bobInActivity.nowPlaying.track.identifier isEqualToString:sampleTrack.identifier],
                                                    @"好友动态实时展示互关好友正在播放歌曲与忙碌状态");

                                        // 5. 私聊发文本 + 分享歌曲卡片 + 验证本地 SQLite 数据库持久化读写
                                        [api openConversationWithPeerId:bobId completion:^(SPSocialConversation *conv, NSError *convErr) {
                                            assertCheck(!convErr && conv.conversationId.length > 0, @"与互关好友建立私聊会话成功");
                                            if (!conv) {
                                                finishAndRestore();
                                                return;
                                            }
                                            [api sendMessageToConversationId:conv.conversationId
                                                                 clientMsgId:NSUUID.UUID.UUIDString
                                                                        type:@"text"
                                                                        body:@"嗨！你也正在听这首歌呀"
                                                                     payload:nil
                                                                  completion:^(SPSocialMessage *m1, NSError *m1Err) {
                                                [mgr shareTrack:sampleTrack toFriendId:bobId completion:^(BOOL sharedOK, NSError *shErr) {
                                                    [mgr syncMessagesForConversationId:conv.conversationId completion:^(NSArray<SPSocialMessage *> *msgs, NSError *syncErr) {
                                                        NSArray<SPSocialMessage *> *sqliteCached = [mgr cachedMessagesForConversationId:conv.conversationId];
                                                        BOOL hasTextAndCard = (sqliteCached.count >= 2);
                                                        assertCheck(!m1Err && sharedOK && !shErr && !syncErr && hasTextAndCard,
                                                                    @"私聊文本/歌曲卡片发送、云端同步与本地 SQLite 数据库缓存读写通过");

                                                        // 6. 创建一起听房间、点歌、聊天、截图所有核心社交 UI
                                                        [mgr createAndJoinRoomNamed:@"深夜听歌自习室"
                                                                            privacy:@"friends"
                                                                        controlMode:@"everyone"
                                                                       initialTrack:sampleTrack
                                                                         completion:^(SPSocialRoom *room, NSError *roomErr) {
                                                            assertCheck(!roomErr && room != nil && room.inviteCode.length == 6,
                                                                        @"一起听房间创建并生成 6 位邀请码成功");
                                                            [mgr roomSendChatText:@"大家一起听这首，同步很丝滑！" completion:^(NSError *chatErr) {
                                                                assertCheck(!chatErr && mgr.activeRoomMessages.count >= 1,
                                                                            @"一起听房间实时聊天发送与入库成功");

                                                                // 验证播放可见范围与隐身开关即时同步不回弹
                                                                __weak SPSocialManager *weakMgr = mgr;
                                                                [mgr setNowPlayingVisibility:@"public" incognito:YES completion:^(NSError *privErr) {
                                                                    assertCheck(!privErr
                                                                                && [weakMgr.nowPlayingVisibility isEqualToString:@"public"]
                                                                                && [weakMgr.meProfile.nowPlayingVisibility isEqualToString:@"public"]
                                                                                && weakMgr.incognitoListening
                                                                                && weakMgr.meProfile.incognito,
                                                                                @"个人主页播放可见范围与隐身听歌设置实时生效不回弹");

                                                                    // 验证 #7 隐藏个人状态开关实时生效
                                                                    [weakMgr setStatusHidden:YES completion:^(NSError *hideErr) {
                                                                        assertCheck(!hideErr && weakMgr.statusHidden && weakMgr.meProfile.statusHidden,
                                                                                    @"隐藏个人状态设置同步成功 (#7)");
                                                                        [weakMgr setStatusHidden:NO completion:nil];
                                                                    }];

                                                                    // 让 Bob 发一条未读消息给 Alice，便于截图核验私聊列表未读胶囊 (#14)
                                                                    api.accessToken = bobAccess;
                                                                    [api sendMessageToConversationId:conv.conversationId
                                                                                         clientMsgId:NSUUID.UUID.UUIDString
                                                                                                type:@"text"
                                                                                                body:@"刚发的新消息，看看未读角标"
                                                                                             payload:nil
                                                                                          completion:^(SPSocialMessage *bm, NSError *be) {
                                                                        api.accessToken = aliceAccess;
                                                                        [weakMgr refreshConversations:nil];
                                                                    }];

                                                                    // 捕获核心社交界面截图供视觉审查
                                                                    UIWindow *win = [SceneDelegate shared].window ?: rootVC.view.window;
                                                                    SPRootViewController *activeRoot = [win.rootViewController isKindOfClass:SPRootViewController.class]
                                                                        ? (SPRootViewController *)win.rootViewController : rootVC;
                                                                    UINavigationController *nav = (UINavigationController *)activeRoot.tabController.selectedViewController;

                                                                    // 截图 1: 一起听房间（深色模式 + 聊天消息 + 共享队列加入一首歌 + 独立退出按钮）
                                                                    [weakMgr roomAddTrackToQueue:sampleTrack completion:^(NSError *qErr) {
                                                                        SPListenRoomViewController *roomVC = [SPListenRoomViewController new];
                                                                        [nav pushViewController:roomVC animated:NO];
                                                                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                            assertCheck(weakMgr.activeRoomHistory.count >= 1 && weakMgr.activeRoomPlayedTracks.count >= 1,
                                                                                        @"一起听房间自动留存听歌历史记录供回听与导出歌单");
                                                                            [self captureWindow:win named:@"snap_room_dark.png"];

                                                                            // 切换到「队列与记录」分栏并抓拍（展示待播队列 + 已听记录双分区）
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                                                                            [roomVC performSelector:@selector(selectQueueTab)];
#pragma clang diagnostic pop
                                                                            [roomVC.view layoutIfNeeded];
                                                                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                [self captureWindow:win named:@"snap_room_queue_history.png"];
                                                                                // 呼出仿 QQ 音乐退出结算与保存歌单弹窗并抓拍
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                                                                                [roomVC performSelector:@selector(leaveTapped)];
#pragma clang diagnostic pop
                                                                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                    [self captureWindow:win named:@"snap_room_exit_sheet.png"];
                                                                                    [roomVC dismissViewControllerAnimated:NO completion:^{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                                                                                        [roomVC performSelector:@selector(selectChatTab)];
#pragma clang diagnostic pop
                                                                                        // 截图 2: 一体化单页点歌面板 (#5)
                                                                                        [SPRoomSongPickerSheet presentFromViewController:roomVC];
                                                                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                [self captureWindow:win named:@"snap_room_picker.png"];
                                                                                [roomVC dismissViewControllerAnimated:NO completion:^{
                                                                                    // 截图 3: 一起听房间（浅色模式对比审查）
                                                                                    UIUserInterfaceStyle savedStyle = SPTheme.interfaceStyle;
                                                                                    [SPTheme applyInterfaceStyle:UIUserInterfaceStyleLight animated:NO];
                                                                                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                        [self captureWindow:win named:@"snap_room_light.png"];
                                                                                        [SPTheme applyInterfaceStyle:savedStyle animated:NO];

                                                                                        // 截图 4: 首页悬浮「同听中」返回条 (#10)
                                                                                        [nav popToRootViewControllerAnimated:NO];
                                                                                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                            [self captureWindow:win named:@"snap_home_room_banner.png"];

                                                                                            // 截图 5: 私聊会话列表未读胶囊 (#14)
                                                                                            SPConversationsViewController *convsVC = [SPConversationsViewController new];
                                                                                            [nav pushViewController:convsVC animated:NO];
                                                                                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                                [self captureWindow:win named:@"snap_conversations_unread.png"];

                                                                                                // 截图 6: 个人主页（无自定义背景态）
                                                                                                SPUserProfileViewController *profileVC = [[SPUserProfileViewController alloc] initWithUserId:nil];
                                                                                                [nav pushViewController:profileVC animated:NO];
                                                                                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                                    [self captureWindow:win named:@"snap_profile_twilight.png"];

                                                                                                    // 上传 16:9 自定义背景并验证其严格位于灵动岛与导航栏下方不被遮挡
                                                                                                    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(640, 360)];
                                                                                                    UIImage *bannerImg = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                                                                                                        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
                                                                                                        NSArray *colors = @[(id)[UIColor colorWithRed:0.12 green:0.32 blue:0.28 alpha:1].CGColor,
                                                                                                                            (id)[UIColor colorWithRed:0.28 green:0.56 blue:0.46 alpha:1].CGColor,
                                                                                                                            (id)[UIColor colorWithRed:0.86 green:0.62 blue:0.36 alpha:1].CGColor];
                                                                                                        CGFloat locs[] = {0.0, 0.55, 1.0};
                                                                                                        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, locs);
                                                                                                        CGContextDrawLinearGradient(ctx.CGContext, grad, CGPointMake(0, 0), CGPointMake(640, 360), 0);
                                                                                                        CGGradientRelease(grad);
                                                                                                        CGColorSpaceRelease(cs);
                                                                                                        [[UIColor colorWithWhite:1 alpha:0.25] setFill];
                                                                                                        UIBezierPath *sun = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(470, 36, 92, 92)];
                                                                                                        [sun fill];
                                                                                                    }];
                                                                                                    NSData *jpeg = UIImageJPEGRepresentation(bannerImg, 0.85);
                                                                                                    [[SPSocialAPIClient shared] uploadBannerImageData:jpeg mimeType:@"image/jpeg" completion:^(SPSocialUser *updatedB, NSError *upErr) {
                                                                                                        if (updatedB && !upErr) {
                                                                                                            [weakMgr applyUpdatedSelfProfile:updatedB];
                                                                                                        }
                                                                                                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                                            [profileVC.view layoutIfNeeded];
                                                                                                            UIImageView *bv = [profileVC valueForKey:@"bannerImageView"];
                                                                                                            UIImageView *auraView = [profileVC valueForKey:@"navBannerAuraView"];
                                                                                                            UIScrollView *pScroll = [profileVC valueForKey:@"scrollView"];
                                                                                                            CGRect bRect = [bv convertRect:bv.bounds toView:win];
                                                                                                            assertCheck(!bv.hidden && bRect.origin.y >= win.safeAreaInsets.top + 40.0 && CGRectGetHeight(bRect) > 150.0 && auraView.image != nil,
                                                                                                                        [NSString stringWithFormat:@"个人主页自定义背景严格位于灵动岛与导航栏下方且灵动岛色彩虚化衔接生效 (y=%.1f, safeTop=%.1f, h=%.1f)", bRect.origin.y, win.safeAreaInsets.top, CGRectGetHeight(bRect)]);
                                                                                                            assertCheck(pScroll.contentInset.bottom >= 100.0,
                                                                                                                        [NSString stringWithFormat:@"个人主页滚动区已同步底部安全区避开迷你播放器遮挡 (bottomInset=%.1f)", pScroll.contentInset.bottom]);
                                                                                                            [self captureWindow:win named:@"snap_profile_banner.png"];

                                                                                                            // 验证下拉 -80pt 时背景图紧贴导航栏下沿放大拉伸，不露黑色底色
                                                                                                            pScroll.contentOffset = CGPointMake(0, -80.0);
                                                                                                            [profileVC.view layoutIfNeeded];
                                                                                                            CGRect pullRect = [bv convertRect:bv.bounds toView:win];
                                                                                                            assertCheck(fabs(pullRect.origin.y - bRect.origin.y) < 1.5 && CGRectGetHeight(pullRect) >= CGRectGetHeight(bRect) + 75.0,
                                                                                                                        [NSString stringWithFormat:@"个人主页下拉 -80pt 时背景图拉伸放大且不露黑底 (y=%.1f, h=%.1f->%.1f)", pullRect.origin.y, CGRectGetHeight(bRect), CGRectGetHeight(pullRect)]);
                                                                                                            [self captureWindow:win named:@"snap_profile_banner_pull.png"];
                                                                                                            pScroll.contentOffset = CGPointZero;
                                                                                                            [profileVC.view layoutIfNeeded];

                                                                                                            // 浅色模式对比抓拍
                                                                                                            UIUserInterfaceStyle savedBannerStyle = SPTheme.interfaceStyle;
                                                                                                            [SPTheme applyInterfaceStyle:UIUserInterfaceStyleLight animated:NO];
                                                                                                            [profileVC.view layoutIfNeeded];
                                                                                                            [self captureWindow:win named:@"snap_profile_banner_light.png"];
                                                                                                            [SPTheme applyInterfaceStyle:savedBannerStyle animated:NO];

                                                                                                            // 截图 7: 好友动态 vs 互关好友紧凑列表 (#6)
                                                                                                            SPFriendsHubViewController *friendsActVC = [SPFriendsHubViewController new];
                                                                                                            friendsActVC.initialTab = 0;
                                                                                                            [nav pushViewController:friendsActVC animated:NO];
                                                                                                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                                                [self captureWindow:win named:@"snap_friends_hub.png"];

                                                                                                                SPFriendsHubViewController *friendsCompactVC = [SPFriendsHubViewController new];
                                                                                                                friendsCompactVC.initialTab = 1;
                                                                                                                [nav pushViewController:friendsCompactVC animated:NO];
                                                                                                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                                                    [self captureWindow:win named:@"snap_friends_compact.png"];

                                                                                                                    [nav popToRootViewControllerAnimated:NO];
                                                                                                                    [weakMgr leaveActiveRoomWithCompletion:^{
                                                                                                                        assertCheck(weakMgr.activeRoom == nil, @"离开一起听房间并自动清理状态成功");
                                                                                                                        [[SPPlayerService shared] pause];
                                                                                                                        finishAndRestore();
                                                                                                                    }];
                                                                                                                });
                                                                                                            });
                                                                                                        });
                                                                                                    }];
                                                                                                });
                                                                                            });
                                                                                        });
                                                                                    });
                                                                                }];
                                                                            });
                                                                        }];
                                                                    });
                                                                });
                                                            });
                                                        }];
                                                                }];
                                                            }];
                                                        }];
                                                    }];
                                                }];
                                            }];
                                        }];
                                    }];
                                }];
                            }];
                        }];
                    }];
                }];
            }];
        }];
    }];
}

+ (void)pollOnMainWithInterval:(NSTimeInterval)interval
                   maxAttempts:(NSInteger)maxAttempts
                     condition:(BOOL (^)(void))condition
                    completion:(void (^)(void))completion {
    if ((condition && condition()) || maxAttempts <= 0) {
        if (completion) completion();
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(interval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self pollOnMainWithInterval:interval maxAttempts:(maxAttempts - 1) condition:condition completion:completion];
    });
}

+ (void)runUIFlowTestWithRootVC:(SPRootViewController *)rootVC
                       playlist:(SPPlaylist *)playlist
                    assertCheck:(void (^)(BOOL, NSString *))assertCheck
                     completion:(void (^)(void))completion {
    UITabBarController *tab = rootVC.tabController;
    UINavigationController *homeNav = tab.viewControllers[0];

    // 1. 叠加式左侧抽屉展开与收起（验证主视图静止无位移/无抖动）
    tab.selectedIndex = 0;
    [rootVC openSideDrawer];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.40 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        assertCheck(rootVC.isDrawerOpen && CGAffineTransformIsIdentity(rootVC.contentContainer.transform),
                    @"左侧叠加抽屉展开正常且主页面静止无拉伸");
        [self captureWindow:rootVC.view.window named:@"snap_drawer.png"];
        [rootVC closeSideDrawerAnimated:NO completion:nil];

        // 2. 新手引导页 & 原版两级登录注册流
        SPOnboardingViewController *onboarding = [SPOnboardingViewController new];
        [onboarding.view layoutIfNeeded];
        assertCheck(onboarding.slideCount == 4, @"横滑大图引导页初始化与 4 页配置正常");

        [rootVC presentAuthFlow];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.42 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SPNavigationController *authNav = (SPNavigationController *)rootVC.presentedViewController;
            BOOL isWelcomeRoot = [authNav isKindOfClass:SPNavigationController.class]
                && [authNav.topViewController isKindOfClass:SPAuthWelcomeViewController.class];
            assertCheck(isWelcomeRoot, @"登录注册欢迎页以统一导航容器弹出正常");
            UIWindow *authWindow = authNav.view.window ?: rootVC.view.window;
            [self captureWindow:authWindow named:@"snap_welcome.png"];

            SPAuthViewController *loginForm = [[SPAuthViewController alloc] initWithMode:SPAuthModeCodeLogin
                                                                                 context:SPAuthPresentationContextModal];
            if ([authNav isKindOfClass:UINavigationController.class]) {
                [authNav pushViewController:loginForm animated:NO];
                [authNav.view layoutIfNeeded];
            }
            assertCheck([authNav.topViewController isKindOfClass:SPAuthViewController.class] && authNav.viewControllers.count == 2,
                        @"欢迎页推入原版左对齐登录表单页正常");
            NSDictionary *bundleIcons = NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"];
            assertCheck(bundleIcons != nil || [UIImage imageNamed:@"AppIcon60x60"] != nil,
                        @"AppIcon 资源集已编译打包至应用 Bundle");
            [self captureWindow:(authNav.view.window ?: rootVC.view.window) named:@"snap_login.png"];

            SPNeteaseQRLoginViewController *qrVC = [[SPNeteaseQRLoginViewController alloc] initWithContext:SPAuthPresentationContextModal];
            if ([authNav isKindOfClass:UINavigationController.class]) {
                [authNav pushViewController:qrVC animated:NO];
                [authNav.view layoutIfNeeded];
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self captureWindow:(authNav.view.window ?: rootVC.view.window) named:@"snap_qr_login.png"];
                [rootVC dismissViewControllerAnimated:NO completion:^{
                    // 2.5 验证首页 UI 实测下滑自动追加更多分区
                    UIViewController *homeRoot = homeNav.viewControllers.firstObject;
                    UICollectionView *homeCV = nil;
                    for (UIView *sub in homeRoot.view.subviews) {
                        if ([sub isKindOfClass:UICollectionView.class]) {
                            homeCV = (UICollectionView *)sub;
                            break;
                        }
                    }
                    NSInteger initialSecCount = homeCV.numberOfSections;
                    if (homeCV && initialSecCount > 0) {
                        [homeCV layoutIfNeeded];
                        CGFloat targetY = MAX(0, homeCV.contentSize.height - CGRectGetHeight(homeCV.bounds) + 20.0);
                        [homeCV setContentOffset:CGPointMake(0, targetY) animated:NO];
                    }

                    // 3. 动态深浅模式切换 & 设置开关状态（含 UITextEffectsWindow 防黑白屏与 MiniPlayer 槽位布局回归验证）
                    UIUserInterfaceStyle originalStyle = SPTheme.interfaceStyle;
                    [SPTheme applyInterfaceStyle:UIUserInterfaceStyleDark animated:YES];
                    [self captureWindow:rootVC.view.window named:@"snap_netease_home.png"];
                    [SPTheme applyInterfaceStyle:UIUserInterfaceStyleLight animated:YES];
                    CGFloat lightDockLum = SPDockScrimBottomLuminance(rootVC);
                    assertCheck(!SPTheme.isDarkMode && lightDockLum > 0.90,
                                [NSString stringWithFormat:@"动态主题支持切换至浅色模式且 MiniPlayer 渐变底板同步亮化 (lum=%.2f)", lightDockLum]);

                    UIView *detachedView = [UIView new];
                    UITraitCollection *detachedLightTC = [SPTheme resolvedTraitCollectionForView:detachedView];
                    SPUserAvatarButton *probeAvatar = [[SPUserAvatarButton alloc] initWithDiameter:34];
                    UILabel *probeInitial = nil;
                    for (UIView *sub in probeAvatar.subviews) {
                        if ([sub isKindOfClass:UILabel.class]) {
                            probeInitial = (UILabel *)sub;
                            break;
                        }
                    }
                    CGFloat r = 0, g = 0, b = 0, a = 0;
                    [[probeInitial.textColor resolvedColorWithTraitCollection:detachedLightTC] getRed:&r green:&g blue:&b alpha:&a];
                    assertCheck(detachedLightTC.userInterfaceStyle == UIUserInterfaceStyleLight && r > 0.95 && g > 0.95 && b > 0.95,
                                @"浅色模式下头像文字高对比白色且离屏视图主题解析正确");
                    assertCheck((id)homeNav.delegate == (id)homeNav && (id)homeNav.interactivePopGestureRecognizer.delegate == (id)homeNav,
                                @"导航控制器过渡期间侧滑返回冲突保护已启用");

                    BOOL auxiliaryWindowsTransparent = YES;
                    for (UIWindow *win in rootVC.view.window.windowScene.windows) {
                        if (win != rootVC.view.window) {
                            if (win.backgroundColor != nil && ![win.backgroundColor isEqual:UIColor.clearColor]) {
                                auxiliaryWindowsTransparent = NO;
                                break;
                            }
                        }
                    }
                    assertCheck(auxiliaryWindowsTransparent, @"深浅色切换时系统辅助窗口 (UITextEffectsWindow) 保持全透明不遮挡主屏");
                    SPMiniPlayerView *miniPlayerView = nil;
                    for (UIView *sub in rootVC.contentContainer.subviews) {
                        if ([sub isKindOfClass:SPMiniPlayerView.class]) {
                            miniPlayerView = (SPMiniPlayerView *)sub;
                            break;
                        }
                    }
                    [miniPlayerView layoutIfNeeded];
                    assertCheck(miniPlayerView != nil && !CGRectIsEmpty(miniPlayerView.coverView.frame) && CGRectGetWidth(miniPlayerView.coverView.frame) >= 36.0,
                                @"登录后进入主页时底部 MiniPlayer 内部槽位与封面帧同步就位不乱飘");
                    [self captureWindow:rootVC.view.window named:@"snap_home_light.png"];

                    BOOL origPreload = [SPPlayerService shared].isPreloadEnabled;
                    BOOL origHaptic = SPHaptics.isEnabled;
                    [SPPlayerService shared].preloadEnabled = !origPreload;
                    SPHaptics.enabled = !origHaptic;
                    assertCheck([SPPlayerService shared].isPreloadEnabled == !origPreload && SPHaptics.isEnabled == !origHaptic,
                                @"设置开关项（预加载 / 触感反馈）状态读写正常");
                    [SPPlayerService shared].preloadEnabled = origPreload;
                    SPHaptics.enabled = origHaptic;

                    // 3.9 验证首页下拉刷新转圈视图严格位于负 Y 区域不被首行内容遮挡
                    if (homeCV) {
                        [homeCV setContentOffset:CGPointMake(0, -32.0) animated:NO];
                        [homeRoot.view layoutIfNeeded];
                        [self captureWindow:rootVC.view.window named:@"snap_home_pull_mid.png"];

                        [homeCV setContentOffset:CGPointMake(0, -56.0) animated:NO];
                        [homeRoot.view layoutIfNeeded];
                        UIView *refreshHeader = nil;
                        for (UIView *sub in homeCV.subviews) {
                            if ([NSStringFromClass(sub.class) isEqualToString:@"SPHomeRefreshHeaderView"]) {
                                refreshHeader = sub;
                                break;
                            }
                        }
                        UICollectionViewCell *firstHomeCell = [homeCV cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
                        BOOL refreshNoOverlap = (refreshHeader != nil)
                            && (CGRectGetHeight(refreshHeader.frame) >= 50.0)
                            && (CGRectGetMaxY(refreshHeader.frame) <= 0.5)
                            && (!firstHomeCell || CGRectGetMinY(firstHomeCell.frame) >= CGRectGetMaxY(refreshHeader.frame));
                        assertCheck(refreshNoOverlap, @"首页下拉刷新转圈区域严格位于负 Y 留白区不被卡片内容遮挡");
                        [self captureWindow:rootVC.view.window named:@"snap_home_pull_refresh.png"];
                        [homeCV setContentOffset:CGPointZero animated:NO];
                        [homeRoot.view layoutIfNeeded];
                    }

                    // 4. 新动态 / 历史 / 舒展设置页 / 详情页流转
                    SPSettingsViewController *settingsVC = [SPSettingsViewController new];
                    [homeNav pushViewController:settingsVC animated:NO];
                    [settingsVC.view layoutIfNeeded];
                    [self captureWindow:rootVC.view.window named:@"snap_settings_light.png"];

                    [SPTheme applyInterfaceStyle:UIUserInterfaceStyleDark animated:NO];
                    [settingsVC.view layoutIfNeeded];
                    [self captureWindow:rootVC.view.window named:@"snap_settings_dark.png"];

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                    if ([settingsVC respondsToSelector:NSSelectorFromString(@"chooseMusicSource")]) {
                        [settingsVC performSelector:NSSelectorFromString(@"chooseMusicSource")];
                    }
#pragma clang diagnostic pop
                    UIViewController *settingsSheet = rootVC.presentedViewController ?: settingsVC.presentedViewController;
                    BOOL customSheetPresented = (settingsSheet != nil)
                        && ![settingsSheet isKindOfClass:UIAlertController.class]
                        && [NSStringFromClass(settingsSheet.class) isEqualToString:@"SPSettingsSheetController"];
                    NSArray *sheetOptions = customSheetPresented ? [settingsSheet valueForKey:@"options"] : nil;
                    assertCheck(customSheetPresented && sheetOptions.count == 2,
                                @"设置页数据源切换采用自定义 Spotify 底部弹窗且仅保留默认 API 与本地 Mock 两项");
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.38 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        if (settingsSheet) {
                            [settingsSheet.view layoutIfNeeded];
                            [self captureWindow:(settingsSheet.view.window ?: rootVC.view.window) named:@"snap_settings_sheet_dark.png"];
                            [SPTheme applyInterfaceStyle:UIUserInterfaceStyleLight animated:NO];
                            settingsSheet.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
                            [settingsSheet.view layoutIfNeeded];
                            [self captureWindow:(settingsSheet.view.window ?: rootVC.view.window) named:@"snap_settings_sheet_light.png"];
                            [SPTheme applyInterfaceStyle:UIUserInterfaceStyleDark animated:NO];
                            [rootVC dismissViewControllerAnimated:NO completion:nil];
                        }
                    });

                    // 4.2 首页右上角新功能：「听歌统计」平滑样条曲线页 & 「漫游调频」电台页
                    SPMoodRoamViewController *roamVC = [SPMoodRoamViewController new];
                    [roamVC.view layoutIfNeeded]; // 提前并行发起漫游频段曲目检索

                    SPListeningStatsViewController *statsVC = [SPListeningStatsViewController new];
                    [homeNav pushViewController:statsVC animated:NO];
                    [statsVC.view layoutIfNeeded];
                    [statsVC selectRange:SPListeningChartRangeHourly animated:NO];
                    [statsVC.view layoutIfNeeded];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [self captureWindow:rootVC.view.window named:@"snap_stats_dark.png"];

                        for (UIView *sub in statsVC.view.subviews) {
                            if ([sub isKindOfClass:UIScrollView.class]) {
                                UIScrollView *sv = (UIScrollView *)sub;
                                CGFloat maxY = MAX(0.0, sv.contentSize.height - CGRectGetHeight(sv.bounds) + sv.adjustedContentInset.bottom);
                                [sv setContentOffset:CGPointMake(0, maxY) animated:NO];
                                [statsVC.view layoutIfNeeded];
                                break;
                            }
                        }
                        [self captureWindow:rootVC.view.window named:@"snap_stats_lower.png"];

                        [SPTheme applyInterfaceStyle:UIUserInterfaceStyleLight animated:NO];
                        for (UIView *sub in statsVC.view.subviews) {
                            if ([sub isKindOfClass:UIScrollView.class]) {
                                [(UIScrollView *)sub setContentOffset:CGPointZero animated:NO];
                                break;
                            }
                        }
                        [statsVC selectRange:SPListeningChartRange7Days animated:NO];
                        [statsVC.view layoutIfNeeded];
                        [self captureWindow:rootVC.view.window named:@"snap_stats_light.png"];

                        [SPTheme applyInterfaceStyle:UIUserInterfaceStyleDark animated:NO];
                        [statsVC.view layoutIfNeeded];
                        SPListeningStatsSnapshot *realSnap = [[SPListeningStatsStore shared] currentSnapshot];
                        BOOL statsOK = (statsVC.selectedRange == SPListeningChartRange7Days)
                            && (realSnap.points7Days.count == 7)
                            && (realSnap.pointsHourly.count == 12)
                            && (realSnap.hourlyMinutes24.count == 24)
                            && (realSnap.hourlyPlays24.count == 24);
                        assertCheck(statsOK, @"听歌统计页（编辑式趋势图 / 24h声波节律 / 真实单曲排行）渲染与切换正常");
                        [homeNav popViewControllerAnimated:NO];

                    SPActivityViewController *activityVC = [SPActivityViewController new];
                    SPHistoryViewController *historyVC = [SPHistoryViewController new];
                    SPDetailViewController *detailVC = [[SPDetailViewController alloc] initWithMediaItem:playlist];
                    [homeNav pushViewController:activityVC animated:NO];
                    [homeNav pushViewController:historyVC animated:NO];
                    [homeNav pushViewController:detailVC animated:NO];
                    [detailVC.view layoutIfNeeded];
                    assertCheck(homeNav.viewControllers.count == 5, @"新动态/收听历史/设置/详情页推入正常");
                    [SPTheme applyInterfaceStyle:originalStyle animated:NO];

                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.85 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        if (homeCV) {
                            assertCheck(homeCV.numberOfSections > initialSecCount,
                                        [NSString stringWithFormat:@"首页下滑自动拉取并平滑插入新分区 (%ld -> %ld)",
                                         (long)initialSecCount, (long)homeCV.numberOfSections]);
                        }
                        [self captureWindow:rootVC.view.window named:@"snap_netease_detail.png"];
                        SPArtist *sampleArtist = playlist.tracks.firstObject.artists.firstObject;
                        if (sampleArtist.identifier.length > 0) {
                            SPDetailViewController *artistVC = [[SPDetailViewController alloc] initWithMediaItem:sampleArtist];
                            [homeNav pushViewController:artistVC animated:NO];
                            [artistVC.view layoutIfNeeded];
                        }
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            if (sampleArtist.identifier.length > 0) {
                                [self captureWindow:rootVC.view.window named:@"snap_artist_detail.png"];
                            }
                            [homeNav pushViewController:roamVC animated:NO];
                            [roamVC.view layoutIfNeeded];
                            [self pollOnMainWithInterval:0.25 maxAttempts:14 condition:^BOOL {
                                return roamVC.currentTrackCount > 0;
                            } completion:^{
                                assertCheck(roamVC.currentTrackCount > 0, @"漫游调频电台页刻度调谐与真实曲目流拉取成功");
                                [self captureWindow:rootVC.view.window named:@"snap_mood_roam.png"];
                                [SPTheme applyInterfaceStyle:UIUserInterfaceStyleLight animated:NO];
                                [roamVC.view layoutIfNeeded];
                                [self captureWindow:rootVC.view.window named:@"snap_mood_roam_light.png"];
                                [SPTheme applyInterfaceStyle:originalStyle animated:NO];
                                [homeNav popToRootViewControllerAnimated:NO];

                        // 5. 真实网易云搜索页、焦点遮罩点击收起键盘与搜索结果
                        tab.selectedIndex = 1;
                        UINavigationController *searchNav = tab.viewControllers[1];
                        UIViewController *searchRoot = searchNav.viewControllers.firstObject;
                        [rootVC.view layoutIfNeeded];
                        [tab.view layoutIfNeeded];
                        [searchNav.view layoutIfNeeded];
                        [searchRoot.view layoutIfNeeded];

                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            UIControl *searchScrim = nil;
                            UITextField *searchField = nil;
                            UICollectionView *searchCV = nil;
                            for (UIView *sub in searchRoot.view.subviews) {
                                if ([sub isMemberOfClass:UIControl.class]) {
                                    searchScrim = (UIControl *)sub;
                                } else if ([sub isKindOfClass:UICollectionView.class]) {
                                    searchCV = (UICollectionView *)sub;
                                }
                                for (UIView *inner in sub.subviews) {
                                    if ([inner isKindOfClass:UITextField.class]) {
                                        searchField = (UITextField *)inner;
                                    }
                                }
                            }
                            BOOL scrimShownOnFocus = NO;
                            BOOL scrimDismissedOnTap = NO;
                            if (searchScrim && searchField) {
                                BOOL became = [searchField becomeFirstResponder];
                                scrimShownOnFocus = became && !searchScrim.hidden;
                                [searchScrim sendActionsForControlEvents:UIControlEventTouchUpInside];
                                scrimDismissedOnTap = !searchField.isFirstResponder;
                            }
                            assertCheck(scrimShownOnFocus && scrimDismissedOnTap,
                                        @"搜索页弹出键盘显示聚焦遮罩且轻触遮罩立即收起键盘");

                            [[SPMusicRepository shared] searchWithKeyword:@"周杰伦" completion:^(SPSearchResult *res, NSError *err) {
                                assertCheck(!err && res.tracks.count > 0 && res.playlists.count > 0,
                                            @"真实网易云搜索 (周杰伦) 返回单曲与歌单成功");
                            }];

                            [self pollOnMainWithInterval:0.25 maxAttempts:16 condition:^BOOL {
                                return searchCV != nil && [searchCV numberOfItemsInSection:0] > 0;
                            } completion:^{
                                [self captureWindow:rootVC.view.window named:@"snap_netease_search.png"];
                                tab.selectedIndex = 2;
                                [rootVC.view layoutIfNeeded];
                                [tab.view layoutIfNeeded];
                                UINavigationController *libNav = tab.viewControllers[2];
                                UIViewController *libRoot = libNav.viewControllers.firstObject;
                                [libNav.view layoutIfNeeded];
                                [libRoot.view layoutIfNeeded];
                                __block UICollectionView *libCV = nil;
                                [self pollOnMainWithInterval:0.30 maxAttempts:20 condition:^BOOL {
                                    for (UIView *sub in libRoot.view.subviews) {
                                        if ([sub isKindOfClass:UICollectionView.class]) {
                                            libCV = (UICollectionView *)sub;
                                            break;
                                        }
                                    }
                                    return libCV != nil && libCV.numberOfSections == 2 && [libCV numberOfItemsInSection:1] > 0;
                                } completion:^{
                                    assertCheck(libCV != nil && libCV.numberOfSections == 2
                                                && [libCV numberOfItemsInSection:0] >= 2
                                                && [libCV numberOfItemsInSection:1] > 0,
                                                @"音乐库分区展示「我的音乐」与「网易云精选推荐」成功");
                                    [self captureWindow:rootVC.view.window named:@"snap_library_split.png"];

                                // 验证首页「播客」标签页面截图
                                tab.selectedIndex = 0;
                                UIButton *allChip = nil;
                                UIButton *podcastChip = nil;
                                for (UIView *sub in homeRoot.view.subviews) {
                                    for (UIView *inner in sub.subviews) {
                                        for (UIView *leaf in inner.subviews) {
                                            if ([leaf isKindOfClass:UIButton.class]) {
                                                UIButton *b = (UIButton *)leaf;
                                                if ([b.configuration.title isEqualToString:SPText(@"全部")]) allChip = b;
                                                if ([b.configuration.title isEqualToString:SPText(@"播客")]) podcastChip = b;
                                            }
                                        }
                                    }
                                }
                                [podcastChip sendActionsForControlEvents:UIControlEventTouchUpInside];

                                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                        [self captureWindow:rootVC.view.window named:@"snap_home_podcast.png"];
                                        [allChip sendActionsForControlEvents:UIControlEventTouchUpInside];

                                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                            [self captureWindow:rootVC.view.window named:@"snap_miniplayer_home.png"];
                                            [rootVC presentNowPlaying];
                                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.60 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                UIViewController *presentedNP = rootVC.presentedViewController;
                                                assertCheck([presentedNP isKindOfClass:SPNowPlayingViewController.class],
                                                            @"全屏播放页 Hero 转场弹出成功");
                                                [self captureWindow:(presentedNP.view.window ?: rootVC.view.window) named:@"snap_nowplaying_main.png"];

                                                // 下滑/滚动至播放页内嵌歌词卡片
                                                UIScrollView *mainVertScroll = nil;
                                                for (UIView *sub in presentedNP.view.subviews) {
                                                    if ([sub isKindOfClass:UIScrollView.class]) {
                                                        mainVertScroll = (UIScrollView *)sub;
                                                        break;
                                                    }
                                                }
                                                if (mainVertScroll) {
                                                    CGFloat maxY = MAX(0, mainVertScroll.contentSize.height - CGRectGetHeight(mainVertScroll.bounds));
                                                    [mainVertScroll setContentOffset:CGPointMake(0, maxY) animated:NO];
                                                    [presentedNP.view layoutIfNeeded];
                                                }
                                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                    [self captureWindow:(presentedNP.view.window ?: rootVC.view.window) named:@"snap_nowplaying_lyrics.png"];
                                                    if (mainVertScroll) {
                                                        [mainVertScroll setContentOffset:CGPointZero animated:NO];
                                                    }

                                                    SPTrack *nowTrack = [SPPlayerService shared].currentTrack;
                                                    SPFullScreenLyricsViewController *fullLyrics = [[SPFullScreenLyricsViewController alloc] initWithTrack:nowTrack
                                                                                                                                      document:nil
                                                                                                                                    themeColor:SPTheme.brandGreenColor
                                                                                                                               showTranslation:YES];
                                                    [presentedNP presentViewController:fullLyrics animated:NO completion:nil];
                                                    [fullLyrics.view layoutIfNeeded];
                                                    assertCheck(presentedNP.presentedViewController == fullLyrics
                                                                && fullLyrics.modalPresentationStyle == UIModalPresentationOverFullScreen,
                                                                @"全屏实时歌词页面以 OverFullScreen 平滑弹出正常");
                                                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                        [self captureWindow:(fullLyrics.view.window ?: rootVC.view.window) named:@"snap_lyrics_fullscreen.png"];
                                                        [presentedNP dismissViewControllerAnimated:NO completion:^{
                                                            UIImage *cachedImg = nowTrack.coverURL.length
                                                                ? [SDImageCache.sharedImageCache imageFromCacheForKey:nowTrack.coverURL] : nil;
                                                            SPCoverPreviewViewController *coverPreview = [[SPCoverPreviewViewController alloc] initWithTrack:nowTrack
                                                                                                                                             placeholderImage:cachedImg
                                                                                                                                                   themeColor:SPTheme.brandGreenColor];
                                                            coverPreview.modalPresentationStyle = UIModalPresentationOverFullScreen;
                                                            [presentedNP presentViewController:coverPreview animated:NO completion:nil];
                                                            [coverPreview.view layoutIfNeeded];
                                                            assertCheck(presentedNP.presentedViewController == coverPreview,
                                                                        @"QQ 音乐风格高清封面大图浏览页弹出正常");
                                                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                [self captureWindow:(coverPreview.view.window ?: rootVC.view.window) named:@"snap_cover_preview.png"];
                                                                [presentedNP dismissViewControllerAnimated:NO completion:^{
                                                                    [[SPPlayerService shared] seekToTime:25.0];
                                                                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                        assertCheck(fabs([SPPlayerService shared].currentTime - 25.0) < 2.0, @"全屏播放页 Seek 进度稳定无跳变");

                                                                        // 睡眠定时开启与取消验证
                                                                        SPPlayerService *playerSvc = [SPPlayerService shared];
                                                                        [playerSvc setSleepTimerMinutes:15];
                                                                        BOOL timerStarted = playerSvc.isSleepTimerActive && playerSvc.sleepTimerRemaining > 800;
                                                                        [playerSvc setSleepTimerMinutes:0];
                                                                        BOOL timerStopped = !playerSvc.isSleepTimerActive;
                                                                        assertCheck(timerStarted && timerStopped, @"抽屉睡眠定时设置与取消状态正常");

                                                                        [rootVC dismissViewControllerAnimated:NO completion:^{
                                                                            // 模拟登录态用户播放中退出账号：播放必须立即停止并回归空白播放页状态
                                                                            [[SPAuthService shared] logout];
                                                                            BOOL playbackReset = (playerSvc.currentTrack == nil)
                                                                                && (playerSvc.state == SPPlaybackStateIdle)
                                                                                && !playerSvc.isPlaying
                                                                                && (MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo == nil);
                                                                            assertCheck(playbackReset, @"播放中退出账号后立即停止音乐并清空锁屏/队列状态");

                                                                            [rootVC presentNowPlaying];
                                                                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                                                UIViewController *emptyNP = rootVC.presentedViewController;
                                                                                assertCheck([emptyNP isKindOfClass:SPNowPlayingViewController.class],
                                                                                            @"空白待机播放页弹出展示正常");
                                                                                [self captureWindow:(emptyNP.view.window ?: rootVC.view.window) named:@"snap_nowplaying_empty.png"];
                                                                                [rootVC dismissViewControllerAnimated:NO completion:^{
                                                                                    tab.selectedIndex = 0;
                                                                                    [self captureWindow:rootVC.view.window named:@"snap_miniplayer_idle.png"];

                                                                                    UIUserInterfaceStyle savedStyle = SPTheme.interfaceStyle;
                                                                                    [SPTheme applyInterfaceStyle:UIUserInterfaceStyleLight animated:NO];
                                                                                    [[SceneDelegate shared] transitionToAuthWelcomeAnimated:NO];
                                                                                    [[SceneDelegate shared] transitionToMainAppAnimated:NO];
                                                                                    SPRootViewController *reloggedLightRoot = (SPRootViewController *)[SceneDelegate shared].window.rootViewController;
                                                                                    CGFloat reloggedLightLum = [reloggedLightRoot isKindOfClass:SPRootViewController.class] ? SPDockScrimBottomLuminance(reloggedLightRoot) : -1.0;

                                                                                    [SPTheme applyInterfaceStyle:UIUserInterfaceStyleDark animated:NO];
                                                                                    [[SceneDelegate shared] transitionToAuthWelcomeAnimated:NO];
                                                                                    [[SceneDelegate shared] transitionToMainAppAnimated:NO];
                                                                                    SPRootViewController *reloggedDarkRoot = (SPRootViewController *)[SceneDelegate shared].window.rootViewController;
                                                                                    CGFloat reloggedDarkLum = [reloggedDarkRoot isKindOfClass:SPRootViewController.class] ? SPDockScrimBottomLuminance(reloggedDarkRoot) : -1.0;

                                                                                    assertCheck(reloggedLightLum > 0.90 && reloggedDarkLum >= 0.0 && reloggedDarkLum < 0.15,
                                                                                                [NSString stringWithFormat:@"退出重登切换根控制器后 MiniPlayer 渐变底板严格匹配当前主题 (Light=%.2f, Dark=%.2f)",
                                                                                                 reloggedLightLum, reloggedDarkLum]);
                                                                                    [SPTheme applyInterfaceStyle:savedStyle animated:NO];

                                                                                    if (completion) completion();
                                                                                }];
                                                                            });
                                                                        }];
                                                                    });
                                                                }];
                                                            });
                                                        }];
                                                    });
                                                });
                                            });
                                        });
                                    });
                                }];
                            }];
                        });
                            }];
                        });
                    });
                    });
                }];
            });
        });
    });
}

+ (void)finishReport:(NSArray<NSString *> *)logs
                pass:(NSInteger)passCount
                fail:(NSInteger)failCount
          completion:(void (^)(BOOL, NSString *))completion {
    [[SPPlayerService shared] pause];
    SPAudioCacheManager *audioCache = [SPAudioCacheManager shared];
    SPMusicRepository *repo = [SPMusicRepository shared];
    NSString *stats = [NSString stringWithFormat:@"\n[Cache Stats] L1(URL:%lu Asset:%lu) L2(Disk:%lu首/%.2fMB Hit:%lu/%lu) L3(Meta:%lu Hit:%lu)",
                       (unsigned long)audioCache.resolvedURLCount,
                       (unsigned long)audioCache.memoryAssetCount,
                       (unsigned long)audioCache.diskCachedTrackCount,
                       audioCache.diskCacheBytes / (1024.0 * 1024.0),
                       (unsigned long)audioCache.totalHitCount,
                       (unsigned long)audioCache.totalRequestCount,
                       (unsigned long)repo.cachedEntryCount,
                       (unsigned long)repo.cacheHitCount];

    BOOL allPassed = (failCount == 0);
    NSString *summary = [NSString stringWithFormat:@"[SPSelfTest] %@ (%ld passed, %ld failed)\n%@%@",
                         allPassed ? @"ALL TESTS PASSED" : @"SOME TESTS FAILED",
                         (long)passCount, (long)failCount,
                         [logs componentsJoinedByString:@"\n"],
                         stats];
    NSLog(@"\n%@", summary);

    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *reportPath = [docs stringByAppendingPathComponent:@"selftest_report.txt"];
    [summary writeToFile:reportPath atomically:YES encoding:NSUTF8StringEncoding error:nil];

    [SPToast showMessage:allPassed
        ? [NSString stringWithFormat:@"自检全过 (%ld/%ld) · 缓存命中 %lu 次", (long)passCount, (long)(passCount + failCount), (unsigned long)audioCache.totalHitCount]
        : [NSString stringWithFormat:@"自检发现 %ld 项失败", (long)failCount]];

    if (completion) completion(allPassed, summary);
}

@end
