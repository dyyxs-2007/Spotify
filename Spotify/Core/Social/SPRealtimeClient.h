//
//  SPRealtimeClient.h
//  Spotify
//
//  原生 NSURLSessionWebSocketTask 长连接客户端：
//  自动认证、指数退避断线重连、心跳与 5 次对时中位数计算（供一起听毫秒级同步使用）。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const SPRealtimeEventNotification;
FOUNDATION_EXPORT NSNotificationName const SPRealtimeConnectionStateDidChangeNotification;

@interface SPRealtimeClient : NSObject

+ (instancetype)shared;

@property (nonatomic, assign, readonly, getter=isConnected) BOOL connected;
/// serverTimeMs - localEpochMs（毫秒级时钟偏移中位数）
@property (nonatomic, assign, readonly) double clockOffsetMs;

- (void)connectWithAccessToken:(NSString *)accessToken;
- (void)disconnect;

- (void)sendEvent:(NSString *)event data:(NSDictionary *)data;
- (void)sendTypingForConversationId:(NSString *)conversationId isTyping:(BOOL)isTyping;
/// 当前推算的服务器时间戳（毫秒）
- (int64_t)estimatedServerTimeMs;

@end

NS_ASSUME_NONNULL_END
