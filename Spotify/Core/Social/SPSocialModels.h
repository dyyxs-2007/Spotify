//
//  SPSocialModels.h
//  Spotify
//

#import <Foundation/Foundation.h>
#import "SPTrack.h"

NS_ASSUME_NONNULL_BEGIN

@interface SPSocialStatus : NSObject
@property (nonatomic, copy) NSString *emoji;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) BOOL isBusy;
@property (nonatomic, copy, nullable) NSString *expiresAt;
@property (nonatomic, copy, readonly) NSString *displayText;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
- (NSDictionary *)toDictionary;
@end

@interface SPSocialNowPlaying : NSObject
@property (nonatomic, strong) SPTrack *track;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) NSInteger positionMs;
@property (nonatomic, copy, nullable) NSString *updatedAt;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
- (NSDictionary *)toDictionary;
@end

@interface SPSocialUser : NSObject
@property (nonatomic, copy) NSString *userId;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy, nullable) NSString *email;
@property (nonatomic, copy) NSString *nickname;
@property (nonatomic, copy, nullable) NSString *avatarURL;
@property (nonatomic, copy, nullable) NSString *bannerURL;
@property (nonatomic, copy) NSString *bio;
@property (nonatomic, assign) BOOL online;
@property (nonatomic, copy, nullable) NSString *lastSeenAt;
@property (nonatomic, strong, nullable) SPSocialStatus *status;
@property (nonatomic, assign) BOOL statusHidden;
@property (nonatomic, assign) BOOL hasSecurityQuestion;
@property (nonatomic, copy, nullable) NSString *securityQuestion;
@property (nonatomic, strong, nullable) SPSocialNowPlaying *nowPlaying;
@property (nonatomic, copy, nullable) NSString *nowPlayingVisibility;
@property (nonatomic, assign) BOOL incognito;
@property (nonatomic, assign) NSInteger followingCount;
@property (nonatomic, assign) NSInteger followersCount;
@property (nonatomic, assign) NSInteger friendsCount;
@property (nonatomic, assign) NSInteger unreadCount;
@property (nonatomic, assign) BOOL isSelf;
@property (nonatomic, assign) BOOL isFollowing;
@property (nonatomic, assign) BOOL isFollowedBy;
@property (nonatomic, assign) BOOL isFriend;
@property (nonatomic, copy, nullable) NSString *activeRoomId;
@property (nonatomic, copy, nullable) NSString *activeRoomName;
@property (nonatomic, copy, readonly) NSString *avatarInitial;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
- (NSDictionary *)toDictionary;
@end

@interface SPSocialMessage : NSObject
@property (nonatomic, copy) NSString *messageId;
@property (nonatomic, copy) NSString *conversationId;
@property (nonatomic, copy) NSString *senderId;
@property (nonatomic, copy, nullable) NSString *senderUsername;
@property (nonatomic, copy, nullable) NSString *senderNickname;
@property (nonatomic, copy) NSString *clientMsgId;
@property (nonatomic, copy) NSString *type; ///< text | track | room_invite | system | recalled
@property (nonatomic, copy) NSString *body;
@property (nonatomic, copy, nullable) NSDictionary *payload;
@property (nonatomic, assign) BOOL recalled;
@property (nonatomic, copy, nullable) NSString *createdAt;
@property (nonatomic, copy, nullable) NSString *roomId;
@property (nonatomic, strong, readonly, nullable) SPTrack *sharedTrack;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
- (NSDictionary *)toDictionary;
@end

@interface SPSocialConversation : NSObject
@property (nonatomic, copy) NSString *conversationId;
@property (nonatomic, strong, nullable) SPSocialUser *peer;
@property (nonatomic, strong, nullable) SPSocialMessage *lastMessage;
@property (nonatomic, copy, nullable) NSString *lastReadMessageId;
@property (nonatomic, copy, nullable) NSString *peerLastReadMessageId;
@property (nonatomic, assign) NSInteger unreadCount;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, copy, nullable) NSString *updatedAt;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
- (NSDictionary *)toDictionary;
@end

@interface SPSocialRoomMember : NSObject
@property (nonatomic, copy) NSString *userId;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *nickname;
@property (nonatomic, copy, nullable) NSString *avatarURL;
@property (nonatomic, copy) NSString *role; ///< host | member
@property (nonatomic, assign) BOOL online;
@property (nonatomic, assign) BOOL locallyDetached;
@property (nonatomic, copy, readonly) NSString *avatarInitial;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
@end

@interface SPSocialRoomQueueItem : NSObject
@property (nonatomic, copy) NSString *itemId;
@property (nonatomic, assign) NSInteger position;
@property (nonatomic, strong) SPTrack *track;
@property (nonatomic, copy) NSString *addedBy;
@property (nonatomic, copy) NSString *addedByNickname;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
@end

@interface SPSocialRoomHistoryItem : NSObject
@property (nonatomic, copy) NSString *itemId;
@property (nonatomic, strong) SPTrack *track;
@property (nonatomic, copy) NSString *playedBy;
@property (nonatomic, copy) NSString *playedByNickname;
@property (nonatomic, copy, nullable) NSString *playedAt;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
@end

@interface SPSocialRoom : NSObject
@property (nonatomic, copy) NSString *roomId;
@property (nonatomic, copy) NSString *hostId;
@property (nonatomic, copy) NSString *conversationId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *privacy;     ///< public | friends | invite
@property (nonatomic, copy) NSString *controlMode; ///< host_only | everyone
@property (nonatomic, copy) NSString *inviteCode;
@property (nonatomic, strong, nullable) SPTrack *currentTrack;
@property (nonatomic, assign) int64_t startedAtServerMs;
@property (nonatomic, assign) NSInteger pausedPositionMs;
@property (nonatomic, assign) NSInteger computedPositionMs;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) NSInteger version;
@property (nonatomic, assign) BOOL closed;
@property (nonatomic, assign) int64_t serverTimeMs;
@property (nonatomic, copy) NSArray<SPSocialRoomMember *> *members;
@property (nonatomic, copy) NSArray<SPSocialRoomQueueItem *> *queue;
@property (nonatomic, copy) NSArray<SPSocialRoomHistoryItem *> *history;
+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict;
@end

/// 将 SPTrack 转为社交服务端通用 track JSON
FOUNDATION_EXPORT NSDictionary *SPSocialTrackToDictionary(SPTrack *track);
FOUNDATION_EXPORT SPTrack * _Nullable SPSocialTrackFromDictionary(NSDictionary * _Nullable dict);

NS_ASSUME_NONNULL_END
