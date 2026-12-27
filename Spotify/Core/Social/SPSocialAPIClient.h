//
//  SPSocialAPIClient.h
//  Spotify
//

#import <Foundation/Foundation.h>
#import "SPSocialModels.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSErrorDomain const SPSocialAPIErrorDomain;
FOUNDATION_EXPORT NSString * const SPSocialDefaultBaseURL;

@interface SPSocialAPIClient : NSObject

+ (instancetype)shared;

@property (class, nonatomic, copy) NSString *baseURLString;
+ (nullable NSString *)resolvedAbsoluteURLString:(nullable NSString *)pathOrURL;
+ (NSString *)inviteURLForRoomCode:(NSString *)code;
+ (NSString *)inviteURLForUsername:(NSString *)username;
+ (BOOL)isLocalDevelopmentBaseURL:(nullable NSString *)urlString;
/// 自动并发探测同一 Wi-Fi / 手机个人热点下正在运行的本地后端（2 秒内锁定可用地址，仅作用于局域网开发地址，不影响云端域名）
+ (void)discoverReachableLocalServerForce:(BOOL)force
                               completion:(nullable void (^)(NSString *_Nullable resolvedBaseURL))completion;
@property (nonatomic, copy, nullable) NSString *accessToken;
@property (nonatomic, copy, nullable) NSString *refreshToken;

/// 当刷新令牌自动更新时回调（用于同步回写 Keychain 会话）
@property (nonatomic, copy, nullable) void (^onTokensRefreshed)(NSString *accessToken, NSString *refreshToken);

/// 使用当前 refreshToken 主动刷新 accessToken（支持并发合并去重）
- (void)refreshAccessTokenWithCompletion:(void (^)(BOOL refreshed))completion;

#pragma mark - Auth & Users
- (void)registerWithUsername:(NSString *)username
                    password:(NSString *)password
                    nickname:(nullable NSString *)nickname
                       email:(nullable NSString *)email
                  completion:(void (^)(NSDictionary *_Nullable json, NSError *_Nullable error))completion;

- (void)registerWithUsername:(NSString *)username
                    password:(NSString *)password
                    nickname:(nullable NSString *)nickname
                       email:(nullable NSString *)email
            securityQuestion:(nullable NSString *)securityQuestion
              securityAnswer:(nullable NSString *)securityAnswer
                  completion:(void (^)(NSDictionary *_Nullable json, NSError *_Nullable error))completion;

- (void)loginWithAccount:(NSString *)account
                password:(NSString *)password
              completion:(void (^)(NSDictionary *_Nullable json, NSError *_Nullable error))completion;

- (void)logoutWithRefreshToken:(nullable NSString *)refreshToken
                    completion:(void (^ _Nullable)(void))completion;

- (void)fetchMeWithCompletion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

- (void)updateProfileNickname:(nullable NSString *)nickname
                          bio:(nullable NSString *)bio
                   completion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

- (void)uploadAvatarImageData:(NSData *)imageData
                     mimeType:(NSString *)mimeType
                   completion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

- (void)deleteAvatarWithCompletion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

- (void)uploadBannerImageData:(NSData *)imageData
                     mimeType:(NSString *)mimeType
                   completion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

- (void)deleteBannerWithCompletion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

- (void)fetchRecoveryOptionsForAccount:(NSString *)account
                            completion:(void (^)(BOOL hasSecurityQuestion, NSString *_Nullable securityQuestion, BOOL hasRecoveryCode, NSError *_Nullable error))completion;

- (void)setSecurityQuestion:(NSString *)question
                     answer:(NSString *)answer
            currentPassword:(NSString *)currentPassword
                 completion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

- (void)resetPasswordWithAccount:(NSString *)account
                    recoveryCode:(NSString *)recoveryCode
                     newPassword:(NSString *)newPassword
                      completion:(void (^)(NSString *_Nullable newRecoveryCode, NSString *_Nullable message, NSError *_Nullable error))completion;

- (void)resetPasswordWithAccount:(NSString *)account
                  securityAnswer:(nullable NSString *)securityAnswer
                    recoveryCode:(nullable NSString *)recoveryCode
                     newPassword:(NSString *)newPassword
                      completion:(void (^)(NSString *_Nullable newRecoveryCode, NSString *_Nullable message, NSError *_Nullable error))completion;

- (void)fetchCloudLibraryWithCompletion:(void (^)(NSDictionary *_Nullable library, NSError *_Nullable error))completion;
- (void)uploadCloudLibrarySnapshot:(NSDictionary *)snapshot
                        completion:(void (^ _Nullable)(NSError *_Nullable error))completion;

- (void)changePasswordFromOldPassword:(NSString *)oldPassword
                          newPassword:(NSString *)newPassword
                           completion:(void (^)(BOOL success, NSError *_Nullable error))completion;

- (void)regenerateRecoveryCodeWithCompletion:(void (^)(NSString *_Nullable recoveryCode, NSError *_Nullable error))completion;

- (void)searchUsersWithQuery:(NSString *)query
                  completion:(void (^)(NSArray<SPSocialUser *> *_Nullable users, NSError *_Nullable error))completion;

- (void)fetchUserProfileWithId:(NSString *)userId
                    completion:(void (^)(SPSocialUser *_Nullable user, NSError *_Nullable error))completion;

#pragma mark - Social (Mutual Follow = Friends)
- (void)followUserId:(NSString *)userId
          completion:(void (^)(BOOL isFollowing, BOOL isFriend, NSString *_Nullable message, NSError *_Nullable error))completion;

- (void)unfollowUserId:(NSString *)userId
            completion:(void (^)(BOOL success, NSError *_Nullable error))completion;

/// 删除双向好友关系但不拉黑对方，后续仍可重新关注
- (void)removeFriendUserId:(NSString *)userId
                completion:(void (^)(BOOL success, NSError *_Nullable error))completion;

- (void)fetchFriendsWithCompletion:(void (^)(NSArray<SPSocialUser *> *_Nullable friends, NSError *_Nullable error))completion;
- (void)fetchFollowingWithCompletion:(void (^)(NSArray<SPSocialUser *> *_Nullable users, NSError *_Nullable error))completion;
- (void)fetchFollowersWithCompletion:(void (^)(NSArray<SPSocialUser *> *_Nullable users, NSError *_Nullable error))completion;
- (void)fetchActivityWithCompletion:(void (^)(NSArray<SPSocialUser *> *_Nullable activity, NSError *_Nullable error))completion;

- (void)blockUserId:(NSString *)userId completion:(void (^)(BOOL success, NSError *_Nullable error))completion;
- (void)unblockUserId:(NSString *)userId completion:(void (^)(BOOL success, NSError *_Nullable error))completion;

#pragma mark - Status & Now Playing
- (void)updateStatusEmoji:(NSString *)emoji
                     text:(NSString *)text
                   isBusy:(BOOL)isBusy
               clearAfter:(NSString *)clearAfter
               completion:(void (^)(SPSocialStatus *_Nullable status, NSError *_Nullable error))completion;

- (void)clearStatusWithCompletion:(void (^)(BOOL success, NSError *_Nullable error))completion;

- (void)setStatusHidden:(BOOL)hidden
             completion:(void (^)(BOOL statusHidden, NSError *_Nullable error))completion;

- (void)reportNowPlayingTrack:(nullable SPTrack *)track
                    isPlaying:(BOOL)isPlaying
                   positionMs:(NSInteger)positionMs
                   visibility:(nullable NSString *)visibility
                    incognito:(nullable NSNumber *)incognito
                   completion:(void (^ _Nullable)(NSError *_Nullable error))completion;

#pragma mark - Direct Messages
- (void)fetchConversationsWithCompletion:(void (^)(NSArray<SPSocialConversation *> *_Nullable conversations, NSInteger totalUnread, NSError *_Nullable error))completion;

- (void)openConversationWithPeerId:(NSString *)peerId
                        completion:(void (^)(SPSocialConversation *_Nullable conversation, NSError *_Nullable error))completion;

- (void)fetchMessagesForConversationId:(NSString *)conversationId
                              beforeId:(nullable NSString *)beforeId
                               afterId:(nullable NSString *)afterId
                                 limit:(NSInteger)limit
                            completion:(void (^)(NSArray<SPSocialMessage *> *_Nullable messages, BOOL hasMore, NSError *_Nullable error))completion;

- (void)sendMessageToConversationId:(NSString *)conversationId
                        clientMsgId:(NSString *)clientMsgId
                               type:(NSString *)type
                               body:(NSString *)body
                            payload:(nullable NSDictionary *)payload
                         completion:(void (^)(SPSocialMessage *_Nullable message, NSError *_Nullable error))completion;

- (void)markConversationRead:(NSString *)conversationId
           lastReadMessageId:(NSString *)lastReadMessageId
                  completion:(void (^ _Nullable)(NSError *_Nullable error))completion;

#pragma mark - Listen Together Rooms
- (void)createRoomWithName:(NSString *)name
                   privacy:(NSString *)privacy
               controlMode:(NSString *)controlMode
              initialTrack:(nullable SPTrack *)initialTrack
                completion:(void (^)(SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

- (void)fetchRoomsWithCompletion:(void (^)(NSArray<SPSocialRoom *> *_Nullable rooms, NSError *_Nullable error))completion;
- (void)fetchRoomWithId:(NSString *)roomId completion:(void (^)(SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

- (void)joinRoomWithId:(nullable NSString *)roomId
            inviteCode:(nullable NSString *)inviteCode
            completion:(void (^)(SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

- (void)leaveRoomWithId:(NSString *)roomId
             completion:(void (^)(BOOL closed, NSString *_Nullable newHostId, NSError *_Nullable error))completion;

- (void)sendRoomPlayback:(NSString *)roomId
                  action:(NSString *)action
                   track:(nullable SPTrack *)track
              positionMs:(NSInteger)positionMs
         expectedVersion:(NSInteger)expectedVersion
              completion:(void (^)(SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

- (void)addTrackToRoomQueue:(NSString *)roomId
                      track:(SPTrack *)track
                 completion:(void (^)(NSArray<SPSocialRoomQueueItem *> *_Nullable queue, NSError *_Nullable error))completion;

- (void)removeQueueItem:(NSString *)itemId
               fromRoom:(NSString *)roomId
             completion:(void (^)(NSArray<SPSocialRoomQueueItem *> *_Nullable queue, NSError *_Nullable error))completion;

- (void)fetchRoomMessages:(NSString *)roomId
               completion:(void (^)(NSArray<SPSocialMessage *> *_Nullable messages, NSError *_Nullable error))completion;

- (void)sendRoomMessage:(NSString *)roomId
            clientMsgId:(NSString *)clientMsgId
                   body:(NSString *)body
                   type:(NSString *)type
                payload:(nullable NSDictionary *)payload
             completion:(void (^)(SPSocialMessage *_Nullable message, NSError *_Nullable error))completion;

#pragma mark - v2 Social Extensions (APNs / Compatibility / Blend / Recall / Room Interactive)
- (void)registerDevicePushToken:(NSString *)hexToken
                    environment:(NSString *)environment
                     completion:(void (^ _Nullable)(NSError *_Nullable error))completion;

- (void)unregisterDevicePushToken:(nullable NSString *)hexToken
                       completion:(void (^ _Nullable)(NSError *_Nullable error))completion;

- (void)fetchCompatibilityWithUserId:(NSString *)userId
                          completion:(void (^)(NSDictionary *_Nullable compatibility, NSError *_Nullable error))completion;

- (void)fetchBlendPlaylistWithUserId:(NSString *)userId
                          completion:(void (^)(NSDictionary *_Nullable blend, NSError *_Nullable error))completion;

- (void)recallDirectMessageId:(NSString *)messageId
                   completion:(void (^)(BOOL recalled, NSError *_Nullable error))completion;

- (void)transferRoomHost:(NSString *)roomId
                toUserId:(NSString *)targetUserId
              completion:(void (^)(SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

- (void)voteSkipInRoom:(NSString *)roomId
            completion:(void (^)(NSInteger count, NSInteger required, BOOL passed, SPSocialRoom *_Nullable room, NSError *_Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
