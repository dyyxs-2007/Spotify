//
//  SPNeteaseSession.m
//  Spotify
//

#import "SPNeteaseSession.h"
#import "SPHTTPClient.h"
#import "SPKeychainStore.h"

NSString * const SPNeteaseDefaultBaseURL = @"https://music.api.yezau.com";

static NSString * const SPNeteaseBaseURLDefaultsKey = @"sp_netease_base_url_v1";
static NSString * const SPNeteaseAnonCookieDefaultsKey = @"sp_netease_anon_cookie_v1";
static NSString * const SPNeteaseAnonTimestampDefaultsKey = @"sp_netease_anon_ts_v1";
static NSString * const SPNeteaseUserCookieKeychainKey = @"sp.netease.user.cookie.v1";
static NSString * const SPNeteaseUserIdKeychainKey = @"sp.netease.user.id.v1";

static const NSTimeInterval SPAnonCookieTTL = 12 * 3600.0;

@interface SPNeteaseSession ()
@property (nonatomic, strong) NSMutableArray<void (^)(NSString *_Nullable)> *pendingWaiters;
@property (nonatomic, assign) BOOL fetchingAnonCookie;
@end

@implementation SPNeteaseSession

@synthesize userCookie = _userCookie;
@synthesize userId = _userId;
@synthesize anonymousCookie = _anonymousCookie;

+ (instancetype)shared {
    static SPNeteaseSession *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [SPNeteaseSession new]; });
    return instance;
}

+ (NSString *)baseURLString {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *saved = [defaults stringForKey:SPNeteaseBaseURLDefaultsKey];
    NSString *lower = saved.lowercaseString;
    BOOL isDeprecated = (lower.length > 0) && (
        [lower containsString:@"msapi.awup.cn"] ||
        [lower containsString:@"127.0.0.1:3000"] ||
        [lower containsString:@"localhost:3000"] ||
        [lower containsString:@"macbook-air.local"] ||
        [lower containsString:@"netease-cloud-music-api-beta-lyart.vercel.app"]
    );
    if (saved.length == 0 || isDeprecated) {
        if (saved.length > 0) {
            [defaults setObject:SPNeteaseDefaultBaseURL forKey:SPNeteaseBaseURLDefaultsKey];
            [defaults removeObjectForKey:SPNeteaseAnonCookieDefaultsKey];
            [defaults removeObjectForKey:SPNeteaseAnonTimestampDefaultsKey];
        }
        return SPNeteaseDefaultBaseURL;
    }
    return saved;
}

+ (void)setBaseURLString:(NSString *)baseURLString {
    NSString *trimmed = [baseURLString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    while ([trimmed hasSuffix:@"/"]) {
        trimmed = [trimmed substringToIndex:trimmed.length - 1];
    }
    if (trimmed.length == 0) {
        trimmed = SPNeteaseDefaultBaseURL;
    } else if (![trimmed hasPrefix:@"http://"] && ![trimmed hasPrefix:@"https://"]) {
        NSString *lower = trimmed.lowercaseString;
        BOOL isLocal = [lower hasPrefix:@"127.0.0.1"] || [lower hasPrefix:@"localhost"]
                    || [lower hasPrefix:@"192.168."] || [lower hasPrefix:@"10."]
                    || [lower hasPrefix:@"172."] || [lower containsString:@".local"];
        trimmed = [(isLocal ? @"http://" : @"https://") stringByAppendingString:trimmed];
    }
    [[NSUserDefaults standardUserDefaults] setObject:trimmed forKey:SPNeteaseBaseURLDefaultsKey];
}

+ (nullable NSString *)compactCookieStringFromRaw:(nullable NSString *)rawCookie {
    if (rawCookie.length == 0) return nil;
    static NSSet<NSString *> *wantedKeys;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        wantedKeys = [NSSet setWithArray:@[@"MUSIC_A", @"MUSIC_U", @"NMTID", @"__csrf"]];
    });

    NSString *normalized = [rawCookie stringByReplacingOccurrencesOfString:@";;" withString:@";"];
    NSArray<NSString *> *parts = [normalized componentsSeparatedByString:@";"];
    NSMutableDictionary<NSString *, NSString *> *kept = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (NSString *part in parts) {
        NSString *trimmed = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (trimmed.length == 0) continue;
        NSRange eq = [trimmed rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0) continue;
        NSString *key = [[trimmed substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *val = [[trimmed substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([wantedKeys containsObject:key] && val.length > 0) {
            if (!kept[key]) [order addObject:key];
            kept[key] = val;
        }
    }
    if (order.count == 0) {
        return rawCookie.length <= 512 ? rawCookie : nil;
    }
    NSMutableArray<NSString *> *pairs = [NSMutableArray arrayWithCapacity:order.count];
    for (NSString *k in order) {
        [pairs addObject:[NSString stringWithFormat:@"%@=%@", k, kept[k]]];
    }
    return [pairs componentsJoinedByString:@"; "];
}

- (instancetype)init {
    if (self = [super init]) {
        _pendingWaiters = [NSMutableArray array];
        NSString *savedUserCookie = [SPKeychainStore stringForKey:SPNeteaseUserCookieKeychainKey];
        _userCookie = [SPNeteaseSession compactCookieStringFromRaw:savedUserCookie];
        _userId = [SPKeychainStore stringForKey:SPNeteaseUserIdKeychainKey];

        NSTimeInterval ts = [[NSUserDefaults standardUserDefaults] doubleForKey:SPNeteaseAnonTimestampDefaultsKey];
        if (ts > 0 && (CFAbsoluteTimeGetCurrent() - ts) < SPAnonCookieTTL) {
            NSString *savedAnon = [[NSUserDefaults standardUserDefaults] stringForKey:SPNeteaseAnonCookieDefaultsKey];
            _anonymousCookie = [SPNeteaseSession compactCookieStringFromRaw:savedAnon];
            if (_anonymousCookie.length > 0 && savedAnon.length > _anonymousCookie.length) {
                [[NSUserDefaults standardUserDefaults] setObject:_anonymousCookie forKey:SPNeteaseAnonCookieDefaultsKey];
            }
        }
    }
    return self;
}

- (NSString *)userCookie {
    @synchronized (self) {
        return _userCookie;
    }
}

- (void)setUserCookie:(NSString *)userCookie {
    NSString *compact = [SPNeteaseSession compactCookieStringFromRaw:userCookie];
    @synchronized (self) {
        _userCookie = [compact copy];
        if (compact.length > 0) {
            [SPKeychainStore setString:compact forKey:SPNeteaseUserCookieKeychainKey];
        } else {
            [SPKeychainStore deleteValueForKey:SPNeteaseUserCookieKeychainKey];
        }
    }
}

- (NSString *)userId {
    @synchronized (self) {
        return _userId;
    }
}

- (void)setUserId:(NSString *)userId {
    @synchronized (self) {
        _userId = [userId copy];
        if (userId.length > 0) {
            [SPKeychainStore setString:userId forKey:SPNeteaseUserIdKeychainKey];
        } else {
            [SPKeychainStore deleteValueForKey:SPNeteaseUserIdKeychainKey];
        }
    }
}

- (NSString *)anonymousCookie {
    @synchronized (self) {
        return _anonymousCookie;
    }
}

- (void)setAnonymousCookie:(NSString *)anonymousCookie {
    NSString *compact = [SPNeteaseSession compactCookieStringFromRaw:anonymousCookie];
    @synchronized (self) {
        _anonymousCookie = [compact copy];
        if (compact.length > 0) {
            [[NSUserDefaults standardUserDefaults] setObject:compact forKey:SPNeteaseAnonCookieDefaultsKey];
            [[NSUserDefaults standardUserDefaults] setDouble:CFAbsoluteTimeGetCurrent() forKey:SPNeteaseAnonTimestampDefaultsKey];
        } else {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:SPNeteaseAnonCookieDefaultsKey];
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:SPNeteaseAnonTimestampDefaultsKey];
        }
    }
}

- (NSString *)activeCookie {
    @synchronized (self) {
        if (_userCookie.length > 0) return _userCookie;
        if (_anonymousCookie.length > 0) return _anonymousCookie;
        return nil;
    }
}

- (void)ensureCookieWithClient:(SPHTTPClient *)client completion:(void (^)(NSString * _Nullable))completion {
    NSString *existing = [self activeCookie];
    if (existing.length > 0) {
        if (completion) completion(existing);
        return;
    }

    BOOL shouldStart = NO;
    @synchronized (self) {
        NSString *doubleCheck = (self.userCookie.length > 0) ? self.userCookie : self.anonymousCookie;
        if (doubleCheck.length > 0) {
            if (completion) completion(doubleCheck);
            return;
        }
        if (completion) [self.pendingWaiters addObject:[completion copy]];
        if (!self.fetchingAnonCookie) {
            self.fetchingAnonCookie = YES;
            shouldStart = YES;
        }
    }

    if (!shouldStart) return;

    __weak typeof(self) weakSelf = self;
    [client GET:@"/register/anonimous" parameters:nil cookie:nil bypassCache:YES completion:^(NSDictionary *json, NSError *error) {
        NSString *rawCookie = [json[@"cookie"] isKindOfClass:NSString.class] ? json[@"cookie"] : nil;
        NSString *cookie = [SPNeteaseSession compactCookieStringFromRaw:rawCookie];
        NSArray<void (^)(NSString *)> *waiters = nil;
        @synchronized (weakSelf) {
            if (cookie.length > 0) {
                weakSelf.anonymousCookie = cookie;
            }
            weakSelf.fetchingAnonCookie = NO;
            waiters = [weakSelf.pendingWaiters copy];
            [weakSelf.pendingWaiters removeAllObjects];
        }
        NSString *resolved = [weakSelf activeCookie] ?: cookie;
        for (void (^block)(NSString *) in waiters) {
            block(resolved);
        }
    }];
}

- (void)refreshAnonymousCookieWithClient:(SPHTTPClient *)client
                              completion:(void (^)(NSString * _Nullable))completion {
    if (self.userCookie.length > 0) {
        if (completion) completion(self.userCookie);
        return;
    }
    self.anonymousCookie = nil;
    [self ensureCookieWithClient:client completion:completion];
}

- (void)clearUserSession {
    self.userCookie = nil;
    self.userId = nil;
}

@end
