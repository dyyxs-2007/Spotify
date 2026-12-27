//
//  SPRealtimeClient.m
//  Spotify
//

#import "SPRealtimeClient.h"
#import "SPSocialAPIClient.h"

NSNotificationName const SPRealtimeEventNotification = @"com.dyyxs.spotify.realtime.event";
NSNotificationName const SPRealtimeConnectionStateDidChangeNotification = @"com.dyyxs.spotify.realtime.state";

@interface SPRealtimeClient () <NSURLSessionWebSocketDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong, nullable) NSURLSessionWebSocketTask *socketTask;
@property (nonatomic, copy, nullable) NSString *accessToken;
@property (nonatomic, assign) BOOL shouldReconnect;
@property (nonatomic, assign, getter=isConnected) BOOL connected;
@property (nonatomic, assign) NSInteger reconnectAttempt;
@property (nonatomic, assign) NSUInteger connectGeneration;
@property (nonatomic, assign) BOOL refreshingForAuthError;
@property (nonatomic, strong, nullable) NSTimer *heartbeatTimer;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *clockSamples;
@property (nonatomic, assign) double clockOffsetMs;
@end

@implementation SPRealtimeClient

+ (instancetype)shared {
    static SPRealtimeClient *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [SPRealtimeClient new]; });
    return instance;
}

- (instancetype)init {
    if (self = [super init]) {
        _session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]
                                                 delegate:self
                                            delegateQueue:NSOperationQueue.mainQueue];
        _clockSamples = [NSMutableArray array];
    }
    return self;
}

- (int64_t)localEpochMs {
    return (int64_t)llround([[NSDate date] timeIntervalSince1970] * 1000.0);
}

- (int64_t)estimatedServerTimeMs {
    return [self localEpochMs] + (int64_t)llround(self.clockOffsetMs);
}

- (void)connectWithAccessToken:(NSString *)accessToken {
    if (accessToken.length == 0) return;
    self.connectGeneration += 1;
    self.refreshingForAuthError = NO;
    self.accessToken = accessToken;
    self.shouldReconnect = YES;
    self.reconnectAttempt = 0;
    [self openSocket];
}

- (void)disconnect {
    self.connectGeneration += 1;
    self.refreshingForAuthError = NO;
    self.shouldReconnect = NO;
    self.accessToken = nil;
    [self.heartbeatTimer invalidate];
    self.heartbeatTimer = nil;
    if (self.socketTask) {
        [self.socketTask cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
        self.socketTask = nil;
    }
    if (self.connected) {
        self.connected = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:SPRealtimeConnectionStateDidChangeNotification object:self];
    }
}

- (void)openSocket {
    if (self.accessToken.length == 0 || !self.shouldReconnect) return;
    if (self.socketTask) {
        [self.socketTask cancelWithCloseCode:NSURLSessionWebSocketCloseCodeGoingAway reason:nil];
        self.socketTask = nil;
    }

    NSString *httpBase = [SPSocialAPIClient baseURLString];
    NSString *wsBase = httpBase;
    if ([wsBase hasPrefix:@"https://"]) {
        wsBase = [@"wss://" stringByAppendingString:[wsBase substringFromIndex:8]];
    } else if ([wsBase hasPrefix:@"http://"]) {
        wsBase = [@"ws://" stringByAppendingString:[wsBase substringFromIndex:7]];
    }
    NSString *encodedToken = [self.accessToken stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/ws?token=%@", wsBase, encodedToken]];
    if (!url) return;

    self.socketTask = [self.session webSocketTaskWithURL:url];
    [self.socketTask resume];
    [self listenForNextMessage];
}

- (void)listenForNextMessage {
    __weak typeof(self) weakSelf = self;
    NSURLSessionWebSocketTask *currentTask = self.socketTask;
    [currentTask receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.socketTask != currentTask) return;
        if (error) {
            [strongSelf handleDisconnect];
            return;
        }
        if (message.type == NSURLSessionWebSocketMessageTypeString && message.string.length > 0) {
            [strongSelf handleRawMessage:message.string];
        }
        [strongSelf listenForNextMessage];
    }];
}

- (void)handleRawMessage:(NSString *)text {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    id obj = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![obj isKindOfClass:NSDictionary.class]) return;
    NSDictionary *dict = (NSDictionary *)obj;
    NSString *event = [dict[@"event"] isKindOfClass:NSString.class] ? dict[@"event"] : nil;
    NSDictionary *payload = [dict[@"data"] isKindOfClass:NSDictionary.class] ? dict[@"data"] : @{};
    if (event.length == 0) return;

    if ([event isEqualToString:@"auth.ok"]) {
        self.connected = YES;
        self.reconnectAttempt = 0;
        self.refreshingForAuthError = NO;
        [self startClockSyncBurst];
        [self startHeartbeat];
        [[NSNotificationCenter defaultCenter] postNotificationName:SPRealtimeConnectionStateDidChangeNotification object:self];
    } else if ([event isEqualToString:@"auth.error"]) {
        [self refreshTokenAndReconnect];
        return;
    } else if ([event isEqualToString:@"pong"]) {
        int64_t t1 = [self localEpochMs];
        int64_t t0 = [payload[@"clientTimeMs"] respondsToSelector:@selector(longLongValue)] ? [payload[@"clientTimeMs"] longLongValue] : 0;
        int64_t serverMs = [payload[@"serverTimeMs"] respondsToSelector:@selector(longLongValue)] ? [payload[@"serverTimeMs"] longLongValue] : 0;
        if (t0 > 0 && serverMs > 0 && t1 >= t0) {
            double midpoint = (t0 + t1) / 2.0;
            double offset = (double)serverMs - midpoint;
            [self recordClockSample:offset];
        }
        return;
    }

    [[NSNotificationCenter defaultCenter] postNotificationName:SPRealtimeEventNotification
                                                        object:self
                                                      userInfo:@{@"event": event, @"data": payload}];
}

- (void)recordClockSample:(double)offset {
    [self.clockSamples addObject:@(offset)];
    while (self.clockSamples.count > 7) {
        [self.clockSamples removeObjectAtIndex:0];
    }
    NSArray<NSNumber *> *sorted = [self.clockSamples sortedArrayUsingSelector:@selector(compare:)];
    self.clockOffsetMs = sorted[sorted.count / 2].doubleValue;
}

- (void)startClockSyncBurst {
    [self.clockSamples removeAllObjects];
    for (NSInteger i = 0; i < 5; i++) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakSelf.connected) {
                [weakSelf sendPing];
            }
        });
    }
}

- (void)startHeartbeat {
    [self.heartbeatTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.heartbeatTimer = [NSTimer scheduledTimerWithTimeInterval:20.0 repeats:YES block:^(NSTimer *timer) {
        if (weakSelf.connected) {
            [weakSelf sendPing];
        }
    }];
}

- (void)sendPing {
    [self sendEvent:@"ping" data:@{@"clientTimeMs": @([self localEpochMs])}];
}

- (void)sendEvent:(NSString *)event data:(NSDictionary *)data {
    if (!self.socketTask || event.length == 0) return;
    NSDictionary *envelope = @{@"event": event, @"data": data ?: @{}};
    NSData *json = [NSJSONSerialization dataWithJSONObject:envelope options:0 error:nil];
    if (!json) return;
    NSString *str = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    [self.socketTask sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:str] completionHandler:^(NSError *error) {
        // Handled by receive error / reconnect loop
    }];
}

- (void)sendTypingForConversationId:(NSString *)conversationId isTyping:(BOOL)isTyping {
    if (!self.connected || conversationId.length == 0) return;
    [self sendEvent:@"dm.typing" data:@{@"conversationId": conversationId, @"isTyping": @(isTyping)}];
}

- (void)refreshTokenAndReconnect {
    [self.heartbeatTimer invalidate];
    self.heartbeatTimer = nil;
    if (self.socketTask) {
        [self.socketTask cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
        self.socketTask = nil;
    }
    if (self.connected) {
        self.connected = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:SPRealtimeConnectionStateDidChangeNotification object:self];
    }
    if (!self.shouldReconnect || self.refreshingForAuthError) return;
    if ([SPSocialAPIClient shared].refreshToken.length == 0) {
        self.shouldReconnect = NO;
        return;
    }
    self.refreshingForAuthError = YES;
    NSUInteger gen = self.connectGeneration;
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] refreshAccessTokenWithCompletion:^(BOOL refreshed) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.refreshingForAuthError = NO;
            if (!strongSelf.shouldReconnect || strongSelf.connectGeneration != gen) return;
            NSString *freshAccess = [SPSocialAPIClient shared].accessToken;
            if (refreshed && freshAccess.length > 0) {
                strongSelf.accessToken = freshAccess;
                strongSelf.reconnectAttempt = 0;
                [strongSelf openSocket];
            } else {
                strongSelf.shouldReconnect = NO;
            }
        });
    }];
}

- (void)handleDisconnect {
    [self.heartbeatTimer invalidate];
    self.heartbeatTimer = nil;
    self.socketTask = nil;
    if (self.connected) {
        self.connected = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:SPRealtimeConnectionStateDidChangeNotification object:self];
    }
    if (!self.shouldReconnect || self.accessToken.length == 0 || self.refreshingForAuthError) return;

    NSTimeInterval delay = MIN(30.0, pow(2.0, MIN(self.reconnectAttempt, 5)));
    self.reconnectAttempt += 1;
    NSUInteger gen = self.connectGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.connectGeneration != gen || !strongSelf.shouldReconnect) return;
        [strongSelf openSocket];
    });
}

#pragma mark - NSURLSessionWebSocketDelegate

- (void)URLSession:(NSURLSession *)session
      webSocketTask:(NSURLSessionWebSocketTask *)webSocketTask
didCloseWithCode:(NSURLSessionWebSocketCloseCode)closeCode
             reason:(NSData *)reason {
    if (webSocketTask == self.socketTask) {
        if ((NSInteger)closeCode == 4001) {
            [self refreshTokenAndReconnect];
        } else {
            [self handleDisconnect];
        }
    }
}

@end
