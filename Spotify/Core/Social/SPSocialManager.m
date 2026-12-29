//
//  SPSocialManager.m
//  Spotify
//

#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPRealtimeClient.h"
#import "SPSocialDatabase.h"
#import "SPAuthService.h"
#import "SPPlayerService.h"
#import "SPLibraryStore.h"
#import "SPHistoryStore.h"
#import "SPListeningStatsStore.h"
#import "SPToast.h"

NSNotificationName const SPSocialStateDidUpdateNotification = @"com.dyyxs.spotify.social.stateDidUpdate";
NSNotificationName const SPSocialMessageDidReceiveNotification = @"com.dyyxs.spotify.social.messageDidReceive";
NSNotificationName const SPSocialRoomDidUpdateNotification = @"com.dyyxs.spotify.social.roomDidUpdate";
NSNotificationName const SPSocialRoomDidCloseNotification = @"com.dyyxs.spotify.social.roomDidClose";
NSNotificationName const SPSocialRoomChatDidReceiveNotification = @"com.dyyxs.spotify.social.roomChatDidReceive";
NSNotificationName const SPSocialTypingDidUpdateNotification = @"com.dyyxs.spotify.social.typingDidUpdate";
NSNotificationName const SPSocialRoomReactionDidReceiveNotification = @"com.dyyxs.spotify.social.roomReactionDidReceive";
NSNotificationName const SPSocialMessageDidRecallNotification = @"com.dyyxs.spotify.social.messageDidRecall";

static NSString * _Nullable SPSafeSocialIDString(id _Nullable val) {
    if ([val isKindOfClass:NSString.class]) {
        NSString *s = (NSString *)val;
        return s.length > 0 ? s : nil;
    }
    if ([val isKindOfClass:NSNumber.class]) {
        return [(NSNumber *)val stringValue];
    }
    return nil;
}

@interface SPSocialManager () <SPAuthObserver, SPPlayerObserver>
@property (nonatomic, strong, nullable) SPSocialUser *meProfile;
@property (nonatomic, copy) NSArray<SPSocialUser *> *friends;
@property (nonatomic, copy) NSArray<SPSocialUser *> *following;
@property (nonatomic, copy) NSArray<SPSocialUser *> *followers;
@property (nonatomic, copy) NSArray<SPSocialUser *> *activityFeed;
@property (nonatomic, copy) NSArray<SPSocialConversation *> *conversations;
@property (nonatomic, assign) NSInteger totalUnreadCount;

@property (nonatomic, copy) NSString *nowPlayingVisibility;
@property (nonatomic, assign) BOOL incognitoListening;
@property (nonatomic, assign) BOOL statusHidden;
@property (nonatomic, assign) BOOL applyingCloudLibraryMerge;
@property (nonatomic, copy, nullable) NSString *cachedPushTokenHex;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *roomDetachedByUserId;
@property (nonatomic, strong, nullable) NSTimer *libraryUploadDebounceTimer;

@property (nonatomic, strong, nullable) SPSocialRoom *activeRoom;
@property (nonatomic, strong) NSMutableArray<SPSocialMessage *> *roomMessagesMutable;
@property (nonatomic, strong) NSMutableArray<SPSocialRoomHistoryItem *> *roomLocalHistoryMutable;
@property (nonatomic, copy, nullable) NSString *roomPlaybackWarning;

@property (nonatomic, assign) CFAbsoluteTime lastNowPlayingReportTime;
@property (nonatomic, copy, nullable) NSString *lastReportedTrackId;
@property (nonatomic, assign) BOOL lastReportedPlaying;

@property (nonatomic, strong, nullable) NSTimer *roomDriftTimer;
@property (nonatomic, assign) BOOL applyingRemoteRoomState;
@property (nonatomic, assign) BOOL handlingRoomTrackFinish;
@property (nonatomic, assign) BOOL roomLocallyDetached;
@property (nonatomic, assign) BOOL syncingOutsideRoomAction;
@property (nonatomic, assign) NSInteger scheduledLeadToken;
@property (nonatomic, assign) NSUInteger roomSeekGeneration;
@property (nonatomic, copy, nullable) NSString *activeSessionUserId;
@end

@implementation SPSocialManager

+ (instancetype)shared {
    static SPSocialManager *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [SPSocialManager new]; });
    return instance;
}

- (instancetype)init {
    if (self = [super init]) {
        _friends = @[];
        _following = @[];
        _followers = @[];
        _activityFeed = @[];
        _conversations = @[];
        _roomMessagesMutable = [NSMutableArray array];
        _roomLocalHistoryMutable = [NSMutableArray array];
        _nowPlayingVisibility = @"friends";

        __weak typeof(self) weakSelf = self;
        [SPSocialAPIClient shared].onTokensRefreshed = ^(NSString *accessToken, NSString *refreshToken) {
            [[SPAuthService shared] updateCurrentUserTokensAccess:accessToken refresh:refreshToken];
            [[SPRealtimeClient shared] connectWithAccessToken:accessToken];
            (void)weakSelf;
        };

        [[SPAuthService shared] addObserver:self];
        [[SPPlayerService shared] addObserver:self];
        [SPPlayerService shared].onTrackDidFinishIntercept = ^BOOL(SPTrack *finishedTrack) {
            return [weakSelf handleRoomTrackDidFinish:finishedTrack];
        };
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(handleRealtimeEvent:) name:SPRealtimeEventNotification object:nil];
        [nc addObserver:self selector:@selector(handleRealtimeConnectionChange:) name:SPRealtimeConnectionStateDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(handleLocalLibraryDidUpdate) name:SPLibraryDidUpdateNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [self.roomDriftTimer invalidate];
    [self.libraryUploadDebounceTimer invalidate];
    [[SPAuthService shared] removeObserver:self];
    [[SPPlayerService shared] removeObserver:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)isCloudSessionActive {
    SPUser *u = [SPAuthService shared].currentUser;
    return u != nil && u.accessToken.length > 0 && u.refreshToken.length > 0;
}

- (BOOL)isRealtimeConnected {
    return [SPRealtimeClient shared].isConnected;
}

- (NSArray<SPSocialMessage *> *)activeRoomMessages {
    return [self.roomMessagesMutable copy];
}

- (NSArray<SPSocialRoomHistoryItem *> *)activeRoomHistory {
    if (self.activeRoom.history.count > 0) {
        return [self.activeRoom.history copy];
    }
    return [self.roomLocalHistoryMutable copy];
}

- (NSArray<SPTrack *> *)activeRoomPlayedTracks {
    NSMutableArray<SPTrack *> *result = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    void (^addTrack)(SPTrack *) = ^(SPTrack *t) {
        if (!t || t.identifier.length == 0 || [seen containsObject:t.identifier]) return;
        [seen addObject:t.identifier];
        [result addObject:t];
    };
    // 历史记录倒序存储，保存为歌单时按实际先后听歌顺序排列更贴近回忆体验
    NSArray<SPSocialRoomHistoryItem *> *hist = self.activeRoomHistory;
    for (SPSocialRoomHistoryItem *item in [hist reverseObjectEnumerator]) {
        addTrack(item.track);
    }
    addTrack(self.activeRoom.currentTrack);
    return [result copy];
}

- (void)recordTrackInLocalRoomHistory:(nullable SPTrack *)track playedByNickname:(nullable NSString *)nick {
    if (!track || track.identifier.length == 0) return;
    SPSocialRoomHistoryItem *first = self.roomLocalHistoryMutable.firstObject;
    if (first && [first.track.identifier isEqualToString:track.identifier]) return;
    SPSocialRoomHistoryItem *item = [SPSocialRoomHistoryItem new];
    item.itemId = [NSString stringWithFormat:@"local_%@", NSUUID.UUID.UUIDString];
    item.track = track;
    item.playedByNickname = nick.length > 0 ? nick : (self.meProfile.nickname ?: NSLocalizedString(@"房间成员", nil));
    [self.roomLocalHistoryMutable insertObject:item atIndex:0];
    if (self.roomLocalHistoryMutable.count > 100) {
        [self.roomLocalHistoryMutable removeLastObject];
    }
}

- (void)syncLocalRoomHistoryWithRoom:(nullable SPSocialRoom *)room {
    if (!room) return;
    if (room.history.count > 0) {
        [self.roomLocalHistoryMutable setArray:room.history];
    }
    if (room.currentTrack) {
        [self recordTrackInLocalRoomHistory:room.currentTrack playedByNickname:nil];
    }
}

- (BOOL)isActiveRoomHost {
    SPUser *u = [SPAuthService shared].currentUser;
    return self.activeRoom != nil && u.userId.length > 0 && [self.activeRoom.hostId isEqualToString:u.userId];
}

- (BOOL)canControlActiveRoom {
    if (!self.activeRoom) return NO;
    return self.isActiveRoomHost || [self.activeRoom.controlMode isEqualToString:@"everyone"];
}

#pragma mark - Session Lifecycle

- (void)syncWithCurrentAuthUser {
    SPUser *user = [SPAuthService shared].currentUser;
    BOOL hasCloudUser = (user && user.accessToken.length > 0 && user.refreshToken.length > 0);
    NSString *nextUserId = hasCloudUser ? user.userId : nil;
    BOOL switchingAwayFromPrevious = (self.activeSessionUserId.length > 0 && ![self.activeSessionUserId isEqualToString:(nextUserId ?: @"")]);

    if (switchingAwayFromPrevious || !hasCloudUser) {
        NSString *oldRoomId = self.activeRoom.roomId;
        NSString *oldAccess = [SPSocialAPIClient shared].accessToken;
        NSString *oldRefresh = [SPSocialAPIClient shared].refreshToken;
        if (oldAccess.length > 0 && oldRoomId.length > 0) {
            [[SPSocialAPIClient shared] leaveRoomWithId:oldRoomId completion:nil];
        }
        if (oldAccess.length > 0 && self.cachedPushTokenHex.length > 0) {
            [[SPSocialAPIClient shared] unregisterDevicePushToken:self.cachedPushTokenHex completion:nil];
        }
        if (oldRefresh.length > 0) {
            [[SPSocialAPIClient shared] logoutWithRefreshToken:oldRefresh completion:nil];
        }
        [self stopRoomSyncEngine];
        [self.libraryUploadDebounceTimer invalidate];
        self.libraryUploadDebounceTimer = nil;
        self.activeRoom = nil;
        self.handlingRoomTrackFinish = NO;
        self.roomLocallyDetached = NO;
        self.roomSeekGeneration += 1;
        self.roomPlaybackWarning = nil;
        [self.roomMessagesMutable removeAllObjects];
        [self.roomLocalHistoryMutable removeAllObjects];
        [self.roomDetachedByUserId removeAllObjects];
        [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
    }

    if (hasCloudUser) {
        self.activeSessionUserId = nextUserId;
        [SPSocialAPIClient shared].accessToken = user.accessToken;
        [SPSocialAPIClient shared].refreshToken = user.refreshToken;
        [[SPSocialDatabase shared] switchToUserId:user.userId];

        // 先将游客态/旧版本地音乐库、历史与听歌统计无缝迁移至当前账号（随后清理游客副本以保持多账号隔离）
        BOOL migLib = [[SPLibraryStore shared] migrateGuestAndLegacyDataIntoCurrentUserIfNeeded];
        BOOL migHist = [[SPHistoryStore shared] migrateGuestDataIntoCurrentUserIfNeeded];
        BOOL migStats = [[SPListeningStatsStore shared] migrateGuestDataIntoCurrentUserIfNeeded];
        if (migLib || migHist || migStats) {
            [SPToast showMessage:NSLocalizedString(@"已同步之前的本地歌单与收听记录", nil)];
        }

        // 优先从本地 SQLite 秒级回填缓存，随后联网同步
        self.meProfile = [[SPSocialDatabase shared] loadSelfProfile];
        self.statusHidden = self.meProfile.statusHidden;
        if (self.meProfile.nickname.length > 0) {
            [[SPAuthService shared] updateCurrentUserNickname:self.meProfile.nickname];
        }
        self.friends = [[SPSocialDatabase shared] loadUsersForRelation:@"friends"];
        self.following = [[SPSocialDatabase shared] loadUsersForRelation:@"following"];
        self.followers = [[SPSocialDatabase shared] loadUsersForRelation:@"followers"];
        self.activityFeed = [[SPSocialDatabase shared] loadUsersForRelation:@"activity"];
        self.conversations = [[SPSocialDatabase shared] loadConversations];
        [self recomputeUnreadCount];

        [[SPRealtimeClient shared] connectWithAccessToken:user.accessToken];
        if (self.cachedPushTokenHex.length > 0) {
            [self registerDevicePushTokenHex:self.cachedPushTokenHex];
        }
        [self refreshAllSocialData];
        [self syncCloudLibraryOnSessionStart];
        [self postStateUpdate];
    } else {
        self.activeSessionUserId = nil;
        [SPSocialAPIClient shared].accessToken = nil;
        [SPSocialAPIClient shared].refreshToken = nil;
        [[SPRealtimeClient shared] disconnect];
        [[SPSocialDatabase shared] switchToUserId:nil];

        self.statusHidden = NO;
        self.meProfile = nil;
        self.friends = @[];
        self.following = @[];
        self.followers = @[];
        self.activityFeed = @[];
        self.conversations = @[];
        self.totalUnreadCount = 0;
        [self postStateUpdate];
    }
}

- (void)authServiceDidChangeUser:(SPAuthService *)authService {
    [self syncWithCurrentAuthUser];
}

- (void)refreshAllSocialData {
    if (!self.isCloudSessionActive) return;
    [self refreshProfileAndCounts:nil];
    [self refreshFriendsAndActivity:nil];
    [self refreshConversations:nil];
}

- (void)refreshProfileAndCounts:(void (^ _Nullable)(SPSocialUser * _Nullable))completion {
    if (!self.isCloudSessionActive) {
        if (completion) completion(nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchMeWithCompletion:^(SPSocialUser *user, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (user && !error) {
            strongSelf.meProfile = user;
            if (user.nowPlayingVisibility.length > 0) strongSelf.nowPlayingVisibility = user.nowPlayingVisibility;
            strongSelf.incognitoListening = user.incognito;
            strongSelf.statusHidden = user.statusHidden;
            strongSelf.totalUnreadCount = user.unreadCount;
            [[SPSocialDatabase shared] saveSelfProfile:user];
            if (user.nickname.length > 0) {
                [[SPAuthService shared] updateCurrentUserNickname:user.nickname];
            }
            [strongSelf postStateUpdate];
        }
        if (completion) completion(user);
    }];
}

- (void)applyUpdatedSelfProfile:(SPSocialUser *)profile {
    if (!profile) return;
    profile.unreadCount = self.totalUnreadCount;
    self.meProfile = profile;
    if (profile.nowPlayingVisibility.length > 0) self.nowPlayingVisibility = profile.nowPlayingVisibility;
    self.incognitoListening = profile.incognito;
    self.statusHidden = profile.statusHidden;
    [[SPSocialDatabase shared] saveSelfProfile:profile];
    if (profile.nickname.length > 0) {
        [[SPAuthService shared] updateCurrentUserNickname:profile.nickname];
    }
    [self postStateUpdate];
}

- (void)refreshFriendsAndActivity:(void (^ _Nullable)(void))completion {
    if (!self.isCloudSessionActive) {
        if (completion) completion();
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_group_t g = dispatch_group_create();

    dispatch_group_enter(g);
    [[SPSocialAPIClient shared] fetchFriendsWithCompletion:^(NSArray<SPSocialUser *> *friends, NSError *error) {
        if (!error && friends) {
            weakSelf.friends = friends;
            [[SPSocialDatabase shared] saveUsers:friends forRelation:@"friends"];
        }
        dispatch_group_leave(g);
    }];

    dispatch_group_enter(g);
    [[SPSocialAPIClient shared] fetchFollowingWithCompletion:^(NSArray<SPSocialUser *> *users, NSError *error) {
        if (!error && users) {
            weakSelf.following = users;
            [[SPSocialDatabase shared] saveUsers:users forRelation:@"following"];
        }
        dispatch_group_leave(g);
    }];

    dispatch_group_enter(g);
    [[SPSocialAPIClient shared] fetchFollowersWithCompletion:^(NSArray<SPSocialUser *> *users, NSError *error) {
        if (!error && users) {
            weakSelf.followers = users;
            [[SPSocialDatabase shared] saveUsers:users forRelation:@"followers"];
        }
        dispatch_group_leave(g);
    }];

    dispatch_group_enter(g);
    [[SPSocialAPIClient shared] fetchActivityWithCompletion:^(NSArray<SPSocialUser *> *activity, NSError *error) {
        if (!error && activity) {
            weakSelf.activityFeed = activity;
            [[SPSocialDatabase shared] saveUsers:activity forRelation:@"activity"];
        }
        dispatch_group_leave(g);
    }];

    dispatch_group_notify(g, dispatch_get_main_queue(), ^{
        [weakSelf postStateUpdate];
        if (completion) completion();
    });
}

- (void)refreshConversations:(void (^ _Nullable)(void))completion {
    if (!self.isCloudSessionActive) {
        if (completion) completion();
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchConversationsWithCompletion:^(NSArray<SPSocialConversation *> *conversations, NSInteger totalUnread, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!error && conversations) {
            strongSelf.conversations = conversations;
            strongSelf.totalUnreadCount = totalUnread;
            [[SPSocialDatabase shared] saveConversations:conversations];
            [strongSelf postStateUpdate];
        }
        if (completion) completion();
    }];
}

- (void)recomputeUnreadCount {
    NSInteger sum = 0;
    for (SPSocialConversation *c in self.conversations) {
        sum += MAX(0, c.unreadCount);
    }
    self.totalUnreadCount = sum;
}

- (void)postStateUpdate {
    [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialStateDidUpdateNotification object:self];
}

#pragma mark - Now Playing Reporter

- (void)setNowPlayingVisibility:(NSString *)visibility
                      incognito:(BOOL)incognito
                     completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    NSString *prevVis = self.nowPlayingVisibility ?: @"friends";
    BOOL prevIncog = self.incognitoListening;
    NSString *resolvedVis = visibility.length > 0 ? visibility : @"friends";
    self.nowPlayingVisibility = resolvedVis;
    self.incognitoListening = incognito;
    if (self.meProfile) {
        self.meProfile.nowPlayingVisibility = resolvedVis;
        self.meProfile.incognito = incognito;
        [[SPSocialDatabase shared] saveSelfProfile:self.meProfile];
    }
    [self postStateUpdate];

    SPPlayerService *player = [SPPlayerService shared];
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] reportNowPlayingTrack:player.currentTrack
                                            isPlaying:player.isPlaying
                                           positionMs:(NSInteger)llround(player.currentTime * 1000.0)
                                           visibility:resolvedVis
                                            incognito:@(incognito)
                                           completion:^(NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(error);
            return;
        }
        if (error) {
            strongSelf.nowPlayingVisibility = prevVis;
            strongSelf.incognitoListening = prevIncog;
            if (strongSelf.meProfile) {
                strongSelf.meProfile.nowPlayingVisibility = prevVis;
                strongSelf.meProfile.incognito = prevIncog;
                [[SPSocialDatabase shared] saveSelfProfile:strongSelf.meProfile];
            }
        }
        [strongSelf postStateUpdate];
        if (completion) completion(error);
    }];
}

- (void)setStatusHidden:(BOOL)hidden
             completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    BOOL prevHidden = self.statusHidden;
    self.statusHidden = hidden;
    if (self.meProfile) {
        self.meProfile.statusHidden = hidden;
        [[SPSocialDatabase shared] saveSelfProfile:self.meProfile];
    }
    [self postStateUpdate];

    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] setStatusHidden:hidden completion:^(BOOL statusHidden, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) {
            strongSelf.statusHidden = prevHidden;
            if (strongSelf.meProfile) {
                strongSelf.meProfile.statusHidden = prevHidden;
                [[SPSocialDatabase shared] saveSelfProfile:strongSelf.meProfile];
            }
        } else {
            strongSelf.statusHidden = statusHidden;
            if (strongSelf.meProfile) {
                strongSelf.meProfile.statusHidden = statusHidden;
                [[SPSocialDatabase shared] saveSelfProfile:strongSelf.meProfile];
            }
        }
        [strongSelf postStateUpdate];
        if (completion) completion(error);
    }];
}

#pragma mark - Cloud Library Sync

- (void)syncCloudLibraryOnSessionStart {
    if (!self.isCloudSessionActive) return;
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchCloudLibraryWithCompletion:^(NSDictionary *cloudLib, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.isCloudSessionActive || error) return;
        if (cloudLib) {
            strongSelf.applyingCloudLibraryMerge = YES;
            [[SPLibraryStore shared] mergeCloudLibrarySnapshot:cloudLib];
            strongSelf.applyingCloudLibraryMerge = NO;
        }
        // 将合并后的完整本地音乐库回写云端，保障跨设备一致
        NSDictionary *merged = [[SPLibraryStore shared] exportLibrarySnapshot];
        [[SPSocialAPIClient shared] uploadCloudLibrarySnapshot:merged completion:nil];
    }];
}

- (void)handleLocalLibraryDidUpdate {
    if (!self.isCloudSessionActive || self.applyingCloudLibraryMerge) return;
    [self.libraryUploadDebounceTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.libraryUploadDebounceTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:NO block:^(NSTimer *timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.isCloudSessionActive) return;
        NSDictionary *snap = [[SPLibraryStore shared] exportLibrarySnapshot];
        [[SPSocialAPIClient shared] uploadCloudLibrarySnapshot:snap completion:nil];
    }];
}

- (void)reportCurrentPlaybackIfNeededForce:(BOOL)force {
    if (!self.isCloudSessionActive) return;
    SPPlayerService *player = [SPPlayerService shared];
    SPTrack *track = player.currentTrack;
    BOOL playing = player.isPlaying;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();

    BOOL changed = ![(track.identifier ?: @"") isEqualToString:(self.lastReportedTrackId ?: @"")]
        || (playing != self.lastReportedPlaying);
    if (!force && !changed && (now - self.lastNowPlayingReportTime) < 8.0) {
        return;
    }

    self.lastNowPlayingReportTime = now;
    self.lastReportedTrackId = track.identifier;
    self.lastReportedPlaying = playing;

    [[SPSocialAPIClient shared] reportNowPlayingTrack:track
                                            isPlaying:playing
                                           positionMs:(NSInteger)llround(player.currentTime * 1000.0)
                                           visibility:nil
                                            incognito:nil
                                           completion:nil];
}

- (void)playerDidChangeTrack:(SPPlayerService *)player {
    [self reportCurrentPlaybackIfNeededForce:YES];
    SPSocialRoom *room = self.activeRoom;
    if (room && !self.applyingRemoteRoomState && player.currentTrack != nil) {
        NSString *roomTrackId = room.currentTrack.identifier ?: @"";
        if (![player.currentTrack.identifier isEqualToString:roomTrackId]) {
            BOOL wasDetached = self.roomLocallyDetached;
            self.roomLocallyDetached = YES;
            self.scheduledLeadToken += 1;
            if (!wasDetached) {
                [SPToast showMessage:NSLocalizedString(@"已切歌，房间同步已暂离 · 点底部「同听中」返回", nil)];
            }
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        }
    }
}

- (void)playerDidChangeState:(SPPlayerService *)player {
    [self reportCurrentPlaybackIfNeededForce:NO];
    SPSocialRoom *room = self.activeRoom;
    if (!room) return;

    if (player.state == SPPlaybackStateFailed && room.currentTrack != nil && !self.roomLocallyDetached) {
        self.roomPlaybackWarning = NSLocalizedString(@"这首歌你暂时无法播放（版权受限），已静音等待下一首", nil);
        [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        return;
    }

    if (self.applyingRemoteRoomState || self.handlingRoomTrackFinish || self.roomLocallyDetached || self.syncingOutsideRoomAction) return;
    if (!room.currentTrack || ![player.currentTrack.identifier isEqualToString:room.currentTrack.identifier]) return;

    // 房外（迷你条/播放页/锁屏/拔耳机）触发暂停或播放时，与房间状态有序协调，不再互相打架
    if (player.state == SPPlaybackStatePaused && room.isPlaying) {
        if (self.canControlActiveRoom) {
            [self syncOutsidePlaybackAction:@"pause" positionSeconds:player.currentTime];
        } else {
            self.roomLocallyDetached = YES;
            self.scheduledLeadToken += 1;
            [SPToast showMessage:NSLocalizedString(@"已本地暂停 · 点底部「同听中」可恢复同步", nil)];
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        }
    } else if (player.state == SPPlaybackStatePlaying && !room.isPlaying) {
        if (self.canControlActiveRoom) {
            [self syncOutsidePlaybackAction:@"play" positionSeconds:player.currentTime];
        } else {
            self.roomLocallyDetached = YES;
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        }
    }
}

- (void)player:(SPPlayerService *)player didSeekToTime:(NSTimeInterval)time {
    SPSocialRoom *room = self.activeRoom;
    if (!room || self.applyingRemoteRoomState || self.roomLocallyDetached || self.syncingOutsideRoomAction) return;
    if (!room.currentTrack || ![player.currentTrack.identifier isEqualToString:room.currentTrack.identifier]) return;
    if (!self.canControlActiveRoom) return;
    if (fabs(time - [self expectedActiveRoomPositionSeconds]) > 1.5) {
        [self syncOutsidePlaybackAction:@"seek" positionSeconds:time];
    }
}

- (void)syncOutsidePlaybackAction:(NSString *)action positionSeconds:(NSTimeInterval)seconds {
    SPSocialRoom *room = self.activeRoom;
    if (!room || self.syncingOutsideRoomAction) return;
    self.syncingOutsideRoomAction = YES;
    NSInteger posMs = (NSInteger)llround(MAX(0, seconds) * 1000.0);
    NSString *rid = room.roomId;
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] sendRoomPlayback:rid
                                          action:action
                                           track:room.currentTrack
                                      positionMs:posMs
                                 expectedVersion:room.version
                                      completion:^(SPSocialRoom *updated, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.syncingOutsideRoomAction = NO;
        if (updated && [strongSelf.activeRoom.roomId isEqualToString:rid] && updated.version >= strongSelf.activeRoom.version) {
            strongSelf.activeRoom = updated;
            [strongSelf syncLocalRoomHistoryWithRoom:updated];
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:strongSelf];
        }
    }];
}

- (BOOL)handleRoomTrackDidFinish:(SPTrack *)finishedTrack {
    SPSocialRoom *room = self.activeRoom;
    if (!room || self.roomLocallyDetached || !room.currentTrack) return NO;
    if (![finishedTrack.identifier isEqualToString:room.currentTrack.identifier]) return NO;

    // 防止 SPPlayerService 随后的同步 [updateState:SPPlaybackStatePaused] 触发房外暂停同步或误将听众置为暂离
    self.handlingRoomTrackFinish = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        weakSelf.handlingRoomTrackFinish = NO;
    });

    // 房间歌曲播完：有控播权限时自动切到共享队列下一首，若队列为空则通知服务器置为暂停，杜绝断线重连后莫名重播
    if (self.canControlActiveRoom) {
        SPSocialRoomQueueItem *nextItem = room.queue.firstObject;
        if (nextItem && nextItem.track) {
            NSString *rid = room.roomId;
            NSString *itemId = nextItem.itemId;
            SPTrack *nextTrack = nextItem.track;
            [[SPSocialAPIClient shared] removeQueueItem:itemId fromRoom:rid completion:^(NSArray *q, NSError *e) {}];
            [self roomSwitchToTrack:nextTrack completion:nil];
        } else {
            NSTimeInterval endSec = finishedTrack.duration > 0 ? finishedTrack.duration : [SPPlayerService shared].duration;
            [self syncOutsidePlaybackAction:@"pause" positionSeconds:endSec];
        }
    }
    return YES;
}

#pragma mark - Direct Messages Helpers

- (NSArray<SPSocialMessage *> *)cachedMessagesForConversationId:(NSString *)conversationId {
    return [[SPSocialDatabase shared] loadMessagesForConversationId:conversationId limit:80];
}

- (void)syncMessagesForConversationId:(NSString *)conversationId
                           completion:(void (^ _Nullable)(NSArray<SPSocialMessage *> *, NSError * _Nullable))completion {
    if (!self.isCloudSessionActive || conversationId.length == 0) {
        if (completion) completion(@[], nil);
        return;
    }
    NSString *latestId = [[SPSocialDatabase shared] latestMessageIdForConversationId:conversationId];
    [[SPSocialAPIClient shared] fetchMessagesForConversationId:conversationId
                                                      beforeId:nil
                                                       afterId:latestId
                                                         limit:60
                                                    completion:^(NSArray<SPSocialMessage *> *messages, BOOL hasMore, NSError *error) {
        if (!error && messages.count > 0) {
            [[SPSocialDatabase shared] saveMessages:messages forConversationId:conversationId];
        }
        NSArray<SPSocialMessage *> *merged = [[SPSocialDatabase shared] loadMessagesForConversationId:conversationId limit:100];
        if (completion) completion(merged, error);
    }];
}

- (void)shareTrack:(SPTrack *)track
        toFriendId:(NSString *)friendId
        completion:(void (^ _Nullable)(BOOL, NSError * _Nullable))completion {
    if (!track || friendId.length == 0) {
        if (completion) completion(NO, nil);
        return;
    }
    [[SPSocialAPIClient shared] openConversationWithPeerId:friendId completion:^(SPSocialConversation *conv, NSError *err) {
        if (err || !conv) {
            if (completion) completion(NO, err);
            return;
        }
        [[SPSocialAPIClient shared] sendMessageToConversationId:conv.conversationId
                                                    clientMsgId:NSUUID.UUID.UUIDString
                                                           type:@"track"
                                                           body:[NSString stringWithFormat:NSLocalizedString(@"分享歌曲：%@", nil), track.name ?: @""]
                                                        payload:SPSocialTrackToDictionary(track)
                                                     completion:^(SPSocialMessage *message, NSError *sendErr) {
            if (message && !sendErr) {
                [[SPSocialDatabase shared] saveMessages:@[message] forConversationId:conv.conversationId];
                [self refreshConversations:nil];
            }
            if (completion) completion(sendErr == nil, sendErr);
        }];
    }];
}

- (void)inviteFriendId:(NSString *)friendId
          toActiveRoom:(void (^ _Nullable)(BOOL, NSError * _Nullable))completion {
    SPSocialRoom *room = self.activeRoom;
    if (!room || friendId.length == 0) {
        if (completion) completion(NO, nil);
        return;
    }
    [[SPSocialAPIClient shared] openConversationWithPeerId:friendId completion:^(SPSocialConversation *conv, NSError *err) {
        if (err || !conv) {
            if (completion) completion(NO, err);
            return;
        }
        NSDictionary *payload = @{
            @"roomId": room.roomId ?: @"",
            @"roomName": room.name ?: NSLocalizedString(@"一起听房间", nil),
            @"inviteCode": room.inviteCode ?: @"",
        };
        NSString *body = [NSString stringWithFormat:NSLocalizedString(@"邀请你加入一起听房间「%@」（邀请码：%@）", nil), room.name ?: @"", room.inviteCode ?: @""];
        [[SPSocialAPIClient shared] sendMessageToConversationId:conv.conversationId
                                                    clientMsgId:NSUUID.UUID.UUIDString
                                                           type:@"room_invite"
                                                           body:body
                                                        payload:payload
                                                     completion:^(SPSocialMessage *message, NSError *sendErr) {
            if (message && !sendErr) {
                [[SPSocialDatabase shared] saveMessages:@[message] forConversationId:conv.conversationId];
                [self refreshConversations:nil];
            }
            if (completion) completion(sendErr == nil, sendErr);
        }];
    }];
}

#pragma mark - Listen Together Room Commands & Sync Engine

- (void)createAndJoinRoomNamed:(NSString *)name
                       privacy:(NSString *)privacy
                   controlMode:(NSString *)controlMode
                  initialTrack:(nullable SPTrack *)initialTrack
                    completion:(void (^)(SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] createRoomWithName:name privacy:privacy controlMode:controlMode initialTrack:initialTrack completion:^(SPSocialRoom *room, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (room && !error) {
            [strongSelf adoptActiveRoom:room];
        }
        if (completion) completion(room, error);
    }];
}

- (void)joinRoomWithId:(nullable NSString *)roomId
            inviteCode:(nullable NSString *)inviteCode
            completion:(void (^)(SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] joinRoomWithId:roomId inviteCode:inviteCode completion:^(SPSocialRoom *room, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (room && !error) {
            [strongSelf adoptActiveRoom:room];
        }
        if (completion) completion(room, error);
    }];
}

- (void)adoptActiveRoom:(SPSocialRoom *)room {
    self.activeRoom = room;
    self.handlingRoomTrackFinish = NO;
    self.roomLocallyDetached = NO;
    self.roomSeekGeneration += 1;
    self.roomPlaybackWarning = nil;
    [self.roomMessagesMutable removeAllObjects];
    [self.roomLocalHistoryMutable removeAllObjects];
    [self.roomDetachedByUserId removeAllObjects];
    [self syncLocalRoomHistoryWithRoom:room];
    [self startRoomSyncEngine];
    [self applyRoomPlaybackState:room];

    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchRoomMessages:room.roomId completion:^(NSArray<SPSocialMessage *> *messages, NSError *error) {
        if (!error && messages && [weakSelf.activeRoom.roomId isEqualToString:room.roomId]) {
            [weakSelf.roomMessagesMutable setArray:messages];
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomChatDidReceiveNotification object:weakSelf];
        }
    }];

    [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
    [self postStateUpdate];
}

- (void)leaveActiveRoomWithCompletion:(void (^ _Nullable)(void))completion {
    NSString *rid = self.activeRoom.roomId;
    [self stopRoomSyncEngine];
    self.activeRoom = nil;
    self.handlingRoomTrackFinish = NO;
    self.roomLocallyDetached = NO;
    self.roomSeekGeneration += 1;
    self.roomPlaybackWarning = nil;
    [self.roomMessagesMutable removeAllObjects];
    [self.roomLocalHistoryMutable removeAllObjects];
    [self.roomDetachedByUserId removeAllObjects];
    [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
    [self postStateUpdate];

    if (rid.length == 0) {
        if (completion) completion();
        return;
    }
    [[SPSocialAPIClient shared] leaveRoomWithId:rid completion:^(BOOL closed, NSString *newHostId, NSError *error) {
        if (completion) completion();
    }];
}

- (void)resyncWithActiveRoom {
    if (!self.activeRoom) return;
    self.roomLocallyDetached = NO;
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] fetchRoomWithId:self.activeRoom.roomId completion:^(SPSocialRoom *room, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (room && !error) {
            strongSelf.activeRoom = room;
            [strongSelf syncLocalRoomHistoryWithRoom:room];
            [strongSelf applyRoomPlaybackState:room];
        } else if (strongSelf.activeRoom) {
            [strongSelf applyRoomPlaybackState:strongSelf.activeRoom];
        }
        [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:strongSelf];
    }];
}

- (NSTimeInterval)expectedActiveRoomPositionSeconds {
    SPSocialRoom *room = self.activeRoom;
    if (!room || !room.currentTrack) return 0.0;
    if (!room.isPlaying || room.startedAtServerMs <= 0) {
        return MAX(0.0, room.pausedPositionMs / 1000.0);
    }
    int64_t nowServerMs = [[SPRealtimeClient shared] estimatedServerTimeMs];
    double sec = (double)(nowServerMs - room.startedAtServerMs) / 1000.0;
    return MAX(0.0, sec);
}

- (void)startRoomSyncEngine {
    [self.roomDriftTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.roomDriftTimer = [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf checkRoomPlaybackDrift];
    }];
}

- (void)stopRoomSyncEngine {
    self.scheduledLeadToken += 1;
    [self.roomDriftTimer invalidate];
    self.roomDriftTimer = nil;
}

- (void)applyRoomPlaybackState:(SPSocialRoom *)room {
    if (!room || !room.currentTrack || self.roomLocallyDetached) return;
    self.applyingRemoteRoomState = YES;
    self.roomPlaybackWarning = nil;
    self.scheduledLeadToken += 1;
    NSInteger myToken = self.scheduledLeadToken;

    SPPlayerService *player = [SPPlayerService shared];
    BOOL sameTrack = [player.currentTrack.identifier isEqualToString:room.currentTrack.identifier];
    int64_t nowServerMs = [[SPRealtimeClient shared] estimatedServerTimeMs];
    int64_t leadDelayMs = (room.isPlaying && room.startedAtServerMs > nowServerMs) ? (room.startedAtServerMs - nowServerMs) : 0;

    // 防止已自然播放完毕的过期房间状态在重连时突然起播
    NSTimeInterval expectedSec = [self expectedActiveRoomPositionSeconds];
    BOOL alreadyFinished = (room.isPlaying && room.currentTrack.duration > 1.0 && expectedSec >= room.currentTrack.duration - 0.5);
    BOOL shouldPlay = room.isPlaying && !alreadyFinished;

    if (!sameTrack) {
        if (shouldPlay && leadDelayMs > 120) {
            // 1.5s 预缓冲窗口：先加载曲目，待服务器开始时刻一到立即起播
            [player prepareTracks:@[room.currentTrack] startIndex:0 contextTitle:[NSString stringWithFormat:NSLocalizedString(@"一起听 · %@", nil), room.name]];
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(leadDelayMs * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || strongSelf.scheduledLeadToken != myToken || strongSelf.roomLocallyDetached || !strongSelf.activeRoom.isPlaying) return;
                strongSelf.applyingRemoteRoomState = YES;
                [player play];
                strongSelf.applyingRemoteRoomState = NO;
            });
        } else if (shouldPlay) {
            [player playTracks:@[room.currentTrack] startIndex:0 contextTitle:[NSString stringWithFormat:NSLocalizedString(@"一起听 · %@", nil), room.name]];
            if (expectedSec > 1.0) {
                __weak typeof(self) weakSelf = self;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf || strongSelf.scheduledLeadToken != myToken || strongSelf.roomLocallyDetached || !strongSelf.activeRoom.isPlaying) return;
                    strongSelf.applyingRemoteRoomState = YES;
                    [player seekToTime:[strongSelf expectedActiveRoomPositionSeconds]];
                    strongSelf.applyingRemoteRoomState = NO;
                });
            }
        } else {
            [player prepareTracks:@[room.currentTrack] startIndex:0 contextTitle:[NSString stringWithFormat:NSLocalizedString(@"一起听 · %@", nil), room.name]];
            NSTimeInterval pausedTarget = alreadyFinished ? room.currentTrack.duration : (room.pausedPositionMs / 1000.0);
            if (pausedTarget > 0) {
                [player seekToTime:pausedTarget];
            }
        }
    } else {
        if (shouldPlay) {
            if (!player.isPlaying && player.state != SPPlaybackStateLoading) [player play];
            if (fabs(player.currentTime - expectedSec) > 0.5) {
                [player seekToTime:expectedSec];
            }
        } else {
            if (player.isPlaying || player.state == SPPlaybackStateLoading) [player pause];
            NSTimeInterval pausedSec = alreadyFinished ? room.currentTrack.duration : (room.pausedPositionMs / 1000.0);
            if (fabs(player.currentTime - pausedSec) > 0.5) {
                [player seekToTime:pausedSec];
            }
        }
    }

    self.applyingRemoteRoomState = NO;
}

- (void)checkRoomPlaybackDrift {
    SPSocialRoom *room = self.activeRoom;
    if (!room || !room.currentTrack || !room.isPlaying || self.applyingRemoteRoomState || self.roomLocallyDetached || self.syncingOutsideRoomAction) return;
    SPPlayerService *player = [SPPlayerService shared];
    if (![player.currentTrack.identifier isEqualToString:room.currentTrack.identifier]) return;
    if (player.state != SPPlaybackStatePlaying) return;

    NSTimeInterval expected = [self expectedActiveRoomPositionSeconds];
    if (room.currentTrack.duration > 1.0 && expected >= room.currentTrack.duration - 0.5) return;
    if (fabs(player.currentTime - expected) > 0.65) {
        self.applyingRemoteRoomState = YES;
        [player seekToTime:expected];
        self.applyingRemoteRoomState = NO;
    }
}

- (void)roomSwitchToTrack:(SPTrack *)track completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    if (!self.activeRoom || !track) {
        if (completion) completion(nil);
        return;
    }
    self.roomLocallyDetached = NO;
    self.roomSeekGeneration += 1;
    NSString *rid = self.activeRoom.roomId;
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] sendRoomPlayback:rid
                                          action:@"switch"
                                           track:track
                                      positionMs:0
                                 expectedVersion:self.activeRoom.version
                                      completion:^(SPSocialRoom *room, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && room && [strongSelf.activeRoom.roomId isEqualToString:rid] && room.version >= strongSelf.activeRoom.version) {
            NSInteger prevVersion = strongSelf.activeRoom.version;
            strongSelf.activeRoom = room;
            [strongSelf syncLocalRoomHistoryWithRoom:room];
            if (room.version > prevVersion) {
                [strongSelf applyRoomPlaybackState:room];
                [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:strongSelf];
            }
        }
        if (completion) completion(error);
    }];
}

- (void)roomTogglePlayPause:(void (^ _Nullable)(NSError * _Nullable))completion {
    SPSocialRoom *room = self.activeRoom;
    if (!room) {
        if (completion) completion(nil);
        return;
    }
    self.roomLocallyDetached = NO;
    NSString *rid = room.roomId;
    NSString *action = room.isPlaying ? @"pause" : @"play";
    NSInteger posMs = (NSInteger)llround([self expectedActiveRoomPositionSeconds] * 1000.0);
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] sendRoomPlayback:rid
                                          action:action
                                           track:room.currentTrack
                                      positionMs:posMs
                                 expectedVersion:room.version
                                      completion:^(SPSocialRoom *updated, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && updated && [strongSelf.activeRoom.roomId isEqualToString:rid] && updated.version >= strongSelf.activeRoom.version) {
            NSInteger prevVersion = strongSelf.activeRoom.version;
            strongSelf.activeRoom = updated;
            if (updated.version > prevVersion) {
                [strongSelf applyRoomPlaybackState:updated];
                [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:strongSelf];
            }
        }
        if (completion) completion(error);
    }];
}

- (void)roomSeekToSeconds:(NSTimeInterval)seconds completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    SPSocialRoom *room = self.activeRoom;
    if (!room || !room.currentTrack) {
        if (completion) completion(nil);
        return;
    }
    self.roomLocallyDetached = NO;
    self.roomSeekGeneration += 1;
    NSUInteger seekGen = self.roomSeekGeneration;
    [self sendRoomSeekToSeconds:seconds
                         roomId:room.roomId
                        trackId:room.currentTrack.identifier
                 seekGeneration:seekGen
             allowConflictRetry:YES
                     completion:completion];
}

- (void)sendRoomSeekToSeconds:(NSTimeInterval)seconds
                       roomId:(NSString *)roomId
                      trackId:(NSString *)trackId
               seekGeneration:(NSUInteger)seekGen
           allowConflictRetry:(BOOL)allowConflictRetry
                   completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    SPSocialRoom *room = self.activeRoom;
    if (!room || !room.currentTrack
        || ![room.roomId isEqualToString:roomId]
        || ![room.currentTrack.identifier isEqualToString:trackId]) {
        if (completion) completion(nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] sendRoomPlayback:room.roomId
                                          action:@"seek"
                                           track:room.currentTrack
                                      positionMs:(NSInteger)llround(MAX(0, seconds) * 1000.0)
                                 expectedVersion:room.version
                                      completion:^(SPSocialRoom *updated, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(error);
            return;
        }

        BOOL stillSameRoom = (strongSelf.activeRoom != nil && [strongSelf.activeRoom.roomId isEqualToString:roomId]);
        BOOL isLatestSeek = (strongSelf.roomSeekGeneration == seekGen);
        BOOL canRetryConflict = (allowConflictRetry
                                 && error.code == 409
                                 && isLatestSeek
                                 && stillSameRoom
                                 && strongSelf.canControlActiveRoom);

        if (updated && stillSameRoom && updated.version >= strongSelf.activeRoom.version) {
            NSInteger prevVersion = strongSelf.activeRoom.version;
            strongSelf.activeRoom = updated;
            [strongSelf syncLocalRoomHistoryWithRoom:updated];
            BOOL willRetry = (canRetryConflict && [updated.currentTrack.identifier isEqualToString:trackId]);
            if (updated.version > prevVersion && isLatestSeek && !willRetry) {
                [strongSelf applyRoomPlaybackState:updated];
                [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:strongSelf];
            }
        }

        if (canRetryConflict && [strongSelf.activeRoom.currentTrack.identifier isEqualToString:trackId]) {
            [strongSelf sendRoomSeekToSeconds:seconds
                                       roomId:roomId
                                      trackId:trackId
                               seekGeneration:seekGen
                           allowConflictRetry:NO
                                   completion:completion];
            return;
        }

        if (!isLatestSeek) {
            if (completion) completion(nil);
            return;
        }

        if (completion) completion(error);
    }];
}

- (void)roomAddTrackToQueue:(SPTrack *)track completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    if (!self.activeRoom || !track) return;
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] addTrackToRoomQueue:self.activeRoom.roomId track:track completion:^(NSArray<SPSocialRoomQueueItem *> *queue, NSError *error) {
        if (!error && queue && weakSelf.activeRoom) {
            weakSelf.activeRoom.queue = queue;
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:weakSelf];
        }
        if (completion) completion(error);
    }];
}

- (void)roomSendChatText:(NSString *)text completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    if (!self.activeRoom || text.length == 0) return;
    [[SPSocialAPIClient shared] sendRoomMessage:self.activeRoom.roomId
                                    clientMsgId:NSUUID.UUID.UUIDString
                                           body:text
                                           type:@"text"
                                        payload:nil
                                     completion:^(SPSocialMessage *message, NSError *error) {
        if (completion) completion(error);
    }];
}

#pragma mark - Realtime Event Handling

- (void)handleRealtimeConnectionChange:(NSNotification *)note {
    if ([SPRealtimeClient shared].isConnected) {
        // 断线重连后刷新离线消息与最新房间状态
        [self refreshConversations:nil];
        [self refreshFriendsAndActivity:nil];
        if (self.activeRoom) {
            NSInteger prevVersion = self.activeRoom.version;
            __weak typeof(self) weakSelf = self;
            [[SPSocialAPIClient shared] fetchRoomWithId:self.activeRoom.roomId completion:^(SPSocialRoom *room, NSError *error) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (room && !error) {
                    strongSelf.activeRoom = room;
                    [strongSelf syncLocalRoomHistoryWithRoom:room];
                    // 断线重连仅在未暂离且房间版本推进时同步播放，防止本地暂停/切歌或已完播后突然自播
                    if (!strongSelf.roomLocallyDetached && room.version > prevVersion) {
                        [strongSelf applyRoomPlaybackState:room];
                    }
                    [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:strongSelf];
                }
            }];
        }
    }
    [self postStateUpdate];
}

- (void)handleRealtimeEvent:(NSNotification *)note {
    NSString *event = note.userInfo[@"event"];
    NSDictionary *data = note.userInfo[@"data"];
    if (![event isKindOfClass:NSString.class] || ![data isKindOfClass:NSDictionary.class]) return;

    if ([event isEqualToString:@"presence.update"] || [event isEqualToString:@"nowplaying.update"] || [event isEqualToString:@"social.follow"] || [event isEqualToString:@"social.unfollow"]) {
        if ([event isEqualToString:@"social.follow"]) {
            NSString *nick = [data[@"followerNickname"] isKindOfClass:NSString.class] ? data[@"followerNickname"] : NSLocalizedString(@"新朋友", nil);
            BOOL becameFriends = [data[@"becameFriends"] respondsToSelector:@selector(boolValue)] && [data[@"becameFriends"] boolValue];
            [SPToast showMessage:becameFriends
                ? [NSString stringWithFormat:NSLocalizedString(@"你和 %@ 已互相关注成为好友", nil), nick]
                : [NSString stringWithFormat:NSLocalizedString(@"%@ 关注了你", nil), nick]];
        }
        [self refreshFriendsAndActivity:nil];
        [self refreshProfileAndCounts:nil];
    } else if ([event isEqualToString:@"dm.message"]) {
        SPSocialMessage *msg = [SPSocialMessage fromDictionary:data];
        if (msg && msg.conversationId.length > 0) {
            [[SPSocialDatabase shared] saveMessages:@[msg] forConversationId:msg.conversationId];
            [self refreshConversations:nil];
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialMessageDidReceiveNotification
                                                                object:self
                                                              userInfo:@{@"message": msg}];
        }
    } else if ([event isEqualToString:@"dm.read"]) {
        [self refreshConversations:nil];
        [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialMessageDidReceiveNotification
                                                            object:self
                                                          userInfo:@{@"readReceipt": data}];
    } else if ([event isEqualToString:@"dm.typing"]) {
        [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialTypingDidUpdateNotification
                                                            object:self
                                                          userInfo:data];
    } else if ([event isEqualToString:@"dm.recall"]) {
        NSString *convId = SPSafeSocialIDString(data[@"conversationId"]);
        NSString *msgId = SPSafeSocialIDString(data[@"messageId"]);
        if (convId.length > 0 && msgId.length > 0) {
            [[SPSocialDatabase shared] markMessageRecalledWithId:msgId inConversationId:convId];
        }
        [self refreshConversations:nil];
        [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialMessageDidRecallNotification
                                                            object:self
                                                          userInfo:data];
    } else if ([event isEqualToString:@"room.state"]) {
        NSString *rid = SPSafeSocialIDString(data[@"roomId"]);
        if (self.activeRoom && [self.activeRoom.roomId isEqualToString:rid]) {
            NSInteger newVersion = [data[@"version"] respondsToSelector:@selector(integerValue)] ? [data[@"version"] integerValue] : 0;
            if (newVersion > self.activeRoom.version) {
                self.activeRoom.version = newVersion;
                self.activeRoom.currentTrack = SPSocialTrackFromDictionary([data[@"currentTrack"] isKindOfClass:NSDictionary.class] ? data[@"currentTrack"] : nil);
                self.activeRoom.startedAtServerMs = [data[@"startedAtServerMs"] respondsToSelector:@selector(longLongValue)] ? [data[@"startedAtServerMs"] longLongValue] : 0;
                self.activeRoom.pausedPositionMs = [data[@"pausedPositionMs"] respondsToSelector:@selector(integerValue)] ? [data[@"pausedPositionMs"] integerValue] : 0;
                self.activeRoom.isPlaying = [data[@"isPlaying"] respondsToSelector:@selector(boolValue)] && [data[@"isPlaying"] boolValue];
                if ([data[@"history"] isKindOfClass:NSArray.class]) {
                    NSMutableArray<SPSocialRoomHistoryItem *> *hist = [NSMutableArray array];
                    for (id item in (NSArray *)data[@"history"]) {
                        SPSocialRoomHistoryItem *h = [SPSocialRoomHistoryItem fromDictionary:item];
                        if (h) [hist addObject:h];
                    }
                    self.activeRoom.history = hist;
                }
                [self syncLocalRoomHistoryWithRoom:self.activeRoom];
                if (!self.roomLocallyDetached) {
                    [self applyRoomPlaybackState:self.activeRoom];
                }
                [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
            }
        }
    } else if ([event isEqualToString:@"room.queue"]) {
        NSString *rid = SPSafeSocialIDString(data[@"roomId"]);
        if (self.activeRoom && [self.activeRoom.roomId isEqualToString:rid] && [data[@"queue"] isKindOfClass:NSArray.class]) {
            NSMutableArray<SPSocialRoomQueueItem *> *items = [NSMutableArray array];
            for (id item in (NSArray *)data[@"queue"]) {
                SPSocialRoomQueueItem *q = [SPSocialRoomQueueItem fromDictionary:item];
                if (q) [items addObject:q];
            }
            self.activeRoom.queue = items;
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        }
    } else if ([event isEqualToString:@"room.member"]) {
        NSString *rid = SPSafeSocialIDString(data[@"roomId"]);
        if (self.activeRoom && [self.activeRoom.roomId isEqualToString:rid]) {
            NSArray<SPSocialRoomMember *> *prevMembers = self.activeRoom.members;
            NSString *nextHostId = SPSafeSocialIDString(data[@"hostId"]);
            if (nextHostId.length > 0) {
                self.activeRoom.hostId = nextHostId;
            }
            if ([data[@"members"] isKindOfClass:NSArray.class]) {
                NSMutableArray<SPSocialRoomMember *> *members = [NSMutableArray array];
                for (id item in (NSArray *)data[@"members"]) {
                    SPSocialRoomMember *m = [SPSocialRoomMember fromDictionary:item];
                    if (m) {
                        m.locallyDetached = [self.roomDetachedByUserId[m.userId] boolValue];
                        [members addObject:m];
                    }
                }
                self.activeRoom.members = members;
            }
            NSString *action = [data[@"action"] isKindOfClass:NSString.class] ? data[@"action"] : @"";
            NSString *actorId = SPSafeSocialIDString(data[@"userId"]);
            NSString *actorName = nil;
            for (SPSocialRoomMember *m in self.activeRoom.members) {
                if ([m.userId isEqualToString:actorId]) { actorName = m.nickname ?: m.username; break; }
            }
            if (!actorName) {
                for (SPSocialRoomMember *m in prevMembers) {
                    if ([m.userId isEqualToString:actorId]) { actorName = m.nickname ?: m.username; break; }
                }
            }
            NSString *sysText = nil;
            if ([action isEqualToString:@"joined"] && actorName.length > 0) {
                sysText = [NSString stringWithFormat:NSLocalizedString(@"%@ 加入了房间", nil), actorName];
            } else if ([action isEqualToString:@"left"] && actorName.length > 0) {
                sysText = [NSString stringWithFormat:NSLocalizedString(@"%@ 离开了房间", nil), actorName];
            } else if ([action isEqualToString:@"host_transferred"] && actorName.length > 0) {
                sysText = [NSString stringWithFormat:NSLocalizedString(@"%@ 成为了新房主", nil), actorName];
            }
            if (sysText.length > 0) {
                [self appendLocalRoomSystemMessage:sysText];
            }
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        }
    } else if ([event isEqualToString:@"room.reaction"]) {
        NSString *rid = SPSafeSocialIDString(data[@"roomId"]);
        if (self.activeRoom && [self.activeRoom.roomId isEqualToString:rid]) {
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomReactionDidReceiveNotification
                                                                object:self
                                                              userInfo:data];
        }
    } else if ([event isEqualToString:@"room.sync_status"]) {
        NSString *rid = SPSafeSocialIDString(data[@"roomId"]);
        NSString *uid = SPSafeSocialIDString(data[@"userId"]);
        BOOL detached = [data[@"detached"] respondsToSelector:@selector(boolValue)] && [data[@"detached"] boolValue];
        if (self.activeRoom && [self.activeRoom.roomId isEqualToString:rid] && uid.length > 0) {
            if (!self.roomDetachedByUserId) self.roomDetachedByUserId = [NSMutableDictionary dictionary];
            self.roomDetachedByUserId[uid] = @(detached);
            for (SPSocialRoomMember *m in self.activeRoom.members) {
                if ([m.userId isEqualToString:uid]) {
                    m.locallyDetached = detached;
                    break;
                }
            }
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        }
    } else if ([event isEqualToString:@"room.vote_skip"]) {
        NSString *rid = SPSafeSocialIDString(data[@"roomId"]);
        if (self.activeRoom && [self.activeRoom.roomId isEqualToString:rid]) {
            NSInteger cnt = [data[@"count"] respondsToSelector:@selector(integerValue)] ? [data[@"count"] integerValue] : 1;
            NSInteger req = [data[@"required"] respondsToSelector:@selector(integerValue)] ? [data[@"required"] integerValue] : 1;
            BOOL passed = [data[@"passed"] respondsToSelector:@selector(boolValue)] && [data[@"passed"] boolValue];
            NSString *voter = [data[@"voterNickname"] isKindOfClass:NSString.class] ? data[@"voterNickname"] : NSLocalizedString(@"成员", nil);
            NSString *txt = passed
                ? [NSString stringWithFormat:NSLocalizedString(@"投票切歌已通过（%ld/%ld），正在切换下一首", nil), (long)cnt, (long)req]
                : [NSString stringWithFormat:NSLocalizedString(@"%@ 发起投票切歌（%ld/%ld）", nil), voter, (long)cnt, (long)req];
            [self appendLocalRoomSystemMessage:txt];
        }
    } else if ([event isEqualToString:@"room.chat"]) {
        SPSocialMessage *msg = [SPSocialMessage fromDictionary:data];
        if (msg && self.activeRoom && [self.activeRoom.roomId isEqualToString:msg.roomId]) {
            BOOL exists = NO;
            for (SPSocialMessage *existing in self.roomMessagesMutable) {
                if ([existing.messageId isEqualToString:msg.messageId]) { exists = YES; break; }
            }
            if (!exists) {
                [self.roomMessagesMutable addObject:msg];
                [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomChatDidReceiveNotification
                                                                    object:self
                                                                  userInfo:@{@"message": msg}];
            }
        }
    } else if ([event isEqualToString:@"room.closed"]) {
        NSString *rid = SPSafeSocialIDString(data[@"roomId"]);
        if (self.activeRoom && [self.activeRoom.roomId isEqualToString:rid]) {
            NSString *closedRoomName = self.activeRoom.name ?: NSLocalizedString(@"一起听房间", nil);
            NSArray<SPTrack *> *playedSnapshot = [self activeRoomPlayedTracks];
            [self stopRoomSyncEngine];
            self.activeRoom = nil;
            self.handlingRoomTrackFinish = NO;
            self.roomLocallyDetached = NO;
            self.roomSeekGeneration += 1;
            [self.roomMessagesMutable removeAllObjects];
            [self.roomLocalHistoryMutable removeAllObjects];
            [self.roomDetachedByUserId removeAllObjects];
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidCloseNotification
                                                                object:self
                                                              userInfo:@{@"roomName": closedRoomName, @"tracks": playedSnapshot ?: @[]}];
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:self];
        }
    }
}

#pragma mark - v2 Social Extensions (Room System Log / Reactions / Vote Skip / Host Transfer / APNs)

- (void)setRoomLocallyDetached:(BOOL)roomLocallyDetached {
    BOOL changed = (_roomLocallyDetached != roomLocallyDetached);
    _roomLocallyDetached = roomLocallyDetached;
    if (changed && self.activeRoom) {
        [[SPRealtimeClient shared] sendEvent:@"room.sync_status" data:@{
            @"roomId": self.activeRoom.roomId ?: @"",
            @"detached": @(roomLocallyDetached),
        }];
    }
}

- (void)appendLocalRoomSystemMessage:(NSString *)text {
    if (!self.activeRoom || text.length == 0) return;
    SPSocialMessage *sys = [SPSocialMessage new];
    sys.messageId = [NSString stringWithFormat:@"sys_%@", NSUUID.UUID.UUIDString];
    sys.conversationId = self.activeRoom.conversationId ?: @"";
    sys.roomId = self.activeRoom.roomId;
    sys.senderId = @"0";
    sys.type = @"system";
    sys.body = text;
    [self.roomMessagesMutable addObject:sys];
    [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomChatDidReceiveNotification
                                                        object:self
                                                      userInfo:@{@"message": sys}];
}

- (void)roomSendReactionEmoji:(NSString *)emoji {
    if (!self.activeRoom || emoji.length == 0) return;
    [[SPRealtimeClient shared] sendEvent:@"room.reaction" data:@{
        @"roomId": self.activeRoom.roomId ?: @"",
        @"emoji": emoji,
    }];
}

- (void)roomVoteSkipWithCompletion:(void (^ _Nullable)(NSInteger, NSInteger, BOOL, NSError * _Nullable))completion {
    if (!self.activeRoom) {
        if (completion) completion(0, 1, NO, nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] voteSkipInRoom:self.activeRoom.roomId completion:^(NSInteger count, NSInteger required, BOOL passed, SPSocialRoom *room, NSError *error) {
        if (!error && room) {
            weakSelf.activeRoom = room;
            [weakSelf syncLocalRoomHistoryWithRoom:room];
            if (passed && !weakSelf.roomLocallyDetached) {
                [weakSelf applyRoomPlaybackState:room];
            }
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:weakSelf];
        }
        if (completion) completion(count, required, passed, error);
    }];
}

- (void)roomTransferHostToUserId:(NSString *)targetUserId completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    if (!self.activeRoom || targetUserId.length == 0) {
        if (completion) completion(nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] transferRoomHost:self.activeRoom.roomId toUserId:targetUserId completion:^(SPSocialRoom *room, NSError *error) {
        if (!error && room) {
            weakSelf.activeRoom = room;
            [weakSelf syncLocalRoomHistoryWithRoom:room];
            [[NSNotificationCenter defaultCenter] postNotificationName:SPSocialRoomDidUpdateNotification object:weakSelf];
        }
        if (completion) completion(error);
    }];
}

- (void)registerDevicePushTokenHex:(NSString *)hexToken {
    if (hexToken.length < 16) return;
    self.cachedPushTokenHex = hexToken;
    if (!self.isCloudSessionActive) return;
#ifdef DEBUG
    NSString *env = @"sandbox";
#else
    NSString *env = @"production";
#endif
    [[SPSocialAPIClient shared] registerDevicePushToken:hexToken environment:env completion:nil];
}

@end
