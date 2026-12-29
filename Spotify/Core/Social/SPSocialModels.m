//
//  SPSocialModels.m
//  Spotify
//

#import "SPSocialModels.h"
#import "SPArtist.h"
#import "SPAlbum.h"

static NSString *SPStr(id val) {
    if ([val isKindOfClass:NSString.class]) return (NSString *)val;
    if ([val isKindOfClass:NSNumber.class]) return [(NSNumber *)val stringValue];
    return @"";
}

static NSString * _Nullable SPNullableStr(id val) {
    NSString *s = SPStr(val);
    return s.length > 0 ? s : nil;
}

static NSDictionary * _Nullable SPDict(id val) {
    return [val isKindOfClass:NSDictionary.class] ? (NSDictionary *)val : nil;
}

static NSArray * _Nullable SPArr(id val) {
    return [val isKindOfClass:NSArray.class] ? (NSArray *)val : nil;
}

static BOOL SPBool(id val) {
    return [val respondsToSelector:@selector(boolValue)] ? [val boolValue] : NO;
}

static NSInteger SPInt(id val) {
    return [val respondsToSelector:@selector(integerValue)] ? [val integerValue] : 0;
}

static int64_t SPInt64(id val) {
    return [val respondsToSelector:@selector(longLongValue)] ? [val longLongValue] : 0;
}

static NSString *SPInitialFromName(NSString *name, NSString *fallback) {
    NSString *src = name.length > 0 ? name : (fallback.length > 0 ? fallback : @"U");
    NSRange range = [src rangeOfComposedCharacterSequenceAtIndex:0];
    return [[src substringWithRange:range] uppercaseString];
}

NSDictionary *SPSocialTrackToDictionary(SPTrack *track) {
    return @{
        @"id": track.identifier ?: @"",
        @"name": track.name ?: @"",
        @"artistNames": [track artistNames] ?: @"",
        @"albumName": track.album.name ?: @"",
        @"coverURL": track.coverURL ?: @"",
        @"duration": @(track.duration),
    };
}

SPTrack * _Nullable SPSocialTrackFromDictionary(NSDictionary * _Nullable dict) {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *tid = SPStr(dict[@"id"]);
    if (tid.length == 0) tid = SPStr(dict[@"identifier"]);
    NSString *name = SPStr(dict[@"name"]);
    if (tid.length == 0 || name.length == 0) return nil;

    SPTrack *t = [SPTrack new];
    t.identifier = tid;
    t.name = name;
    NSDictionary *albDict = SPDict(dict[@"album"]);
    NSString *cover = SPStr(dict[@"coverURL"]);
    if (cover.length == 0) cover = SPStr(dict[@"trackCoverURL"]);
    if (cover.length == 0 && albDict) cover = SPStr(albDict[@"coverURL"]);
    t.trackCoverURL = cover;
    NSString *albumName = SPStr(dict[@"albumName"]);
    if (albumName.length == 0 && albDict) albumName = SPStr(albDict[@"name"]);
    if (albumName.length > 0 || cover.length > 0) {
        SPAlbum *alb = [SPAlbum new];
        alb.identifier = albDict ? SPStr(albDict[@"identifier"]) : @"";
        alb.name = albumName;
        alb.coverURL = cover;
        t.album = alb;
    }
    t.duration = [dict[@"duration"] respondsToSelector:@selector(doubleValue)] ? [dict[@"duration"] doubleValue] : 0;

    NSString *artistStr = SPStr(dict[@"artistNames"]);
    if (artistStr.length > 0) {
        SPArtist *a = [SPArtist new];
        a.identifier = @"";
        a.name = artistStr;
        t.artists = @[a];
    } else {
        NSArray *rawArtists = SPArr(dict[@"artists"]);
        if (rawArtists.count > 0) {
            NSMutableArray<SPArtist *> *parsed = [NSMutableArray array];
            for (id item in rawArtists) {
                NSDictionary *ad = SPDict(item);
                NSString *aname = ad ? SPStr(ad[@"name"]) : @"";
                if (aname.length > 0) {
                    SPArtist *a = [SPArtist new];
                    a.identifier = SPStr(ad[@"identifier"]);
                    a.name = aname;
                    [parsed addObject:a];
                }
            }
            if (parsed.count > 0) t.artists = parsed;
        }
    }
    return t;
}

#pragma mark - SPSocialStatus

@implementation SPSocialStatus

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *emoji = SPStr(dict[@"emoji"]);
    NSString *text = SPStr(dict[@"text"]);
    BOOL busy = SPBool(dict[@"isBusy"]);
    if (emoji.length == 0 && text.length == 0 && !busy) return nil;
    SPSocialStatus *s = [SPSocialStatus new];
    s.emoji = emoji;
    s.text = text;
    s.isBusy = busy;
    s.expiresAt = SPNullableStr(dict[@"expiresAt"]);
    return s;
}

- (NSString *)displayText {
    if (self.emoji.length > 0 && self.text.length > 0) {
        return [NSString stringWithFormat:@"%@ %@", self.emoji, self.text];
    }
    if (self.text.length > 0) return self.text;
    if (self.emoji.length > 0) return self.emoji;
    return self.isBusy ? NSLocalizedString(@"忙碌中", nil) : @"";
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"emoji"] = self.emoji ?: @"";
    d[@"text"] = self.text ?: @"";
    d[@"isBusy"] = @(self.isBusy);
    if (self.expiresAt) d[@"expiresAt"] = self.expiresAt;
    return d;
}

@end

#pragma mark - SPSocialNowPlaying

@implementation SPSocialNowPlaying

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    SPTrack *track = SPSocialTrackFromDictionary(SPDict(dict[@"track"]));
    if (!track) return nil;
    SPSocialNowPlaying *np = [SPSocialNowPlaying new];
    np.track = track;
    np.isPlaying = SPBool(dict[@"isPlaying"]);
    np.positionMs = SPInt(dict[@"positionMs"]);
    np.updatedAt = SPNullableStr(dict[@"updatedAt"]);
    return np;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"track"] = SPSocialTrackToDictionary(self.track);
    d[@"isPlaying"] = @(self.isPlaying);
    d[@"positionMs"] = @(self.positionMs);
    if (self.updatedAt) d[@"updatedAt"] = self.updatedAt;
    return d;
}

@end

#pragma mark - SPSocialUser

@implementation SPSocialUser

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *uid = SPStr(dict[@"id"]);
    if (uid.length == 0) return nil;
    SPSocialUser *u = [SPSocialUser new];
    u.userId = uid;
    u.username = SPStr(dict[@"username"]);
    u.email = SPNullableStr(dict[@"email"]);
    u.nickname = SPStr(dict[@"nickname"]);
    if (u.nickname.length == 0) u.nickname = u.username;
    u.avatarURL = SPNullableStr(dict[@"avatarUrl"]);
    u.bannerURL = SPNullableStr(dict[@"bannerUrl"]);
    u.bio = SPStr(dict[@"bio"]);
    u.online = SPBool(dict[@"online"]);
    u.lastSeenAt = SPNullableStr(dict[@"lastSeenAt"]);
    u.status = [SPSocialStatus fromDictionary:SPDict(dict[@"status"])];
    u.statusHidden = SPBool(dict[@"statusHidden"]);
    u.hasSecurityQuestion = SPBool(dict[@"hasSecurityQuestion"]);
    u.securityQuestion = SPNullableStr(dict[@"securityQuestion"]);
    u.nowPlaying = [SPSocialNowPlaying fromDictionary:SPDict(dict[@"nowPlaying"])];
    u.nowPlayingVisibility = SPNullableStr(dict[@"nowPlayingVisibility"]);
    u.incognito = SPBool(dict[@"incognito"]);
    u.followingCount = SPInt(dict[@"followingCount"]);
    u.followersCount = SPInt(dict[@"followersCount"]);
    u.friendsCount = SPInt(dict[@"friendsCount"]);
    u.unreadCount = SPInt(dict[@"unreadCount"]);
    u.isSelf = SPBool(dict[@"isSelf"]);
    u.isFollowing = SPBool(dict[@"isFollowing"]);
    u.isFollowedBy = SPBool(dict[@"isFollowedBy"]);
    u.isFriend = SPBool(dict[@"isFriend"]);
    u.activeRoomId = SPNullableStr(dict[@"activeRoomId"]);
    u.activeRoomName = SPNullableStr(dict[@"activeRoomName"]);
    return u;
}

- (NSString *)avatarInitial {
    return SPInitialFromName(self.nickname, self.username);
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"id"] = self.userId ?: @"";
    d[@"username"] = self.username ?: @"";
    if (self.email) d[@"email"] = self.email;
    d[@"nickname"] = self.nickname ?: @"";
    if (self.avatarURL) d[@"avatarUrl"] = self.avatarURL;
    if (self.bannerURL) d[@"bannerUrl"] = self.bannerURL;
    d[@"bio"] = self.bio ?: @"";
    d[@"online"] = @(self.online);
    if (self.lastSeenAt) d[@"lastSeenAt"] = self.lastSeenAt;
    if (self.status) d[@"status"] = [self.status toDictionary];
    d[@"statusHidden"] = @(self.statusHidden);
    d[@"hasSecurityQuestion"] = @(self.hasSecurityQuestion);
    if (self.securityQuestion) d[@"securityQuestion"] = self.securityQuestion;
    if (self.nowPlaying) d[@"nowPlaying"] = [self.nowPlaying toDictionary];
    if (self.nowPlayingVisibility) d[@"nowPlayingVisibility"] = self.nowPlayingVisibility;
    d[@"incognito"] = @(self.incognito);
    d[@"followingCount"] = @(self.followingCount);
    d[@"followersCount"] = @(self.followersCount);
    d[@"friendsCount"] = @(self.friendsCount);
    d[@"unreadCount"] = @(self.unreadCount);
    d[@"isSelf"] = @(self.isSelf);
    d[@"isFollowing"] = @(self.isFollowing);
    d[@"isFollowedBy"] = @(self.isFollowedBy);
    d[@"isFriend"] = @(self.isFriend);
    if (self.activeRoomId) d[@"activeRoomId"] = self.activeRoomId;
    if (self.activeRoomName) d[@"activeRoomName"] = self.activeRoomName;
    return d;
}

@end

#pragma mark - SPSocialMessage

@implementation SPSocialMessage

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *mid = SPStr(dict[@"id"]);
    if (mid.length == 0) return nil;
    SPSocialMessage *m = [SPSocialMessage new];
    m.messageId = mid;
    m.conversationId = SPStr(dict[@"conversationId"]);
    m.senderId = SPStr(dict[@"senderId"]);
    m.senderUsername = SPNullableStr(dict[@"senderUsername"]);
    m.senderNickname = SPNullableStr(dict[@"senderNickname"]);
    m.clientMsgId = SPStr(dict[@"clientMsgId"]);
    m.type = SPStr(dict[@"type"]);
    if (m.type.length == 0) m.type = @"text";
    m.body = SPStr(dict[@"body"]);
    m.payload = SPDict(dict[@"payload"]);
    m.recalled = SPBool(dict[@"recalled"]) || [m.type isEqualToString:@"recalled"];
    m.createdAt = SPNullableStr(dict[@"createdAt"]);
    m.roomId = SPNullableStr(dict[@"roomId"]);
    return m;
}

- (nullable SPTrack *)sharedTrack {
    if (![self.type isEqualToString:@"track"]) return nil;
    return SPSocialTrackFromDictionary(self.payload);
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"id"] = self.messageId ?: @"";
    d[@"conversationId"] = self.conversationId ?: @"";
    d[@"senderId"] = self.senderId ?: @"";
    if (self.senderUsername) d[@"senderUsername"] = self.senderUsername;
    if (self.senderNickname) d[@"senderNickname"] = self.senderNickname;
    d[@"clientMsgId"] = self.clientMsgId ?: @"";
    d[@"type"] = self.type ?: @"text";
    d[@"body"] = self.body ?: @"";
    if (self.payload) d[@"payload"] = self.payload;
    if (self.recalled) d[@"recalled"] = @YES;
    if (self.createdAt) d[@"createdAt"] = self.createdAt;
    if (self.roomId) d[@"roomId"] = self.roomId;
    return d;
}

@end

#pragma mark - SPSocialConversation

@implementation SPSocialConversation

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *cid = SPStr(dict[@"id"]);
    if (cid.length == 0) return nil;
    SPSocialConversation *c = [SPSocialConversation new];
    c.conversationId = cid;
    c.peer = [SPSocialUser fromDictionary:SPDict(dict[@"peer"])];
    c.lastMessage = [SPSocialMessage fromDictionary:SPDict(dict[@"lastMessage"])];
    c.lastReadMessageId = SPNullableStr(dict[@"lastReadMessageId"]);
    c.peerLastReadMessageId = SPNullableStr(dict[@"peerLastReadMessageId"]);
    c.unreadCount = SPInt(dict[@"unreadCount"]);
    c.muted = SPBool(dict[@"muted"]);
    c.updatedAt = SPNullableStr(dict[@"updatedAt"]);
    return c;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"id"] = self.conversationId ?: @"";
    if (self.peer) d[@"peer"] = [self.peer toDictionary];
    if (self.lastMessage) d[@"lastMessage"] = [self.lastMessage toDictionary];
    if (self.lastReadMessageId) d[@"lastReadMessageId"] = self.lastReadMessageId;
    if (self.peerLastReadMessageId) d[@"peerLastReadMessageId"] = self.peerLastReadMessageId;
    d[@"unreadCount"] = @(self.unreadCount);
    d[@"muted"] = @(self.muted);
    if (self.updatedAt) d[@"updatedAt"] = self.updatedAt;
    return d;
}

@end

#pragma mark - SPSocialRoomMember / Queue / Room

@implementation SPSocialRoomMember

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *uid = SPStr(dict[@"id"]);
    if (uid.length == 0) return nil;
    SPSocialRoomMember *m = [SPSocialRoomMember new];
    m.userId = uid;
    m.username = SPStr(dict[@"username"]);
    m.nickname = SPStr(dict[@"nickname"]);
    if (m.nickname.length == 0) m.nickname = m.username;
    m.avatarURL = SPNullableStr(dict[@"avatarUrl"]);
    m.role = SPStr(dict[@"role"]);
    m.online = SPBool(dict[@"online"]);
    return m;
}

- (NSString *)avatarInitial {
    return SPInitialFromName(self.nickname, self.username);
}

@end

@implementation SPSocialRoomQueueItem

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    SPTrack *track = SPSocialTrackFromDictionary(SPDict(dict[@"track"]));
    if (!track) return nil;
    SPSocialRoomQueueItem *q = [SPSocialRoomQueueItem new];
    q.itemId = SPStr(dict[@"id"]);
    q.position = SPInt(dict[@"position"]);
    q.track = track;
    q.addedBy = SPStr(dict[@"addedBy"]);
    q.addedByNickname = SPStr(dict[@"addedByNickname"]);
    return q;
}

@end

@implementation SPSocialRoomHistoryItem

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    SPTrack *track = SPSocialTrackFromDictionary(SPDict(dict[@"track"]));
    if (!track) return nil;
    SPSocialRoomHistoryItem *h = [SPSocialRoomHistoryItem new];
    h.itemId = SPStr(dict[@"id"]);
    h.track = track;
    h.playedBy = SPStr(dict[@"playedBy"]);
    h.playedByNickname = SPStr(dict[@"playedByNickname"]);
    if (h.playedByNickname.length == 0) h.playedByNickname = NSLocalizedString(@"听友", nil);
    h.playedAt = SPNullableStr(dict[@"playedAt"]);
    return h;
}

@end

@implementation SPSocialRoom

+ (nullable instancetype)fromDictionary:(nullable NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *rid = SPStr(dict[@"id"]);
    if (rid.length == 0) return nil;
    SPSocialRoom *r = [SPSocialRoom new];
    r.roomId = rid;
    r.hostId = SPStr(dict[@"hostId"]);
    r.conversationId = SPStr(dict[@"conversationId"]);
    r.name = SPStr(dict[@"name"]);
    r.privacy = SPStr(dict[@"privacy"]);
    r.controlMode = SPStr(dict[@"controlMode"]);
    r.inviteCode = SPStr(dict[@"inviteCode"]);
    r.currentTrack = SPSocialTrackFromDictionary(SPDict(dict[@"currentTrack"]));
    r.startedAtServerMs = SPInt64(dict[@"startedAtServerMs"]);
    r.pausedPositionMs = SPInt(dict[@"pausedPositionMs"]);
    r.computedPositionMs = SPInt(dict[@"computedPositionMs"]);
    r.isPlaying = SPBool(dict[@"isPlaying"]);
    r.version = SPInt(dict[@"version"]);
    r.closed = SPBool(dict[@"closed"]);
    r.serverTimeMs = SPInt64(dict[@"serverTimeMs"]);

    NSMutableArray<SPSocialRoomMember *> *members = [NSMutableArray array];
    for (id item in SPArr(dict[@"members"]) ?: @[]) {
        SPSocialRoomMember *m = [SPSocialRoomMember fromDictionary:SPDict(item)];
        if (m) [members addObject:m];
    }
    r.members = members;

    NSMutableArray<SPSocialRoomQueueItem *> *queue = [NSMutableArray array];
    for (id item in SPArr(dict[@"queue"]) ?: @[]) {
        SPSocialRoomQueueItem *q = [SPSocialRoomQueueItem fromDictionary:SPDict(item)];
        if (q) [queue addObject:q];
    }
    r.queue = queue;

    NSMutableArray<SPSocialRoomHistoryItem *> *history = [NSMutableArray array];
    for (id item in SPArr(dict[@"history"]) ?: @[]) {
        SPSocialRoomHistoryItem *h = [SPSocialRoomHistoryItem fromDictionary:SPDict(item)];
        if (h) [history addObject:h];
    }
    r.history = history;
    return r;
}

@end
