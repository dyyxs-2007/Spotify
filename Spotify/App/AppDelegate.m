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
#import "SPRootViewController.h"
#import "SPConversationsViewController.h"
#import "SPChatViewController.h"
#import "SPRoomsLobbyViewController.h"
#import "SPListenRoomViewController.h"
#import "SPFriendsHubViewController.h"
#import "SPUserProfileViewController.h"
#import "SceneDelegate.h"
#import <UserNotifications/UserNotifications.h>

static NSString * const SPMusicSourceTypeDefaultsKey = @"sp_music_source_type_v1";
static NSString * const SPAuthProviderTypeDefaultsKey = @"sp_auth_provider_type_v1";

@interface AppDelegate () <UNUserNotificationCenterDelegate>
@end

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

    // 注册 APNs 推送代理（非自动化测试启动时静默向系统注册，真机配齐 Push 证书后即可接收离线通知）
    UNUserNotificationCenter.currentNotificationCenter.delegate = self;
    if (![NSProcessInfo.processInfo.arguments containsObject:@"-SPSelfTest"]) {
        [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)
                                                                          completionHandler:^(BOOL granted, NSError *error) {
            if (granted) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [application registerForRemoteNotifications];
                });
            }
        }];
    }
    return YES;
}

- (void)application:(UIApplication *)application didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)deviceToken {
    const unsigned char *bytes = (const unsigned char *)deviceToken.bytes;
    if (!bytes || deviceToken.length == 0) return;
    NSMutableString *hex = [NSMutableString stringWithCapacity:deviceToken.length * 2];
    for (NSUInteger i = 0; i < deviceToken.length; i++) {
        [hex appendFormat:@"%02x", bytes[i]];
    }
    [[SPSocialManager shared] registerDevicePushTokenHex:hex];
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionSound);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
    NSDictionary *info = response.notification.request.content.userInfo;
    NSString *type = [info[@"type"] isKindOfClass:NSString.class] ? info[@"type"] : nil;
    NSString *convId = [info[@"conversationId"] isKindOfClass:NSString.class] ? info[@"conversationId"] : nil;
    NSString *userId = [info[@"userId"] isKindOfClass:NSString.class] ? info[@"userId"] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![SPSocialManager shared].isCloudSessionActive) return;
        UIViewController *root = [SceneDelegate shared].window.rootViewController;
        if (![root isKindOfClass:SPRootViewController.class]) return;
        SPRootViewController *spRoot = (SPRootViewController *)root;
        void (^route)(void) = ^{
            if ([type isEqualToString:@"dm"]) {
                if (convId.length > 0) {
                    for (SPSocialConversation *c in [SPSocialManager shared].conversations) {
                        if ([c.conversationId isEqualToString:convId]) {
                            [spRoot pushOnCurrentTab:[[SPChatViewController alloc] initWithConversation:c]];
                            return;
                        }
                    }
                }
                [spRoot pushOnCurrentTab:[SPConversationsViewController new]];
            } else if ([type isEqualToString:@"room"]) {
                if ([SPSocialManager shared].activeRoom) {
                    [spRoot pushOnCurrentTab:[SPListenRoomViewController new]];
                } else {
                    [spRoot pushOnCurrentTab:[SPRoomsLobbyViewController new]];
                }
            } else if ([type isEqualToString:@"profile"]) {
                if (userId.length > 0) {
                    [spRoot pushOnCurrentTab:[[SPUserProfileViewController alloc] initWithUserId:userId]];
                } else {
                    [spRoot pushOnCurrentTab:[SPFriendsHubViewController new]];
                }
            }
        };
        if (spRoot.presentedViewController) {
            [spRoot dismissViewControllerAnimated:NO completion:route];
        } else {
            route();
        }
    });
    completionHandler();
}

- (UISceneConfiguration *)application:(UIApplication *)application
configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                              options:(UISceneConnectionOptions *)options {
    return [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:connectingSceneSession.role];
}

@end
