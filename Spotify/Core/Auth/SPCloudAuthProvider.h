//
//  SPCloudAuthProvider.h
//  Spotify
//
//  云端社交账号认证通道：连接自建 Node.js + PostgreSQL 后端，
//  返回 JWT accessToken + refreshToken 并由 SPAuthService 写入 Keychain。
//

#import <Foundation/Foundation.h>
#import "SPAuthProvider.h"

NS_ASSUME_NONNULL_BEGIN

@interface SPCloudAuthProvider : NSObject <SPAuthProvider>
/// 读取并清空刚刚注册云端账号时服务器下发的一次性 12 位账户恢复码
+ (nullable NSString *)consumeLastIssuedRecoveryCode;
@end

NS_ASSUME_NONNULL_END
