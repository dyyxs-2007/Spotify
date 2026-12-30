//
//  SceneDelegate.m
//  Spotify
//

#import "SceneDelegate.h"
#import "SPRootViewController.h"
#import "SPMusicRepository.h"
#import "SPSettingsViewController.h"
#import "SPNavigationController.h"
#import "SPOnboardingViewController.h"
#import "SPAuthWelcomeViewController.h"
#import "SPAuthService.h"
#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPListenRoomViewController.h"
#import "SPUserProfileViewController.h"
#import "SPToast.h"
#import "SPSelfTestRunner.h"

static NSString * const SPOnboardingCompletedDefaultsKey = @"sp_onboarding_completed_v1";
static NSString * const SPGuestModeEnteredDefaultsKey = @"sp_guest_mode_entered_v1";

@implementation SceneDelegate

+ (instancetype)shared {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        if ([scene.delegate isKindOfClass:SceneDelegate.class]) {
            return (SceneDelegate *)scene.delegate;
        }
    }
    return nil;
}

+ (BOOL)hasCompletedOnboarding {
    return [[NSUserDefaults standardUserDefaults] boolForKey:SPOnboardingCompletedDefaultsKey];
}

+ (void)setHasCompletedOnboarding:(BOOL)completed {
    [[NSUserDefaults standardUserDefaults] setBool:completed forKey:SPOnboardingCompletedDefaultsKey];
}

+ (BOOL)hasEnteredGuestMode {
    return [[NSUserDefaults standardUserDefaults] boolForKey:SPGuestModeEnteredDefaultsKey];
}

+ (void)setHasEnteredGuestMode:(BOOL)entered {
    [[NSUserDefaults standardUserDefaults] setBool:entered forKey:SPGuestModeEnteredDefaultsKey];
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.backgroundColor = SPTheme.backgroundColor;
    self.window.tintColor = SPTheme.textPrimaryColor;
    self.window.overrideUserInterfaceStyle = SPTheme.interfaceStyle;

    BOOL isSelfTest = [NSProcessInfo.processInfo.arguments containsObject:@"-SPSelfTest"];
    UIViewController *initialRoot = nil;

    if (isSelfTest) {
        initialRoot = [SPRootViewController new];
    } else if (![SceneDelegate hasCompletedOnboarding]) {
        initialRoot = [[SPNavigationController alloc] initWithRootViewController:[SPOnboardingViewController new]];
    } else if (![SPAuthService shared].isLoggedIn && ![SceneDelegate hasEnteredGuestMode]) {
        SPAuthWelcomeViewController *welcome = [[SPAuthWelcomeViewController alloc] initWithContext:SPAuthPresentationContextGate];
        initialRoot = [[SPNavigationController alloc] initWithRootViewController:welcome];
    } else {
        initialRoot = [SPRootViewController new];
    }

    self.window.rootViewController = initialRoot;
    [self.window makeKeyAndVisible];

    if (isSelfTest && [initialRoot isKindOfClass:SPRootViewController.class]) {
        SPRootViewController *root = (SPRootViewController *)initialRoot;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [SPSelfTestRunner runWithRootViewController:root completion:nil];
        });
    } else {
        NSURL *launchURL = connectionOptions.URLContexts.allObjects.firstObject.URL;
        if (!launchURL) {
            launchURL = connectionOptions.userActivities.allObjects.firstObject.webpageURL;
        }
        if (launchURL) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self handleIncomingDeepLinkURL:launchURL];
            });
        }
    }
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts {
    NSURL *url = URLContexts.allObjects.firstObject.URL;
    if (url) [self handleIncomingDeepLinkURL:url];
}

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)userActivity {
    if ([userActivity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb] && userActivity.webpageURL) {
        [self handleIncomingDeepLinkURL:userActivity.webpageURL];
    }
}

- (void)handleIncomingDeepLinkURL:(NSURL *)url {
    if (!url) return;
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    NSString *host = url.host.lowercaseString ?: @"";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *c in url.pathComponents) {
        if (![c isEqualToString:@"/"] && c.length > 0) [parts addObject:c];
    }

    NSString *roomCode = nil;
    NSString *username = nil;
    if ([scheme isEqualToString:@"spmusic"]) {
        if ([host isEqualToString:@"room"] && parts.count > 0) roomCode = parts[0];
        else if ([host isEqualToString:@"user"] && parts.count > 0) username = parts[0];
    } else if (parts.count >= 3 && [parts[0] isEqualToString:@"invite"]) {
        if ([parts[1] isEqualToString:@"room"]) roomCode = parts[2];
        else if ([parts[1] isEqualToString:@"user"]) username = parts[2];
    }

    if (roomCode.length == 0 && username.length == 0) return;
    if (![SPSocialManager shared].isCloudSessionActive) {
        [SPToast showMessage:SPText(@"请先登录云端社交账号以打开邀请链接")];
        return;
    }

    UIViewController *root = self.window.rootViewController;
    UINavigationController *nav = nil;
    if ([root isKindOfClass:SPRootViewController.class]) {
        SPRootViewController *spRoot = (SPRootViewController *)root;
        UIViewController *sel = spRoot.tabController.selectedViewController;
        if ([sel isKindOfClass:UINavigationController.class]) nav = (UINavigationController *)sel;
    }
    if (!nav) return;

    void (^performPush)(UIViewController *) = ^(UIViewController *targetVC) {
        if (root.presentedViewController) {
            [root dismissViewControllerAnimated:NO completion:^{
                [nav pushViewController:targetVC animated:YES];
            }];
        } else {
            [nav pushViewController:targetVC animated:YES];
        }
    };

    if (roomCode.length > 0) {
        [[SPSocialManager shared] joinRoomWithId:nil inviteCode:roomCode.uppercaseString completion:^(SPSocialRoom *room, NSError *error) {
            if (error || !room) {
                [SPToast showMessage:error.localizedDescription ?: SPText(@"加入邀请房间失败")];
                return;
            }
            performPush([SPListenRoomViewController new]);
        }];
    } else if (username.length > 0) {
        [[SPSocialAPIClient shared] searchUsersWithQuery:username completion:^(NSArray<SPSocialUser *> *users, NSError *error) {
            SPSocialUser *match = nil;
            for (SPSocialUser *u in users) {
                if ([u.username.lowercaseString isEqualToString:username.lowercaseString]) { match = u; break; }
            }
            if (!match) match = users.firstObject;
            if (!match) {
                [SPToast showMessage:SPText(@"未找到该好友主页")];
                return;
            }
            SPUserProfileViewController *vc = [[SPUserProfileViewController alloc] initWithUser:match];
            performPush(vc);
        }];
    }
}

#pragma mark - Root Transitions

- (void)refreshInterfaceLanguage {
    // Recreate labels initialized in viewDidLoad without resetting the player or login session.
    [[SPMusicRepository shared] clearMetadataCaches];
    UIViewController *root = self.window.rootViewController;
    if ([root isKindOfClass:SPRootViewController.class]) {
        SPRootViewController *old = (SPRootViewController *)root;
        UINavigationController *nav = (UINavigationController *)old.tabController.selectedViewController;
        BOOL settings = [nav isKindOfClass:UINavigationController.class] &&
            [nav.topViewController isKindOfClass:SPSettingsViewController.class];
        SPRootViewController *next = [SPRootViewController new];
        [next loadViewIfNeeded];
        next.tabController.selectedIndex = old.tabController.selectedIndex;
        [self transitionToRootViewController:next animated:YES];
        if (settings) {
            UINavigationController *newNav = (UINavigationController *)next.tabController.selectedViewController;
            [newNav pushViewController:[SPSettingsViewController new] animated:NO];
        } else if (old.isDrawerOpen) {
            [next openSideDrawer];
        }
    } else if ([SceneDelegate hasCompletedOnboarding]) {
        [self transitionToAuthWelcomeAnimated:YES];
    } else {
        [self transitionToOnboardingAnimated:YES];
    }
}

- (void)transitionToMainAppAnimated:(BOOL)animated {
    [self transitionToRootViewController:[SPRootViewController new] animated:animated];
}

- (void)transitionToOnboardingAnimated:(BOOL)animated {
    SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:[SPOnboardingViewController new]];
    [self transitionToRootViewController:nav animated:animated];
}

- (void)transitionToAuthWelcomeAnimated:(BOOL)animated {
    SPAuthWelcomeViewController *welcome = [[SPAuthWelcomeViewController alloc] initWithContext:SPAuthPresentationContextGate];
    SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:welcome];
    [self transitionToRootViewController:nav animated:animated];
}

- (void)transitionToRootViewController:(UIViewController *)newRoot animated:(BOOL)animated {
    if (!self.window) return;
    self.window.overrideUserInterfaceStyle = SPTheme.interfaceStyle;
    self.window.backgroundColor = SPTheme.backgroundColor;
    [UIView performWithoutAnimation:^{
        [self.window endEditing:YES];
        newRoot.view.frame = self.window.bounds;
        [newRoot.view layoutIfNeeded];
    }];
    void (^commitRoot)(void) = ^{
        [UIView performWithoutAnimation:^{
            self.window.rootViewController = newRoot;
            newRoot.view.frame = self.window.bounds;
            if (@available(iOS 17.0, *)) {
                [self.window updateTraitsIfNeeded];
                [newRoot updateTraitsIfNeeded];
            }
            [self.window layoutIfNeeded];
            [newRoot.view layoutIfNeeded];
        }];
    };
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) {
        commitRoot();
        return;
    }
    [UIView transitionWithView:self.window
                      duration:0.30
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:commitRoot
                    completion:nil];
}

@end
