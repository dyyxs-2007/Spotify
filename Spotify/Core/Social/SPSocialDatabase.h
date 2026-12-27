//
//  SPSocialDatabase.h
//  Spotify
//
//  客户端本地 SQLite 持久化数据库（按云端账号隔离）：
//  缓存好友/关注/动态列表、个人状态、私聊会话与消息历史，支持秒开与离线查看。
//

#import <Foundation/Foundation.h>
#import "SPSocialModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface SPSocialDatabase : NSObject

+ (instancetype)shared;

/// 切换到指定云端账号的本地数据库文件（传入 nil 关闭当前库）
- (void)switchToUserId:(nullable NSString *)userId;

- (void)saveSelfProfile:(SPSocialUser *)user;
- (nullable SPSocialUser *)loadSelfProfile;

/// relationType: @"friends" | @"following" | @"followers" | @"activity"
- (void)saveUsers:(NSArray<SPSocialUser *> *)users forRelation:(NSString *)relationType;
- (NSArray<SPSocialUser *> *)loadUsersForRelation:(NSString *)relationType;

- (void)saveConversations:(NSArray<SPSocialConversation *> *)conversations;
- (NSArray<SPSocialConversation *> *)loadConversations;

- (void)saveMessages:(NSArray<SPSocialMessage *> *)messages forConversationId:(NSString *)conversationId;
- (void)markMessageRecalledWithId:(NSString *)messageId inConversationId:(NSString *)conversationId;
- (NSArray<SPSocialMessage *> *)loadMessagesForConversationId:(NSString *)conversationId limit:(NSInteger)limit;
- (nullable NSString *)latestMessageIdForConversationId:(NSString *)conversationId;

@end

NS_ASSUME_NONNULL_END
