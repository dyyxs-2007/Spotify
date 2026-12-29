//
//  SPCloudAuthProvider.m
//  Spotify
//

#import "SPCloudAuthProvider.h"
#import "SPSocialAPIClient.h"

static NSErrorDomain const SPCloudAuthErrorDomain = @"com.dyyxs.spotify.auth.cloud";
static NSString *SPLastIssuedRecoveryCode = nil;
static NSString *SPPendingSecurityQuestion = nil;
static NSString *SPPendingSecurityAnswer = nil;

@implementation SPCloudAuthProvider

+ (void)setPendingSecurityQuestion:(nullable NSString *)question answer:(nullable NSString *)answer {
    SPPendingSecurityQuestion = [question copy];
    SPPendingSecurityAnswer = [answer copy];
}

+ (nullable NSString *)consumeLastIssuedRecoveryCode {
    NSString *code = SPLastIssuedRecoveryCode;
    SPLastIssuedRecoveryCode = nil;
    return code;
}

- (NSString *)providerName {
    NSURL *u = [NSURL URLWithString:[SPSocialAPIClient baseURLString]];
    NSString *host = u.host.length > 0 ? (u.port ? [NSString stringWithFormat:@"%@:%@", u.host, u.port] : u.host) : NSLocalizedString(@"云端服务", nil);
    return [NSString stringWithFormat:NSLocalizedString(@"云端社交账号 (%@)", nil), host];
}

- (NSError *)errorWithMessage:(NSString *)message code:(NSInteger)code {
    return [NSError errorWithDomain:SPCloudAuthErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: NSLocalizedString(@"认证请求失败", nil)}];
}

- (SPUser *)userFromAuthJSON:(NSDictionary *)json {
    NSDictionary *uDict = [json[@"user"] isKindOfClass:NSDictionary.class] ? json[@"user"] : @{};
    SPUser *user = [SPUser new];
    id rawId = uDict[@"id"];
    user.userId = [rawId isKindOfClass:NSString.class] ? rawId : ([rawId isKindOfClass:NSNumber.class] ? [rawId stringValue] : @"");
    user.account = [uDict[@"username"] isKindOfClass:NSString.class] ? uDict[@"username"] : @"";
    user.nickname = [uDict[@"nickname"] isKindOfClass:NSString.class] ? uDict[@"nickname"] : user.account;
    user.planName = @"Spotify Cloud";
    user.accessToken = [json[@"accessToken"] isKindOfClass:NSString.class] ? json[@"accessToken"] : nil;
    user.refreshToken = [json[@"refreshToken"] isKindOfClass:NSString.class] ? json[@"refreshToken"] : nil;
    user.createdAt = [[NSDate date] timeIntervalSince1970];
    return user;
}

- (void)sendVerificationCodeToAccount:(NSString *)account
                              purpose:(SPAuthCodePurpose)purpose
                           completion:(void (^)(BOOL, NSString * _Nullable, NSError * _Nullable))completion {
    // 云端用户名+密码注册免短信验证码
    if (completion) completion(YES, @"000000", nil);
}

- (void)registerWithAccount:(NSString *)account
                   password:(NSString *)password
           verificationCode:(NSString *)code
                   nickname:(nullable NSString *)nickname
                 completion:(void (^)(SPUser * _Nullable, NSError * _Nullable))completion {
    NSString *trimmed = [account stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length < 3) {
        if (completion) completion(nil, [self errorWithMessage:NSLocalizedString(@"用户名至少 3 个字符（字母/数字/下划线）", nil) code:-201]);
        return;
    }
    if (password.length < 6) {
        if (completion) completion(nil, [self errorWithMessage:NSLocalizedString(@"密码至少需要 6 位", nil) code:-202]);
        return;
    }

    NSString *username = trimmed;
    NSString *email = nil;
    if ([trimmed containsString:@"@"]) {
        email = trimmed;
        NSString *prefix = [trimmed componentsSeparatedByString:@"@"].firstObject ?: @"user";
        NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
        [allowed addCharactersInString:@"_.-"];
        NSString *cleaned = [[prefix componentsSeparatedByCharactersInSet:[allowed invertedSet]] componentsJoinedByString:@"_"];
        username = cleaned.length >= 3 ? cleaned : [NSString stringWithFormat:@"u_%@", cleaned];
    }

    NSString *secQ = SPPendingSecurityQuestion;
    NSString *secA = SPPendingSecurityAnswer;
    SPPendingSecurityQuestion = nil;
    SPPendingSecurityAnswer = nil;

    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] registerWithUsername:username
                                            password:password
                                            nickname:nickname
                                               email:email
                                    securityQuestion:secQ
                                      securityAnswer:secA
                                          completion:^(NSDictionary *json, NSError *error) {
        if (error || !json) {
            if (completion) completion(nil, error ?: [weakSelf errorWithMessage:NSLocalizedString(@"注册失败", nil) code:-203]);
            return;
        }
        if ([json[@"recoveryCode"] isKindOfClass:NSString.class]) {
            SPLastIssuedRecoveryCode = [json[@"recoveryCode"] copy];
        }
        SPUser *user = [weakSelf userFromAuthJSON:json];
        if (completion) completion(user, nil);
    }];
}

- (void)loginWithAccount:(NSString *)account
                password:(NSString *)password
              completion:(void (^)(SPUser * _Nullable, NSError * _Nullable))completion {
    NSString *trimmed = [account stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0 || password.length == 0) {
        if (completion) completion(nil, [self errorWithMessage:NSLocalizedString(@"请输入用户名/邮箱与密码", nil) code:-204]);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPSocialAPIClient shared] loginWithAccount:trimmed password:password completion:^(NSDictionary *json, NSError *error) {
        if (error || !json) {
            if (completion) completion(nil, error ?: [weakSelf errorWithMessage:NSLocalizedString(@"登录失败", nil) code:-205]);
            return;
        }
        if ([json[@"recoveryCode"] isKindOfClass:NSString.class]) {
            SPLastIssuedRecoveryCode = [json[@"recoveryCode"] copy];
        }
        SPUser *user = [weakSelf userFromAuthJSON:json];
        if (completion) completion(user, nil);
    }];
}

- (void)loginWithAccount:(NSString *)account
        verificationCode:(NSString *)code
              completion:(void (^)(SPUser * _Nullable, NSError * _Nullable))completion {
    if (completion) completion(nil, [self errorWithMessage:NSLocalizedString(@"云端账号请使用用户名与密码登录", nil) code:-206]);
}

@end
