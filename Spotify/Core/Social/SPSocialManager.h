//
//  SPSocialManager.h
//  Spotify
//
//  全局社交状态中心 + 正在播放自动上报 + 一起听房间实时同步引擎：
//  统一协调 SPSocialAPIClient、SPRealtimeClient、SPSocialDatabase 与 SPPlayerService。
//

#import <Foundation/Foundation.h>
#import "SPSocialModels.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const SPSocialStateDidUpdateNotification;
FOUNDATION_EXPORT NSNotificationName const SPSocialMessageDidReceiveNotification;
FOUNDATION_EXPORT NSNotificationName const SPSocialRoomDidUpdateNotification;
FOUNDATION_EXPORT NSNotificationName const SPSocialRoomDidCloseNotification;
FOUNDATION_EXPORT NSNotificationName const SPSocialRoomChatDidReceiveNotification;
FOUNDATION_EXPORT NSNotificationName const SPSocialTypingDidUpdateNotification;
FOUNDATION_EXPORT NSNotificationName const SPSocialRoomReactionDidReceiveNotification;
FOUNDATION_EXPORT NSNotificationName const SPSocialMessageDidRecallNotification;

@interface SPSocialManager : NSObject

+ (instancetype)shared;

@property (nonatomic, assign, readonly, getter=isCloudSessionActive) BOOL cloudSessionActive;
@property (nonatomic, assign, readonly, getter=isRealtimeConnected) BOOL realtimeConnected;

@property (nonatomic, strong, readonly, nullable) SPSocialUser *meProfile;
@property (nonatomic, copy, readonly) NSArray<SPSocialUser *> *friends;
@property (nonatomic, copy, readonly) NSArray<SPSocialUser *> *following;
@property (nonatomic, copy, readonly) NSArray<SPSocialUser *> *followers;
@property (nonatomic, copy, readonly) NSArray<SPSocialUser *> *activityFeed;
@property (nonatomic, copy, readonly) NSArray<SPSocialConversation *> *conversations;
@property (nonatomic, assign, readonly) NSInteger totalUnreadCount;

@property (nonatomic, copy, readonly) NSString *nowPlayingVisibility; ///< friends | public | private
@property (nonatomic, assign, readonly) BOOL incognitoListening;
@property (nonatomic, assign, readonly) BOOL statusHidden;

#pragma mark - Listen Together Active Room
@property (nonatomic, strong, readonly, nullable) SPSocialRoom *activeRoom;
@property (nonatomic, copy, readonly) NSArray<SPSocialMessage *> *activeRoomMessages;
/// 房间听歌记录（倒序，优先采用服务端持久化历史，兼容离线/旧服务端本地追踪）
@property (nonatomic, copy, readonly) NSArray<SPSocialRoomHistoryItem *> *activeRoomHistory;
/// 本次一起听会话听过的去重歌曲列表（供退出/结束时一键保存为歌单）
@property (nonatomic, copy, readonly) NSArray<SPTrack *> *activeRoomPlayedTracks;
@property (nonatomic, assign, readonly) BOOL isActiveRoomHost;
@property (nonatomic, assign, readonly) BOOL canControlActiveRoom;
/// 用户在房外自行切歌/暂停后暂离房间同步，期间房间推送不会强行打断当前播放
@property (nonatomic, assign, readonly) BOOL roomLocallyDetached;
@property (nonatomic, copy, readonly, nullable) NSString *roomPlaybackWarning;

#pragma mark - Session Sync
- (void)syncWithCurrentAuthUser;
- (void)refreshAllSocialData;
- (void)refreshProfileAndCounts:(void (^ _Nullable)(SPSocialUser *_Nullable me))completion;
- (void)applyUpdatedSelfProfile:(SPSocialUser *)profile;
- (void)refreshFriendsAndActivity:(void (^ _Nullable)(void))completion;
- (void)refreshConversations:(void (^ _Nullable)(void))completion;

#pragma mark - Status & Now Playing Settings
- (void)setNowPlayingVisibility:(NSString *)visibility
                      incognito:(BOOL)incognito
                     completion:(void (^ _Nullable)(NSError *_Nullable error))completion;

- (void)setStatusHidden:(BOOL)hidden
             completion:(void (^ _Nullable)(NSError *_Nullable error))completion;

#pragma mark - Direct Messages Helpers
- (NSArray<SPSocialMessage *> *)cachedMessagesForConversationId:(NSString *)conversationId;
- (void)syncMessagesForConversationId:(NSString *)conversationId
                           completion:(void (^ _Nullable)(NSArray<SPSocialMessage *> *messages, NSError *_Nullable error))completion;
- (void)shareTrack:(SPTrack *)track
        toFriendId:(NSString *)friendId
        completion:(void (^ _Nullable)(BOOL success, NSError *_Nullable error))completion;
- (void)inviteFriendId:(NSString *)friendId
          toActiveRoom:(void (^ _Nullable)(BOOL success, NSError *_Nullable error))completion;

#pragma mark - Listen Together Room Commands
- (void)createAndJoinRoomNamed:(NSString *)name
                       privacy:(NSString *)privacy
                   controlMode:(NSString *)controlMode
                  initialTrack:(nullable SPTrack *)initialTrack
                    completion:(void (^)(SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

- (void)joinRoomWithId:(nullable NSString *)roomId
            inviteCode:(nullable NSString *)inviteCode
            completion:(void (^)(SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

- (void)leaveActiveRoomWithCompletion:(void (^ _Nullable)(void))completion;
/// 从暂离同步状态重新对齐到房间最新播放进度
- (void)resyncWithActiveRoom;

- (void)roomSwitchToTrack:(SPTrack *)track completion:(void (^ _Nullable)(NSError *_Nullable error))completion;
- (void)roomTogglePlayPause:(void (^ _Nullable)(NSError *_Nullable error))completion;
- (void)roomSeekToSeconds:(NSTimeInterval)seconds completion:(void (^ _Nullable)(NSError *_Nullable error))completion;
- (void)roomAddTrackToQueue:(SPTrack *)track completion:(void (^ _Nullable)(NSError *_Nullable error))completion;
- (void)roomSendChatText:(NSString *)text completion:(void (^ _Nullable)(NSError *_Nullable error))completion;
- (void)roomSendReactionEmoji:(NSString *)emoji;
- (void)roomVoteSkipWithCompletion:(void (^ _Nullable)(NSInteger count, NSInteger required, BOOL passed, NSError *_Nullable error))completion;
- (void)roomTransferHostToUserId:(NSString *)targetUserId completion:(void (^ _Nullable)(NSError *_Nullable error))completion;
/// 缓存并上报 APNs 设备推送令牌（登录态有效时自动同步到云端）
- (void)registerDevicePushTokenHex:(NSString *)hexToken;

/// 计算房间当前理论播放位置（秒，基于服务器时钟偏移）
- (NSTimeInterval)expectedActiveRoomPositionSeconds;

@end

NS_ASSUME_NONNULL_END
