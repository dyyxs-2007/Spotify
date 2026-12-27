//
//  SPUserAvatarButton.m
//  Spotify
//

#import "SPUserAvatarButton.h"
#import "SPAuthService.h"
#import "SPSocialManager.h"
#import "SPSocialAPIClient.h"
#import "SPRootViewController.h"
#import "SPHaptics.h"
#import <SDWebImage/UIImageView+WebCache.h>

@interface SPUserAvatarButton () <SPAuthObserver>
@property (nonatomic, assign) CGFloat diameter;
@property (nonatomic, strong) UILabel *initialLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UIImageView *guestIconView;
@property (nonatomic, strong) UIView *unreadDot;
@end

@implementation SPUserAvatarButton

- (instancetype)initWithFrame:(CGRect)frame {
    return [self initWithDiameter:34.0];
}

- (instancetype)initWithDiameter:(CGFloat)diameter {
    if (self = [super initWithFrame:CGRectMake(0, 0, diameter, diameter)]) {
        _diameter = diameter;
        self.layer.cornerRadius = diameter / 2.0;
        self.layer.cornerCurve = kCACornerCurveCircular;
        self.clipsToBounds = NO;

        _initialLabel = [UILabel new];
        _initialLabel.textAlignment = NSTextAlignmentCenter;
        _initialLabel.font = [SPTheme fontOfSize:round(diameter * 0.46) weight:UIFontWeightBold];
        _initialLabel.textColor = UIColor.whiteColor;
        _initialLabel.userInteractionEnabled = NO;
        [self addSubview:_initialLabel];

        _avatarImageView = [UIImageView new];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.layer.cornerRadius = diameter / 2.0;
        _avatarImageView.layer.cornerCurve = kCACornerCurveCircular;
        _avatarImageView.clipsToBounds = YES;
        _avatarImageView.userInteractionEnabled = NO;
        _avatarImageView.hidden = YES;
        [self addSubview:_avatarImageView];

        _guestIconView = [[UIImageView alloc] initWithImage:[SPTheme symbol:@"person.fill" size:round(diameter * 0.45) weight:UIImageSymbolWeightMedium]];
        _guestIconView.tintColor = SPTheme.textPrimaryColor;
        _guestIconView.userInteractionEnabled = NO;
        [self addSubview:_guestIconView];

        _unreadDot = [UIView new];
        _unreadDot.backgroundColor = SPTheme.socialVioletFillColor;
        _unreadDot.layer.cornerRadius = 4.5;
        _unreadDot.layer.borderWidth = 1.5;
        _unreadDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
        _unreadDot.userInteractionEnabled = NO;
        _unreadDot.hidden = YES;
        [self addSubview:_unreadDot];

        [_initialLabel mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self);
        }];
        [_avatarImageView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.edges.equalTo(self);
        }];
        [_guestIconView mas_makeConstraints:^(MASConstraintMaker *make) {
            make.center.equalTo(self);
        }];
        [_unreadDot mas_makeConstraints:^(MASConstraintMaker *make) {
            make.top.equalTo(self).offset(-1);
            make.right.equalTo(self).offset(1);
            make.size.mas_equalTo(CGSizeMake(9, 9));
        }];

        [self addTarget:self action:@selector(defaultTapped) forControlEvents:UIControlEventTouchUpInside];
        [[SPAuthService shared] addObserver:self];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(themeDidChange)
                                                     name:SPThemeDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadAuthState)
                                                     name:SPAuthUserProfileDidUpdateNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(updateUnreadDot)
                                                     name:SPSocialStateDidUpdateNotification
                                                   object:nil];
        [self reloadAuthState];
        [self updateUnreadDot];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[SPAuthService shared] removeObserver:self];
}

- (void)reloadAuthState {
    SPAuthService *auth = [SPAuthService shared];
    if (auth.isLoggedIn) {
        NSString *seed = auth.currentUser.userId ?: auth.currentUser.account ?: @"user";
        self.backgroundColor = [SPTheme avatarColorForSeed:seed];
        self.layer.borderWidth = 0;
        self.initialLabel.hidden = NO;
        SPSocialUser *me = [SPSocialManager shared].meProfile;
        self.initialLabel.text = (me.nickname.length > 0) ? me.avatarInitial : auth.currentUser.avatarInitial;
        self.guestIconView.hidden = YES;

        NSString *rawURL = me.avatarURL;
        NSString *absURL = [SPSocialAPIClient resolvedAbsoluteURLString:rawURL];
        if (absURL.length > 0) {
            __weak typeof(self) weakSelf = self;
            [self.avatarImageView sd_setImageWithURL:[NSURL URLWithString:absURL]
                                           completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
                weakSelf.avatarImageView.hidden = (image == nil);
            }];
        } else {
            self.avatarImageView.image = nil;
            self.avatarImageView.hidden = YES;
        }
    } else {
        self.backgroundColor = SPTheme.highlightColor;
        self.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        self.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
        self.initialLabel.hidden = YES;
        self.avatarImageView.image = nil;
        self.avatarImageView.hidden = YES;
        self.guestIconView.hidden = NO;
    }
}

- (void)updateUnreadDot {
    BOOL showDot = [SPSocialManager shared].totalUnreadCount > 0 && self.diameter <= 40.0;
    self.unreadDot.hidden = !showDot;
    self.unreadDot.layer.borderColor = [SPTheme.backgroundColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
    [self reloadAuthState];
}

- (void)themeDidChange {
    if (![SPAuthService shared].isLoggedIn) {
        self.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
    }
    [self updateUnreadDot];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        if (![SPAuthService shared].isLoggedIn) {
            self.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:[SPTheme resolvedTraitCollectionForView:self]].CGColor;
        }
        [self updateUnreadDot];
    }
}

- (void)defaultTapped {
    // 若外部另绑了其他 target（除 self 自身），则交由外部处理；否则默认展开左侧抽屉
    if (self.allTargets.count > 1) return;
    [SPHaptics light];
    UIViewController *root = self.window.rootViewController;
    if ([root isKindOfClass:SPRootViewController.class]) {
        [(SPRootViewController *)root openSideDrawer];
    }
}

- (void)authServiceDidChangeUser:(SPAuthService *)authService {
    [self reloadAuthState];
}

@end
