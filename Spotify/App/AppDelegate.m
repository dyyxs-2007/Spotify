//
//  AppDelegate.m
//  Spotify
//

#import "AppDelegate.h"
#import "SPMusicRepository.h"
#import "SPMockMusicSource.h"
#import "SPNeteaseMusicSource.h"
#import "SPAuthService.h"
#import "SPCloudAuthProvider.h"
#import "SPLocalAuthProvider.h"
#import "SPNeteaseAuthProvider.h"
#import "SPSocialManager.h"

static NSString * const SPMusicSourceTypeDefaultsKey = @"sp_music_source_type_v1";
static NSString * const SPAuthProviderTypeDefaultsKey = @"sp_auth_provider_type_v1";

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    NSString *sourceType = [[NSUserDefaults standardUserDefaults] stringForKey:SPMusicSourceTypeDefaultsKey];
    if ([sourceType isEqualToString:@"mock"]) {
        [SPMusicRepository shared].source = [SPMockMusicSource new];
    } else {
        [SPMusicRepository shared].source = [SPNeteaseMusicSource new];
    }

    NSString *authType = [[NSUserDefaults standardUserDefaults] stringForKey:SPAuthProviderTypeDefaultsKey];
    if ([authType isEqualToString:@"netease"]) {
        [SPAuthService shared].provider = [SPNeteaseAuthProvider new];
    } else {
        // 全量升级为云端社交账号认证（支持好友/私聊/状态/一起听），同时本地 SQLite 自动缓存
        [SPAuthService shared].provider = [SPCloudAuthProvider new];
    }

    // 激活社交实时连接与本地 SQLite 缓存同步
    [[SPSocialManager shared] syncWithCurrentAuthUser];

    // 图片缓存：内存上限 80MB
    SDImageCache.sharedImageCache.config.maxMemoryCost = 80 * 1024 * 1024;
    return YES;
}

- (UISceneConfiguration *)application:(UIApplication *)application
configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                              options:(UISceneConnectionOptions *)options {
    return [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:connectingSceneSession.role];
}

@end
