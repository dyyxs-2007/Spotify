//
//  SPSocialAPIClient.m
//  Spotify
//

#import "SPSocialAPIClient.h"
#import <TargetConditionals.h>
#import <ifaddrs.h>
#import <arpa/inet.h>

NSErrorDomain const SPSocialAPIErrorDomain = @"com.dyyxs.spotify.social.api";

// 默认直连已上线的 Sealos 北京公网后端（支持 HTTPS + wss:// 实时聊天/一起听 + 网易云中继，无需局域网或电脑开机）
NSString * const SPSocialDefaultBaseURL = @"https://server-pysjgumj.sealosbja.site";
#if !TARGET_OS_SIMULATOR
static NSString * const SPSocialBonjourFallbackBaseURL = @"http://qiuyuwutongyeluoshideMacBook-Air.local:3100";
static NSString * const SPSocialHomeWiFiFallbackBaseURL = @"http://192.168.1.2:3100";
#endif

static NSString * const SPSocialBaseURLDefaultsKey = @"sp_social_base_url_v1";
static NSString * const SPSocialMigratedCloudKey = @"sp_social_migrated_sealos_v1";

@interface SPSocialAPIClient ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSMutableArray<void (^)(BOOL)> *refreshWaiters;
@property (nonatomic, assign) BOOL isRefreshingToken;
@property (nonatomic, copy) NSString *cachedDeviceName;
@end

@implementation SPSocialAPIClient

+ (instancetype)shared {
    static SPSocialAPIClient *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [SPSocialAPIClient new]; });
    return instance;
}

+ (BOOL)isLocalDevelopmentBaseURL:(nullable NSString *)urlString {
    if (urlString.length == 0) return YES;
    NSString *lower = urlString.lowercaseString;
    return [lower containsString:@"127.0.0.1"]
        || [lower containsString:@"localhost"]
        || [lower containsString:@".local"]
        || [lower containsString:@"://192.168."]
        || [lower containsString:@"://172.20.10."]
        || [lower containsString:@"://10."];
}

+ (NSString *)baseURLString {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *saved = [defaults stringForKey:SPSocialBaseURLDefaultsKey];
    if (saved.length == 0) return SPSocialDefaultBaseURL;
    if (![defaults boolForKey:SPSocialMigratedCloudKey] && [self isLocalDevelopmentBaseURL:saved]) {
        [defaults setBool:YES forKey:SPSocialMigratedCloudKey];
        [defaults setObject:SPSocialDefaultBaseURL forKey:SPSocialBaseURLDefaultsKey];
        return SPSocialDefaultBaseURL;
    }
    return saved;
}

+ (void)setBaseURLString:(NSString *)baseURLString {
    NSString *trimmed = [baseURLString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    while ([trimmed hasSuffix:@"/"]) {
        trimmed = [trimmed substringToIndex:trimmed.length - 1];
    }
    if (trimmed.length == 0) {
        trimmed = SPSocialDefaultBaseURL;
    } else if (![trimmed hasPrefix:@"http://"] && ![trimmed hasPrefix:@"https://"]) {
        NSString *lower = trimmed.lowercaseString;
        BOOL isLocal = [lower hasPrefix:@"127.0.0.1"] || [lower hasPrefix:@"localhost"]
                    || [lower hasPrefix:@"192.168."] || [lower hasPrefix:@"10."]
                    || [lower hasPrefix:@"172."] || [lower containsString:@".local"];
        trimmed = [(isLocal ? @"http://" : @"https://") stringByAppendingString:trimmed];
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:YES forKey:SPSocialMigratedCloudKey];
    [defaults setObject:trimmed forKey:SPSocialBaseURLDefaultsKey];
}

+ (NSArray<NSString *> *)localDiscoveryCandidates {
#if TARGET_OS_SIMULATOR
    return @[@"http://127.0.0.1:3100"];
#else
    NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
    NSString *current = [self baseURLString];
    if ([self isLocalDevelopmentBaseURL:current]) {
        [set addObject:current];
    }
    [set addObject:SPSocialBonjourFallbackBaseURL];
    [set addObject:SPSocialHomeWiFiFallbackBaseURL];

    // 检测当前 iPhone 是否开启了个人热点 (bridge100 -> 172.20.10.1 /28)，若是则将热点网段全部 13 个客户端 IP 纳入并发探测
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) == 0 && interfaces != NULL) {
        BOOL hasHotspot = NO;
        for (struct ifaddrs *cur = interfaces; cur != NULL; cur = cur->ifa_next) {
            if (!cur->ifa_addr || cur->ifa_addr->sa_family != AF_INET) continue;
            struct sockaddr_in *addr = (struct sockaddr_in *)cur->ifa_addr;
            char ipBuf[INET_ADDRSTRLEN] = {0};
            if (!inet_ntop(AF_INET, &(addr->sin_addr), ipBuf, sizeof(ipBuf))) continue;
            NSString *ip = [NSString stringWithUTF8String:ipBuf];
            if ([ip hasPrefix:@"172.20.10."]) {
                hasHotspot = YES;
            }
        }
        freeifaddrs(interfaces);
        if (hasHotspot) {
            for (NSInteger host = 2; host <= 14; host++) {
                [set addObject:[NSString stringWithFormat:@"http://172.20.10.%ld:3100", (long)host]];
            }
        }
    }
    return set.array;
#endif
}

+ (void)discoverReachableLocalServerForce:(BOOL)force
                               completion:(nullable void (^)(NSString *_Nullable resolvedBaseURL))completion {
    NSString *current = [self baseURLString];
    if (![self isLocalDevelopmentBaseURL:current]) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(current); });
        return;
    }

    static NSMutableArray<void (^)(NSString *_Nullable)> *sWaiters = nil;
    static BOOL sDiscovering = NO;
    static CFAbsoluteTime sLastVerifiedAt = 0;
    static NSString *sLastVerifiedURL = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sWaiters = [NSMutableArray array]; });

    @synchronized (sWaiters) {
        if (!force && sLastVerifiedURL.length > 0
            && [sLastVerifiedURL isEqualToString:current]
            && (CFAbsoluteTimeGetCurrent() - sLastVerifiedAt) < 120.0) {
            NSString *hit = sLastVerifiedURL;
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(hit); });
            return;
        }
        if (completion) [sWaiters addObject:[completion copy]];
        if (sDiscovering) return;
        sDiscovering = YES;
    }

    NSArray<NSString *> *candidates = [self localDiscoveryCandidates];
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 2.2;
    cfg.timeoutIntervalForResource = 2.6;
    cfg.HTTPMaximumConnectionsPerHost = 2;
    NSURLSession *probeSession = [NSURLSession sessionWithConfiguration:cfg];

    __block BOOL settled = NO;
    __block NSInteger remaining = (NSInteger)candidates.count;
    NSMutableArray<NSURLSessionDataTask *> *tasks = [NSMutableArray arrayWithCapacity:candidates.count];

    void (^finishWithWinner)(NSString *_Nullable) = ^(NSString *_Nullable winner) {
        NSArray<void (^)(NSString *_Nullable)> *callbacks = nil;
        @synchronized (sWaiters) {
            if (settled) return;
            settled = YES;
            sDiscovering = NO;
            if (winner.length > 0) {
                sLastVerifiedURL = winner;
                sLastVerifiedAt = CFAbsoluteTimeGetCurrent();
                [SPSocialAPIClient setBaseURLString:winner];
            }
            callbacks = [sWaiters copy];
            [sWaiters removeAllObjects];
        }
        for (NSURLSessionDataTask *t in tasks) {
            [t cancel];
        }
        [probeSession invalidateAndCancel];
        dispatch_async(dispatch_get_main_queue(), ^{
            for (void (^cb)(NSString *_Nullable) in callbacks) {
                cb(winner);
            }
        });
    };

    if (candidates.count == 0) {
        finishWithWinner(nil);
        return;
    }

    for (NSString *base in candidates) {
        NSURL *url = [NSURL URLWithString:[base stringByAppendingString:@"/health"]];
        if (!url) {
            @synchronized (sWaiters) {
                remaining -= 1;
                if (remaining <= 0 && !settled) finishWithWinner(nil);
            }
            continue;
        }
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        req.timeoutInterval = 2.2;
        NSURLSessionDataTask *t = [probeSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
            BOOL ok = NO;
            if (!error && http.statusCode == 200 && data.length > 0) {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([obj isKindOfClass:NSDictionary.class]
                    && [((NSDictionary *)obj)[@"service"] isEqualToString:@"spotify-social-server"]) {
                    ok = YES;
                }
            }
            if (ok) {
                finishWithWinner(base);
                return;
            }
            BOOL allFailed = NO;
            @synchronized (sWaiters) {
                remaining -= 1;
                if (remaining <= 0 && !settled) allFailed = YES;
            }
            if (allFailed) finishWithWinner(nil);
        }];
        [tasks addObject:t];
        [t resume];
    }
}

+ (nullable NSString *)resolvedAbsoluteURLString:(nullable NSString *)pathOrURL {
    if (pathOrURL.length == 0) return nil;
    if ([pathOrURL hasPrefix:@"http://"] || [pathOrURL hasPrefix:@"https://"]) {
        return pathOrURL;
    }
    NSString *base = [self baseURLString];
    if ([pathOrURL hasPrefix:@"/"]) {
        return [base stringByAppendingString:pathOrURL];
    }
    return [NSString stringWithFormat:@"%@/%@", base, pathOrURL];
}

- (instancetype)init {
    if (self = [super init]) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 10.0;
        cfg.timeoutIntervalForResource = 20.0;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _refreshWaiters = [NSMutableArray array];
        if (NSThread.isMainThread) {
            _cachedDeviceName = UIDevice.currentDevice.name ?: @"iOS";
        } else {
            _cachedDeviceName = @"iOS";
            __weak typeof(self) weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.cachedDeviceName = UIDevice.currentDevice.name ?: @"iOS";
            });
        }
#if !TARGET_OS_SIMULATOR
        // 启动即在后台 2 秒内自动探测热点/局域网下本机 Mac 的真实 IP，杜绝切换 Wi-Fi / 热点后的超时
        [SPSocialAPIClient discoverReachableLocalServerForce:NO completion:nil];
#endif
    }
    return self;
}

- (NSError *)apiError:(NSInteger)code message:(NSString *)message {
    return [NSError errorWithDomain:SPSocialAPIErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message.length > 0 ? message : NSLocalizedString(@"网络请求失败", nil)}];
}

- (void)requestMethod:(NSString *)method
                 path:(NSString *)path
                query:(nullable NSDictionary<NSString *, NSString *> *)queryParams
                 body:(nullable NSDictionary *)body
         requiresAuth:(BOOL)requiresAuth
          allowRetry:(BOOL)allowRetry
           completion:(void (^)(NSDictionary *_Nullable json, NSError *_Nullable error))completion {
    NSString *base = [SPSocialAPIClient baseURLString];
    NSURLComponents *comps = [NSURLComponents componentsWithString:[base stringByAppendingString:path]];
    if (queryParams.count > 0) {
        NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray array];
        for (NSString *key in queryParams) {
            [items addObject:[NSURLQueryItem queryItemWithName:key value:queryParams[key]]];
        }
        comps.queryItems = items;
    }
    NSURL *url = comps.URL;
    if (!url) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, [self apiError:-1 message:NSLocalizedString(@"无效的服务器地址", nil)]); });
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = method;
    if ([SPSocialAPIClient isLocalDevelopmentBaseURL:base]) {
        req.timeoutInterval = 5.0;
    }
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (requiresAuth && self.accessToken.length > 0) {
        [req setValue:[NSString stringWithFormat:@"Bearer %@", self.accessToken] forHTTPHeaderField:@"Authorization"];
    }
    if (body) {
        [req setValue:@"application/json; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    }

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        if (error) {
#if !TARGET_OS_SIMULATOR
            BOOL isConnErr = ([error.domain isEqualToString:NSURLErrorDomain]
                              && (error.code == NSURLErrorTimedOut
                                  || error.code == NSURLErrorCannotFindHost
                                  || error.code == NSURLErrorCannotConnectToHost
                                  || error.code == NSURLErrorNetworkConnectionLost
                                  || error.code == NSURLErrorDNSLookupFailed));
            if (isConnErr && allowRetry && [SPSocialAPIClient isLocalDevelopmentBaseURL:base]) {
                [SPSocialAPIClient discoverReachableLocalServerForce:YES completion:^(NSString *foundBase) {
                    if (foundBase.length > 0 && ![foundBase isEqualToString:base]) {
                        [strongSelf requestMethod:method
                                             path:path
                                            query:queryParams
                                             body:body
                                     requiresAuth:requiresAuth
                                       allowRetry:NO
                                       completion:completion];
                    } else {
                        NSError *friendly = [strongSelf apiError:error.code
                                                         message:[NSString stringWithFormat:NSLocalizedString(@"无法连接本地服务器 (%@)，请确认 Mac 后端已启动且与手机在同一热点/Wi-Fi", nil), base]];
                        if (completion) completion(nil, friendly);
                    }
                }];
                return;
            }
#endif
            NSError *outErr = error;
            if ([error.domain isEqualToString:NSURLErrorDomain]
                && (error.code == NSURLErrorTimedOut
                    || error.code == NSURLErrorCannotFindHost
                    || error.code == NSURLErrorCannotConnectToHost)) {
                outErr = [strongSelf apiError:error.code
                                      message:[NSString stringWithFormat:NSLocalizedString(@"无法连接服务器 (%@)，请确认后端已启动且在同一局域网/热点", nil), base]];
            }
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, outErr); });
            return;
        }
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        NSInteger status = http.statusCode;

        if (status == 401 && requiresAuth && allowRetry && strongSelf.refreshToken.length > 0) {
            [strongSelf refreshAccessTokenWithCompletion:^(BOOL refreshed) {
                if (refreshed) {
                    [strongSelf requestMethod:method path:path query:queryParams body:body requiresAuth:requiresAuth allowRetry:NO completion:completion];
                } else {
                    if (completion) dispatch_async(dispatch_get_main_queue(), ^{
                        completion(nil, [strongSelf apiError:401 message:NSLocalizedString(@"登录态已失效，请重新登录", nil)]);
                    });
                }
            }];
            return;
        }

        NSDictionary *json = nil;
        if (data.length > 0) {
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([obj isKindOfClass:NSDictionary.class]) json = (NSDictionary *)obj;
        }

        if (status >= 200 && status < 300) {
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(json ?: @{}, nil); });
        } else {
            NSString *msg = [json[@"message"] isKindOfClass:NSString.class] ? json[@"message"] : [NSString stringWithFormat:NSLocalizedString(@"请求失败 (%ld)", nil), (long)status];
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(json, [strongSelf apiError:status message:msg]); });
        }
    }];
    [task resume];
}

- (void)refreshAccessTokenWithCompletion:(void (^)(BOOL refreshed))completion {
    BOOL shouldStart = NO;
    @synchronized (self) {
        if (completion) [self.refreshWaiters addObject:[completion copy]];
        if (!self.isRefreshingToken) {
            self.isRefreshingToken = YES;
            shouldStart = YES;
        }
    }
    if (!shouldStart) return;

    NSString *rt = self.refreshToken ?: @"";
    __weak typeof(self) weakSelf = self;
    [self requestMethod:@"POST"
                   path:@"/api/auth/refresh"
                  query:nil
                   body:@{@"refreshToken": rt, @"deviceName": self.cachedDeviceName ?: @"iOS"}
           requiresAuth:NO
            allowRetry:NO
             completion:^(NSDictionary *json, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        BOOL ok = NO;
        NSString *newAccess = [json[@"accessToken"] isKindOfClass:NSString.class] ? json[@"accessToken"] : nil;
        NSString *newRefresh = [json[@"refreshToken"] isKindOfClass:NSString.class] ? json[@"refreshToken"] : nil;
        if (!error && newAccess.length > 0 && newRefresh.length > 0) {
            strongSelf.accessToken = newAccess;
            strongSelf.refreshToken = newRefresh;
            if (strongSelf.onTokensRefreshed) {
                strongSelf.onTokensRefreshed(newAccess, newRefresh);
            }
            ok = YES;
        }
        NSArray<void (^)(BOOL)> *waiters = nil;
        @synchronized (strongSelf) {
            strongSelf.isRefreshingToken = NO;
            waiters = [strongSelf.refreshWaiters copy];
            [strongSelf.refreshWaiters removeAllObjects];
        }
        for (void (^w)(BOOL) in waiters) w(ok);
    }];
}

#pragma mark - Helpers

- (NSArray<SPSocialUser *> *)parseUsers:(id)raw {
    NSMutableArray<SPSocialUser *> *out = [NSMutableArray array];
    if (![raw isKindOfClass:NSArray.class]) return out;
    for (id item in (NSArray *)raw) {
        SPSocialUser *u = [SPSocialUser fromDictionary:item];
        if (u) [out addObject:u];
    }
    return out;
}

- (NSArray<SPSocialMessage *> *)parseMessages:(id)raw {
    NSMutableArray<SPSocialMessage *> *out = [NSMutableArray array];
    if (![raw isKindOfClass:NSArray.class]) return out;
    for (id item in (NSArray *)raw) {
        SPSocialMessage *m = [SPSocialMessage fromDictionary:item];
        if (m) [out addObject:m];
    }
    return out;
}

- (NSArray<SPSocialRoomQueueItem *> *)parseQueue:(id)raw {
    NSMutableArray<SPSocialRoomQueueItem *> *out = [NSMutableArray array];
    if (![raw isKindOfClass:NSArray.class]) return out;
    for (id item in (NSArray *)raw) {
        SPSocialRoomQueueItem *q = [SPSocialRoomQueueItem fromDictionary:item];
        if (q) [out addObject:q];
    }
    return out;
}

#pragma mark - Auth & Users

- (void)registerWithUsername:(NSString *)username
                    password:(NSString *)password
                    nickname:(nullable NSString *)nickname
                       email:(nullable NSString *)email
                  completion:(void (^)(NSDictionary * _Nullable, NSError * _Nullable))completion {
    [self registerWithUsername:username
                      password:password
                      nickname:nickname
                         email:email
              securityQuestion:nil
                securityAnswer:nil
                    completion:completion];
}

- (void)registerWithUsername:(NSString *)username
                    password:(NSString *)password
                    nickname:(nullable NSString *)nickname
                       email:(nullable NSString *)email
            securityQuestion:(nullable NSString *)securityQuestion
              securityAnswer:(nullable NSString *)securityAnswer
                  completion:(void (^)(NSDictionary * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"username"] = username ?: @"";
    body[@"password"] = password ?: @"";
    body[@"deviceName"] = UIDevice.currentDevice.name ?: @"iOS";
    if (nickname.length > 0) body[@"nickname"] = nickname;
    if (email.length > 0) body[@"email"] = email;
    if (securityQuestion.length > 0 && securityAnswer.length > 0) {
        body[@"securityQuestion"] = securityQuestion;
        body[@"securityAnswer"] = securityAnswer;
    }
    [self requestMethod:@"POST" path:@"/api/auth/register" query:nil body:body requiresAuth:NO allowRetry:NO completion:completion];
}

- (void)loginWithAccount:(NSString *)account
                password:(NSString *)password
              completion:(void (^)(NSDictionary * _Nullable, NSError * _Nullable))completion {
    NSDictionary *body = @{
        @"account": account ?: @"",
        @"password": password ?: @"",
        @"deviceName": UIDevice.currentDevice.name ?: @"iOS",
    };
    [self requestMethod:@"POST" path:@"/api/auth/login" query:nil body:body requiresAuth:NO allowRetry:NO completion:completion];
}

- (void)logoutWithRefreshToken:(nullable NSString *)refreshToken completion:(void (^ _Nullable)(void))completion {
    if (refreshToken.length == 0) {
        if (completion) completion();
        return;
    }
    [self requestMethod:@"POST" path:@"/api/auth/logout" query:nil body:@{@"refreshToken": refreshToken} requiresAuth:NO allowRetry:NO completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion();
    }];
}

- (void)fetchMeWithCompletion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/users/me" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

- (void)updateProfileNickname:(nullable NSString *)nickname
                          bio:(nullable NSString *)bio
                   completion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    if (nickname != nil) body[@"nickname"] = nickname;
    if (bio != nil) body[@"bio"] = bio;
    [self requestMethod:@"PATCH" path:@"/api/users/me" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

- (void)uploadAvatarImageData:(NSData *)imageData
                     mimeType:(NSString *)mimeType
                   completion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    NSString *b64 = [imageData base64EncodedStringWithOptions:0];
    NSDictionary *body = @{
        @"imageBase64": b64 ?: @"",
        @"mimeType": mimeType.length > 0 ? mimeType : @"image/jpeg",
    };
    [self requestMethod:@"POST" path:@"/api/users/me/avatar" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

- (void)deleteAvatarWithCompletion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"DELETE" path:@"/api/users/me/avatar" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

- (void)uploadBannerImageData:(NSData *)imageData
                     mimeType:(NSString *)mimeType
                   completion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    NSString *b64 = [imageData base64EncodedStringWithOptions:0];
    NSDictionary *body = @{
        @"imageBase64": b64 ?: @"",
        @"mimeType": mimeType.length > 0 ? mimeType : @"image/jpeg",
    };
    [self requestMethod:@"POST" path:@"/api/users/me/banner" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

- (void)deleteBannerWithCompletion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"DELETE" path:@"/api/users/me/banner" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

- (void)fetchRecoveryOptionsForAccount:(NSString *)account
                            completion:(void (^)(BOOL, NSString * _Nullable, BOOL, NSError * _Nullable))completion {
    [self requestMethod:@"GET"
                   path:@"/api/auth/recovery-options"
                  query:@{@"account": account ?: @""}
                   body:nil
           requiresAuth:NO
             allowRetry:NO
             completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            if (completion) completion(NO, nil, NO, error);
            return;
        }
        BOOL hasQ = [json[@"hasSecurityQuestion"] respondsToSelector:@selector(boolValue)] && [json[@"hasSecurityQuestion"] boolValue];
        NSString *q = [json[@"securityQuestion"] isKindOfClass:NSString.class] ? json[@"securityQuestion"] : nil;
        BOOL hasCode = [json[@"hasRecoveryCode"] respondsToSelector:@selector(boolValue)] && [json[@"hasRecoveryCode"] boolValue];
        if (completion) completion(hasQ, q, hasCode, nil);
    }];
}

- (void)setSecurityQuestion:(NSString *)question
                     answer:(NSString *)answer
            currentPassword:(NSString *)currentPassword
                 completion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    NSDictionary *body = @{
        @"password": currentPassword ?: @"",
        @"securityQuestion": question ?: @"",
        @"securityAnswer": answer ?: @"",
    };
    [self requestMethod:@"PUT" path:@"/api/auth/security-question" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

- (void)resetPasswordWithAccount:(NSString *)account
                    recoveryCode:(NSString *)recoveryCode
                     newPassword:(NSString *)newPassword
                      completion:(void (^)(NSString * _Nullable, NSString * _Nullable, NSError * _Nullable))completion {
    [self resetPasswordWithAccount:account
                    securityAnswer:nil
                      recoveryCode:recoveryCode
                       newPassword:newPassword
                        completion:completion];
}

- (void)resetPasswordWithAccount:(NSString *)account
                  securityAnswer:(nullable NSString *)securityAnswer
                    recoveryCode:(nullable NSString *)recoveryCode
                     newPassword:(NSString *)newPassword
                      completion:(void (^)(NSString * _Nullable, NSString * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"account"] = account ?: @"";
    body[@"newPassword"] = newPassword ?: @"";
    if (securityAnswer.length > 0) body[@"securityAnswer"] = securityAnswer;
    if (recoveryCode.length > 0) body[@"recoveryCode"] = recoveryCode;
    [self requestMethod:@"POST" path:@"/api/auth/reset-password" query:nil body:body requiresAuth:NO allowRetry:NO completion:^(NSDictionary *json, NSError *error) {
        NSString *nextCode = [json[@"recoveryCode"] isKindOfClass:NSString.class] ? json[@"recoveryCode"] : nil;
        NSString *msg = [json[@"message"] isKindOfClass:NSString.class] ? json[@"message"] : nil;
        if (completion) completion(nextCode, msg, error);
    }];
}

- (void)fetchCloudLibraryWithCompletion:(void (^)(NSDictionary * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/users/me/library" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        NSDictionary *lib = [json[@"library"] isKindOfClass:NSDictionary.class] ? json[@"library"] : nil;
        if (completion) completion(error ? nil : lib, error);
    }];
}

- (void)uploadCloudLibrarySnapshot:(NSDictionary *)snapshot
                        completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    if (!snapshot) {
        if (completion) completion(nil);
        return;
    }
    [self requestMethod:@"PUT" path:@"/api/users/me/library" query:nil body:@{@"library": snapshot} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)changePasswordFromOldPassword:(NSString *)oldPassword
                          newPassword:(NSString *)newPassword
                           completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSDictionary *body = @{
        @"oldPassword": oldPassword ?: @"",
        @"newPassword": newPassword ?: @"",
    };
    [self requestMethod:@"POST" path:@"/api/auth/change-password" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error == nil, error);
    }];
}

- (void)regenerateRecoveryCodeWithCompletion:(void (^)(NSString * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"POST" path:@"/api/auth/recovery-code/reset" query:nil body:@{} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        NSString *code = [json[@"recoveryCode"] isKindOfClass:NSString.class] ? json[@"recoveryCode"] : nil;
        if (completion) completion(error ? nil : code, error);
    }];
}

- (void)searchUsersWithQuery:(NSString *)query
                  completion:(void (^)(NSArray<SPSocialUser *> * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/users/search" query:@{@"q": query ?: @""} body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseUsers:json[@"users"]], error);
    }];
}

- (void)fetchUserProfileWithId:(NSString *)userId
                    completion:(void (^)(SPSocialUser * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/users/%@", userId ?: @""];
    [self requestMethod:@"GET" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialUser fromDictionary:json[@"user"]], error);
    }];
}

#pragma mark - Social

- (void)followUserId:(NSString *)userId
          completion:(void (^)(BOOL, BOOL, NSString * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/social/follow/%@", userId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:@{} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        BOOL following = [json[@"isFollowing"] respondsToSelector:@selector(boolValue)] && [json[@"isFollowing"] boolValue];
        BOOL isFriend = [json[@"isFriend"] respondsToSelector:@selector(boolValue)] && [json[@"isFriend"] boolValue];
        NSString *msg = [json[@"message"] isKindOfClass:NSString.class] ? json[@"message"] : nil;
        if (completion) completion(following, isFriend, msg, error);
    }];
}

- (void)unfollowUserId:(NSString *)userId completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/social/follow/%@", userId ?: @""];
    [self requestMethod:@"DELETE" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error == nil, error);
    }];
}

- (void)removeFriendUserId:(NSString *)userId completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/social/friends/%@", userId ?: @""];
    [self requestMethod:@"DELETE" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error == nil, error);
    }];
}

- (void)fetchFriendsWithCompletion:(void (^)(NSArray<SPSocialUser *> * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/social/friends" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseUsers:json[@"friends"]], error);
    }];
}

- (void)fetchFollowingWithCompletion:(void (^)(NSArray<SPSocialUser *> * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/social/following" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseUsers:json[@"users"]], error);
    }];
}

- (void)fetchFollowersWithCompletion:(void (^)(NSArray<SPSocialUser *> * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/social/followers" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseUsers:json[@"users"]], error);
    }];
}

- (void)fetchActivityWithCompletion:(void (^)(NSArray<SPSocialUser *> * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/social/activity" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseUsers:json[@"activity"]], error);
    }];
}

- (void)blockUserId:(NSString *)userId completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/social/block/%@", userId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:@{} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error == nil, error);
    }];
}

- (void)unblockUserId:(NSString *)userId completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/social/block/%@", userId ?: @""];
    [self requestMethod:@"DELETE" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error == nil, error);
    }];
}

#pragma mark - Status & Now Playing

- (void)updateStatusEmoji:(NSString *)emoji
                     text:(NSString *)text
                   isBusy:(BOOL)isBusy
               clearAfter:(NSString *)clearAfter
               completion:(void (^)(SPSocialStatus * _Nullable, NSError * _Nullable))completion {
    NSDictionary *body = @{
        @"emoji": emoji ?: @"",
        @"text": text ?: @"",
        @"isBusy": @(isBusy),
        @"clearAfter": clearAfter.length > 0 ? clearAfter : @"never",
    };
    [self requestMethod:@"PUT" path:@"/api/status" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialStatus fromDictionary:json[@"status"]], error);
    }];
}

- (void)clearStatusWithCompletion:(void (^)(BOOL, NSError * _Nullable))completion {
    [self requestMethod:@"DELETE" path:@"/api/status" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error == nil, error);
    }];
}

- (void)setStatusHidden:(BOOL)hidden completion:(void (^)(BOOL, NSError * _Nullable))completion {
    [self requestMethod:@"PUT" path:@"/api/status/visibility" query:nil body:@{@"hidden": @(hidden)} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        BOOL val = [json[@"statusHidden"] respondsToSelector:@selector(boolValue)] ? [json[@"statusHidden"] boolValue] : hidden;
        if (completion) completion(val, error);
    }];
}

- (void)reportNowPlayingTrack:(nullable SPTrack *)track
                    isPlaying:(BOOL)isPlaying
                   positionMs:(NSInteger)positionMs
                   visibility:(nullable NSString *)visibility
                    incognito:(nullable NSNumber *)incognito
                   completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"track"] = track ? SPSocialTrackToDictionary(track) : NSNull.null;
    body[@"isPlaying"] = @(isPlaying);
    body[@"positionMs"] = @(MAX(0, positionMs));
    if (visibility.length > 0) body[@"visibility"] = visibility;
    if (incognito != nil) body[@"incognito"] = incognito;
    [self requestMethod:@"PUT" path:@"/api/now-playing" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error);
    }];
}

#pragma mark - Direct Messages

- (void)fetchConversationsWithCompletion:(void (^)(NSArray<SPSocialConversation *> * _Nullable, NSInteger, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/dm/conversations" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            if (completion) completion(nil, 0, error);
            return;
        }
        NSMutableArray<SPSocialConversation *> *list = [NSMutableArray array];
        if ([json[@"conversations"] isKindOfClass:NSArray.class]) {
            for (id item in (NSArray *)json[@"conversations"]) {
                SPSocialConversation *c = [SPSocialConversation fromDictionary:item];
                if (c) [list addObject:c];
            }
        }
        NSInteger totalUnread = [json[@"totalUnread"] respondsToSelector:@selector(integerValue)] ? [json[@"totalUnread"] integerValue] : 0;
        if (completion) completion(list, totalUnread, nil);
    }];
}

- (void)openConversationWithPeerId:(NSString *)peerId
                        completion:(void (^)(SPSocialConversation * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"POST" path:@"/api/dm/conversations" query:nil body:@{@"peerId": peerId ?: @""} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialConversation fromDictionary:json[@"conversation"]], error);
    }];
}

- (void)fetchMessagesForConversationId:(NSString *)conversationId
                              beforeId:(nullable NSString *)beforeId
                               afterId:(nullable NSString *)afterId
                                 limit:(NSInteger)limit
                            completion:(void (^)(NSArray<SPSocialMessage *> * _Nullable, BOOL, NSError * _Nullable))completion {
    NSMutableDictionary<NSString *, NSString *> *q = [NSMutableDictionary dictionary];
    q[@"limit"] = [NSString stringWithFormat:@"%ld", (long)MAX(1, limit)];
    if (beforeId.length > 0) q[@"beforeId"] = beforeId;
    if (afterId.length > 0) q[@"afterId"] = afterId;
    NSString *path = [NSString stringWithFormat:@"/api/dm/conversations/%@/messages", conversationId ?: @""];
    [self requestMethod:@"GET" path:path query:q body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        BOOL hasMore = [json[@"hasMore"] respondsToSelector:@selector(boolValue)] && [json[@"hasMore"] boolValue];
        if (completion) completion(error ? nil : [self parseMessages:json[@"messages"]], hasMore, error);
    }];
}

- (void)sendMessageToConversationId:(NSString *)conversationId
                        clientMsgId:(NSString *)clientMsgId
                               type:(NSString *)type
                               body:(NSString *)body
                            payload:(nullable NSDictionary *)payload
                         completion:(void (^)(SPSocialMessage * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *reqBody = [NSMutableDictionary dictionary];
    reqBody[@"clientMsgId"] = clientMsgId.length > 0 ? clientMsgId : NSUUID.UUID.UUIDString;
    reqBody[@"type"] = type.length > 0 ? type : @"text";
    reqBody[@"body"] = body ?: @"";
    if (payload) reqBody[@"payload"] = payload;
    NSString *path = [NSString stringWithFormat:@"/api/dm/conversations/%@/messages", conversationId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:reqBody requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialMessage fromDictionary:json[@"message"]], error);
    }];
}

- (void)markConversationRead:(NSString *)conversationId
           lastReadMessageId:(NSString *)lastReadMessageId
                  completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/dm/conversations/%@/read", conversationId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:@{@"lastReadMessageId": lastReadMessageId ?: @"0"} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error);
    }];
}

#pragma mark - Listen Together Rooms

- (void)createRoomWithName:(NSString *)name
                   privacy:(NSString *)privacy
               controlMode:(NSString *)controlMode
              initialTrack:(nullable SPTrack *)initialTrack
                completion:(void (^)(SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"name"] = name ?: NSLocalizedString(@"一起听房间", nil);
    body[@"privacy"] = privacy.length > 0 ? privacy : @"friends";
    body[@"controlMode"] = controlMode.length > 0 ? controlMode : @"host_only";
    if (initialTrack) body[@"initialTrack"] = SPSocialTrackToDictionary(initialTrack);
    [self requestMethod:@"POST" path:@"/api/rooms" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialRoom fromDictionary:json[@"room"]], error);
    }];
}

- (void)fetchRoomsWithCompletion:(void (^)(NSArray<SPSocialRoom *> * _Nullable, NSError * _Nullable))completion {
    [self requestMethod:@"GET" path:@"/api/rooms" query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSMutableArray<SPSocialRoom *> *rooms = [NSMutableArray array];
        if ([json[@"rooms"] isKindOfClass:NSArray.class]) {
            for (id item in (NSArray *)json[@"rooms"]) {
                SPSocialRoom *r = [SPSocialRoom fromDictionary:item];
                if (r) [rooms addObject:r];
            }
        }
        if (completion) completion(rooms, nil);
    }];
}

- (void)fetchRoomWithId:(NSString *)roomId completion:(void (^)(SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@", roomId ?: @""];
    [self requestMethod:@"GET" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialRoom fromDictionary:json[@"room"]], error);
    }];
}

- (void)joinRoomWithId:(nullable NSString *)roomId
            inviteCode:(nullable NSString *)inviteCode
            completion:(void (^)(SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    if (roomId.length > 0) body[@"roomId"] = roomId;
    if (inviteCode.length > 0) body[@"inviteCode"] = inviteCode;
    [self requestMethod:@"POST" path:@"/api/rooms/join" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialRoom fromDictionary:json[@"room"]], error);
    }];
}

- (void)leaveRoomWithId:(NSString *)roomId
             completion:(void (^)(BOOL, NSString * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/leave", roomId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:@{} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        BOOL closed = [json[@"closed"] respondsToSelector:@selector(boolValue)] && [json[@"closed"] boolValue];
        NSString *newHost = [json[@"newHostId"] isKindOfClass:NSString.class] ? json[@"newHostId"] : nil;
        if (completion) completion(closed, newHost, error);
    }];
}

- (void)sendRoomPlayback:(NSString *)roomId
                  action:(NSString *)action
                   track:(nullable SPTrack *)track
              positionMs:(NSInteger)positionMs
         expectedVersion:(NSInteger)expectedVersion
              completion:(void (^)(SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"action"] = action ?: @"play";
    body[@"positionMs"] = @(MAX(0, positionMs));
    if (track) body[@"track"] = SPSocialTrackToDictionary(track);
    if (expectedVersion > 0) body[@"expectedVersion"] = @(expectedVersion);
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/playback", roomId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        SPSocialRoom *room = [SPSocialRoom fromDictionary:json[@"room"]];
        if (completion) completion(room, error);
    }];
}

- (void)addTrackToRoomQueue:(NSString *)roomId
                      track:(SPTrack *)track
                 completion:(void (^)(NSArray<SPSocialRoomQueueItem *> * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/queue", roomId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:@{@"track": SPSocialTrackToDictionary(track)} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseQueue:json[@"queue"]], error);
    }];
}

- (void)removeQueueItem:(NSString *)itemId
               fromRoom:(NSString *)roomId
             completion:(void (^)(NSArray<SPSocialRoomQueueItem *> * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/queue/%@", roomId ?: @"", itemId ?: @""];
    [self requestMethod:@"DELETE" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseQueue:json[@"queue"]], error);
    }];
}

- (void)fetchRoomMessages:(NSString *)roomId
               completion:(void (^)(NSArray<SPSocialMessage *> * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/messages", roomId ?: @""];
    [self requestMethod:@"GET" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [self parseMessages:json[@"messages"]], error);
    }];
}

- (void)sendRoomMessage:(NSString *)roomId
            clientMsgId:(NSString *)clientMsgId
                   body:(NSString *)body
                   type:(NSString *)type
                payload:(nullable NSDictionary *)payload
             completion:(void (^)(SPSocialMessage * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *reqBody = [NSMutableDictionary dictionary];
    reqBody[@"clientMsgId"] = clientMsgId.length > 0 ? clientMsgId : NSUUID.UUID.UUIDString;
    reqBody[@"type"] = type.length > 0 ? type : @"text";
    reqBody[@"body"] = body ?: @"";
    if (payload) reqBody[@"payload"] = payload;
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/messages", roomId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:reqBody requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error ? nil : [SPSocialMessage fromDictionary:json[@"message"]], error);
    }];
}

#pragma mark - Invite URLs & v2 Social Extensions

+ (NSString *)inviteURLForRoomCode:(NSString *)code {
    NSString *clean = [[code uppercaseString] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    return [NSString stringWithFormat:@"%@/invite/room/%@", [self baseURLString], clean];
}

+ (NSString *)inviteURLForUsername:(NSString *)username {
    NSString *clean = [username stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    return [NSString stringWithFormat:@"%@/invite/user/%@", [self baseURLString], clean];
}

- (void)registerDevicePushToken:(NSString *)hexToken
                    environment:(NSString *)environment
                     completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    if (hexToken.length < 16) {
        if (completion) completion(nil);
        return;
    }
    NSDictionary *body = @{
        @"token": hexToken,
        @"platform": @"ios",
        @"environment": (environment.length > 0 ? environment : @"production"),
    };
    [self requestMethod:@"POST" path:@"/api/devices/token" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)unregisterDevicePushToken:(nullable NSString *)hexToken
                       completion:(void (^ _Nullable)(NSError * _Nullable))completion {
    NSDictionary *body = hexToken.length > 0 ? @{@"token": hexToken} : @{};
    [self requestMethod:@"DELETE" path:@"/api/devices/token" query:nil body:body requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)fetchCompatibilityWithUserId:(NSString *)userId
                          completion:(void (^)(NSDictionary * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/social/users/%@/compatibility", userId ?: @""];
    [self requestMethod:@"GET" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        NSDictionary *compat = [json[@"compatibility"] isKindOfClass:NSDictionary.class] ? json[@"compatibility"] : nil;
        if (completion) completion(error ? nil : compat, error);
    }];
}

- (void)fetchBlendPlaylistWithUserId:(NSString *)userId
                          completion:(void (^)(NSDictionary * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/social/users/%@/blend", userId ?: @""];
    [self requestMethod:@"GET" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        NSDictionary *blend = [json[@"blend"] isKindOfClass:NSDictionary.class] ? json[@"blend"] : nil;
        if (completion) completion(error ? nil : blend, error);
    }];
}

- (void)recallDirectMessageId:(NSString *)messageId
                   completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/dm/messages/%@", messageId ?: @""];
    [self requestMethod:@"DELETE" path:path query:nil body:nil requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        BOOL ok = (error == nil);
        if (completion) completion(ok, error);
    }];
}

- (void)transferRoomHost:(NSString *)roomId
                toUserId:(NSString *)targetUserId
              completion:(void (^)(SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/transfer-host", roomId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:@{@"targetUserId": targetUserId ?: @""} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        SPSocialRoom *room = [SPSocialRoom fromDictionary:json[@"room"]];
        if (completion) completion(room, error);
    }];
}

- (void)voteSkipInRoom:(NSString *)roomId
            completion:(void (^)(NSInteger, NSInteger, BOOL, SPSocialRoom * _Nullable, NSError * _Nullable))completion {
    NSString *path = [NSString stringWithFormat:@"/api/rooms/%@/vote-skip", roomId ?: @""];
    [self requestMethod:@"POST" path:path query:nil body:@{} requiresAuth:YES allowRetry:YES completion:^(NSDictionary *json, NSError *error) {
        NSInteger cnt = [json[@"count"] respondsToSelector:@selector(integerValue)] ? [json[@"count"] integerValue] : 0;
        NSInteger req = [json[@"required"] respondsToSelector:@selector(integerValue)] ? [json[@"required"] integerValue] : 1;
        BOOL passed = [json[@"passed"] respondsToSelector:@selector(boolValue)] && [json[@"passed"] boolValue];
        SPSocialRoom *room = [SPSocialRoom fromDictionary:json[@"room"]];
        if (completion) completion(cnt, req, passed, room, error);
    }];
}

@end
