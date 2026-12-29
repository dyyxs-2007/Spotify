//
//  SPLibraryStore.m
//  Spotify
//
//  Spotify
//

#import "SPLibraryStore.h"
#import "SPAuthService.h"
#import "SPHTTPClient.h"
#import "SPNeteaseSession.h"
#import <YYModel/YYModel.h>

NSNotificationName const SPLibraryDidUpdateNotification = @"com.dyyxs.spotify.libraryUpdated";

static NSString * const SPLibraryLegacyFileName = @"sp_user_library_v1.json";
static NSString * const SPLibraryScopedPrefix = @"sp_user_library_v2_";
static NSString * const SPDefaultUserPlaylistId = @"user_pl_default";

@interface SPLibraryStore () <SPAuthObserver>
@property (nonatomic, copy) NSString *activeScopeKey;
@property (nonatomic, strong) NSMutableArray<SPTrack *> *likedStorage;
@property (nonatomic, strong) NSMutableArray<SPPlaylist *> *playlistsStorage;
@property (nonatomic, strong) NSMutableArray<SPArtist *> *followedArtistsStorage;
@property (nonatomic, strong) NSMutableSet<NSString *> *savedCollectionIdsStorage;
@property (nonatomic, strong, nullable) SPHTTPClient *syncHTTPClient;
@property (nonatomic, copy, nullable) NSString *syncHTTPBaseURL;
@end

@implementation SPLibraryStore

+ (instancetype)shared {
    static SPLibraryStore *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [SPLibraryStore new]; });
    return instance;
}

- (instancetype)init {
    if (self = [super init]) {
        _likedStorage = [NSMutableArray array];
        _playlistsStorage = [NSMutableArray array];
        _followedArtistsStorage = [NSMutableArray array];
        _savedCollectionIdsStorage = [NSMutableSet set];
        _activeScopeKey = [self resolvedScopeKeyForCurrentUser];
        [self loadFromDisk];
        [[SPAuthService shared] addObserver:self];
    }
    return self;
}

- (NSString *)resolvedScopeKeyForCurrentUser {
    SPUser *user = [SPAuthService shared].currentUser;
    NSString *raw = user.userId.length > 0 ? user.userId : user.account.lowercaseString;
    if (raw.length == 0) {
        return @"guest";
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"];
    NSMutableString *sanitized = [NSMutableString stringWithCapacity:raw.length];
    for (NSUInteger i = 0; i < raw.length; i++) {
        unichar c = [raw characterAtIndex:i];
        if ([allowed characterIsMember:c]) {
            [sanitized appendFormat:@"%C", c];
        } else {
            [sanitized appendString:@"_"];
        }
    }
    return sanitized.length > 0 ? [sanitized copy] : @"guest";
}

- (void)ensureScopeMatchesCurrentUserLocked {
    NSString *expected = [self resolvedScopeKeyForCurrentUser];
    if (![self.activeScopeKey isEqualToString:expected]) {
        self.activeScopeKey = expected;
        [self loadFromDisk];
    }
}

- (NSString *)currentScopeKey {
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        return self.activeScopeKey ?: @"guest";
    }
}

- (NSString *)storageFilePathForScopeKey:(NSString *)scopeKey {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *fileName = [NSString stringWithFormat:@"%@%@.json", SPLibraryScopedPrefix, scopeKey.length > 0 ? scopeKey : @"guest"];
    return [docs stringByAppendingPathComponent:fileName];
}

- (NSString *)storageFilePath {
    return [self storageFilePathForScopeKey:self.activeScopeKey];
}

- (NSString *)currentStorageFilePath {
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        return [self storageFilePath];
    }
}

- (void)reloadForCurrentUser {
    @synchronized (self) {
        NSString *nextScope = [self resolvedScopeKeyForCurrentUser];
        self.activeScopeKey = nextScope;
        [self loadFromDisk];
    }
    [self postDidUpdate];
}

- (void)authServiceDidChangeUser:(SPAuthService *)authService {
    @synchronized (self) {
        if ([self.activeScopeKey isEqualToString:[self resolvedScopeKeyForCurrentUser]]) {
            return;
        }
    }
    [self reloadForCurrentUser];
}

- (NSString *)paletteHexForIndex:(NSUInteger)idx {
    static NSArray<NSString *> *palette;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        palette = @[@"#1E3A5F", @"#27856A", @"#503750", @"#0D73EC", @"#8D67AB", @"#BA5D07"];
    });
    return palette[idx % palette.count];
}

- (void)loadFromDisk {
    [self.likedStorage removeAllObjects];
    [self.playlistsStorage removeAllObjects];
    [self.followedArtistsStorage removeAllObjects];
    [self.savedCollectionIdsStorage removeAllObjects];

    NSString *path = [self storageFilePath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data.length > 0) {
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([json isKindOfClass:NSDictionary.class]) {
            NSDictionary *dict = (NSDictionary *)json;
            NSArray *liked = [NSArray yy_modelArrayWithClass:SPTrack.class json:dict[@"likedTracks"]];
            NSArray *playlists = [NSArray yy_modelArrayWithClass:SPPlaylist.class json:dict[@"userPlaylists"]];
            NSArray *artists = [NSArray yy_modelArrayWithClass:SPArtist.class json:dict[@"followedArtists"]];
            NSArray *savedIds = [dict[@"savedCollectionIds"] isKindOfClass:NSArray.class] ? dict[@"savedCollectionIds"] : nil;
            if (liked) [self.likedStorage addObjectsFromArray:liked];
            if (playlists) [self.playlistsStorage addObjectsFromArray:playlists];
            if (artists) [self.followedArtistsStorage addObjectsFromArray:artists];
            if (savedIds) {
                for (id item in savedIds) {
                    if ([item isKindOfClass:NSString.class]) [self.savedCollectionIdsStorage addObject:item];
                }
            }
            return;
        }
    }

    // 每个新账号首次初始化时拥有独立、干净的初始自建歌单与空的点赞列表
    SPPlaylist *starter = [SPPlaylist new];
    starter.identifier = [NSString stringWithFormat:@"%@_%@", SPDefaultUserPlaylistId, self.activeScopeKey.length ? self.activeScopeKey : @"guest"];
    starter.name = NSLocalizedString(@"我的收藏歌单", nil);
    starter.desc = NSLocalizedString(@"点击任意歌曲右侧「···」即可收藏到这里", nil);
    starter.creatorName = [SPAuthService shared].currentUser.nickname ?: NSLocalizedString(@"你", nil);
    starter.colorHex = @"#1E3A5F";
    starter.tracks = @[];
    [self.playlistsStorage addObject:starter];
    [self saveToDisk];
}

- (NSDictionary *)buildPayloadLocked {
    id likedJson = [self.likedStorage yy_modelToJSONObject] ?: @[];
    id playlistsJson = [self.playlistsStorage yy_modelToJSONObject] ?: @[];
    id artistsJson = [self.followedArtistsStorage yy_modelToJSONObject] ?: @[];

    return @{
        @"likedTracks": [likedJson isKindOfClass:NSArray.class] ? likedJson : @[],
        @"userPlaylists": [playlistsJson isKindOfClass:NSArray.class] ? playlistsJson : @[],
        @"followedArtists": [artistsJson isKindOfClass:NSArray.class] ? artistsJson : @[],
        @"savedCollectionIds": self.savedCollectionIdsStorage.allObjects ?: @[],
    };
}

- (NSDictionary *)exportLibrarySnapshot {
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        return [self buildPayloadLocked];
    }
}

- (BOOL)mergeDictionaryLocked:(NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return NO;
    BOOL changed = NO;

    NSArray<SPTrack *> *incomingLiked = [NSArray yy_modelArrayWithClass:SPTrack.class json:dict[@"likedTracks"]];
    if (incomingLiked.count > 0) {
        NSMutableSet<NSString *> *existingIds = [NSMutableSet set];
        for (SPTrack *t in self.likedStorage) {
            if (t.identifier.length > 0) [existingIds addObject:t.identifier];
        }
        for (SPTrack *t in incomingLiked) {
            if (t.identifier.length > 0 && ![existingIds containsObject:t.identifier]) {
                [self.likedStorage addObject:t];
                [existingIds addObject:t.identifier];
                changed = YES;
            }
        }
    }

    NSArray<SPPlaylist *> *incomingPlaylists = [NSArray yy_modelArrayWithClass:SPPlaylist.class json:dict[@"userPlaylists"]];
    if (incomingPlaylists.count > 0) {
        NSMutableDictionary<NSString *, SPPlaylist *> *byId = [NSMutableDictionary dictionary];
        for (SPPlaylist *pl in self.playlistsStorage) {
            if (pl.identifier.length > 0) byId[pl.identifier] = pl;
        }
        for (SPPlaylist *pl in incomingPlaylists) {
            if (pl.identifier.length == 0) continue;
            // 跳过空的游客默认空歌单，避免重复产生两个「我的收藏歌单」
            BOOL isStarterEmpty = [pl.identifier hasPrefix:SPDefaultUserPlaylistId] && pl.tracks.count == 0;
            if (isStarterEmpty) continue;
            SPPlaylist *existing = byId[pl.identifier];
            if (!existing) {
                if ([pl.identifier hasPrefix:SPDefaultUserPlaylistId]) {
                    // 将有曲目的默认歌单并入当前账号的默认歌单
                    SPPlaylist *curStarter = nil;
                    for (SPPlaylist *mine in self.playlistsStorage) {
                        if ([mine.identifier hasPrefix:SPDefaultUserPlaylistId]) { curStarter = mine; break; }
                    }
                    if (curStarter) {
                        NSMutableSet<NSString *> *tids = [NSMutableSet set];
                        for (SPTrack *t in curStarter.tracks) if (t.identifier.length > 0) [tids addObject:t.identifier];
                        NSMutableArray<SPTrack *> *merged = [NSMutableArray arrayWithArray:curStarter.tracks ?: @[]];
                        for (SPTrack *t in pl.tracks) {
                            if (t.identifier.length > 0 && ![tids containsObject:t.identifier]) {
                                [merged addObject:t];
                                [tids addObject:t.identifier];
                                changed = YES;
                            }
                        }
                        curStarter.tracks = merged;
                        if (curStarter.coverURL.length == 0 && pl.coverURL.length > 0) curStarter.coverURL = pl.coverURL;
                        continue;
                    }
                }
                [self.playlistsStorage insertObject:pl atIndex:0];
                byId[pl.identifier] = pl;
                changed = YES;
            } else if (pl.tracks.count > 0) {
                NSMutableSet<NSString *> *tids = [NSMutableSet set];
                for (SPTrack *t in existing.tracks) if (t.identifier.length > 0) [tids addObject:t.identifier];
                NSMutableArray<SPTrack *> *merged = [NSMutableArray arrayWithArray:existing.tracks ?: @[]];
                for (SPTrack *t in pl.tracks) {
                    if (t.identifier.length > 0 && ![tids containsObject:t.identifier]) {
                        [merged addObject:t];
                        [tids addObject:t.identifier];
                        changed = YES;
                    }
                }
                existing.tracks = merged;
            }
        }
    }

    NSArray<SPArtist *> *incomingArtists = [NSArray yy_modelArrayWithClass:SPArtist.class json:dict[@"followedArtists"]];
    if (incomingArtists.count > 0) {
        NSMutableSet<NSString *> *aids = [NSMutableSet set];
        for (SPArtist *a in self.followedArtistsStorage) if (a.identifier.length > 0) [aids addObject:a.identifier];
        for (SPArtist *a in incomingArtists) {
            if (a.identifier.length > 0 && ![aids containsObject:a.identifier]) {
                [self.followedArtistsStorage addObject:a];
                [aids addObject:a.identifier];
                changed = YES;
            }
        }
    }

    NSArray *incomingSaved = [dict[@"savedCollectionIds"] isKindOfClass:NSArray.class] ? dict[@"savedCollectionIds"] : nil;
    for (id item in incomingSaved) {
        if ([item isKindOfClass:NSString.class] && ![self.savedCollectionIdsStorage containsObject:item]) {
            [self.savedCollectionIdsStorage addObject:item];
            changed = YES;
        }
    }

    return changed;
}

- (BOOL)migrateGuestAndLegacyDataIntoCurrentUserIfNeeded {
    BOOL imported = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        if ([self.activeScopeKey isEqualToString:@"guest"]) return NO;

        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSArray<NSString *> *sources = @[
            [self storageFilePathForScopeKey:@"guest"],
            [docs stringByAppendingPathComponent:SPLibraryLegacyFileName],
        ];
        for (NSString *srcPath in sources) {
            NSData *data = [NSData dataWithContentsOfFile:srcPath];
            if (data.length == 0) continue;
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:NSDictionary.class]) {
                if ([self mergeDictionaryLocked:(NSDictionary *)json]) {
                    imported = YES;
                }
            }
            // 迁移完成后移除游客/旧版副本，防止泄露到后续切换的其他账号
            [fm removeItemAtPath:srcPath error:nil];
        }
        if (imported) {
            [self saveToDisk];
        }
    }
    if (imported) {
        [self postDidUpdate];
    }
    return imported;
}

- (BOOL)mergeCloudLibrarySnapshot:(nullable NSDictionary *)snapshot {
    if (![snapshot isKindOfClass:NSDictionary.class]) return NO;
    BOOL changed = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        if ([self.activeScopeKey isEqualToString:@"guest"]) return NO;
        changed = [self mergeDictionaryLocked:snapshot];
        if (changed) {
            [self saveToDisk];
        }
    }
    if (changed) {
        [self postDidUpdate];
    }
    return changed;
}

- (void)saveToDisk {
    NSDictionary *payload = [self buildPayloadLocked];
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (data) {
        [data writeToFile:[self storageFilePath] atomically:YES];
    }
}

- (void)postDidUpdate {
    dispatch_block_t block = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:SPLibraryDidUpdateNotification object:self];
    };
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

#pragma mark - Liked Songs

- (NSArray<SPTrack *> *)likedTracks {
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        return [self.likedStorage copy];
    }
}

- (SPPlaylist *)likedSongsPlaylist {
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        SPPlaylist *pl = [SPPlaylist new];
        pl.identifier = SPLikedSongsPlaylistId;
        pl.name = NSLocalizedString(@"已点赞的歌曲", nil);
        pl.desc = NSLocalizedString(@"你点赞收藏的每一首心动曲目", nil);
        pl.creatorName = [SPAuthService shared].currentUser.nickname ?: NSLocalizedString(@"你", nil);
        pl.colorHex = @"#1B5E43";
        pl.tracks = [self.likedStorage copy];
        return pl;
    }
}

- (BOOL)isTrackLiked:(NSString *)trackId {
    if (trackId.length == 0) return NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        for (SPTrack *t in self.likedStorage) {
            if ([t.identifier isEqualToString:trackId]) return YES;
        }
        return NO;
    }
}

- (BOOL)toggleLikeTrack:(SPTrack *)track {
    if (!track || track.identifier.length == 0) return NO;
    BOOL likedNow = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        NSUInteger idx = [self.likedStorage indexOfObjectPassingTest:^BOOL(SPTrack *obj, NSUInteger i, BOOL *stop) {
            return [obj.identifier isEqualToString:track.identifier];
        }];
        if (idx != NSNotFound) {
            [self.likedStorage removeObjectAtIndex:idx];
            likedNow = NO;
        } else {
            [self.likedStorage insertObject:track atIndex:0];
            likedNow = YES;
        }
        [self saveToDisk];
    }
    [self postDidUpdate];
    return likedNow;
}

#pragma mark - User Playlists

- (NSArray<SPPlaylist *> *)userPlaylists {
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        return [self.playlistsStorage copy];
    }
}

- (BOOL)isUserCreatedPlaylistId:(NSString *)playlistId {
    return [playlistId hasPrefix:@"user_pl_"];
}

- (SPPlaylist *)createPlaylistWithName:(NSString *)name desc:(nullable NSString *)desc {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) trimmed = NSLocalizedString(@"新建歌单", nil);

    SPPlaylist *pl = [SPPlaylist new];
    long long ts = (long long)(NSDate.date.timeIntervalSince1970 * 1000.0);
    pl.identifier = [NSString stringWithFormat:@"user_pl_%lld_%u", ts, arc4random_uniform(1000)];
    pl.name = trimmed;
    pl.desc = desc.length > 0 ? desc : NSLocalizedString(@"由你创建的个人歌单", nil);
    pl.creatorName = [SPAuthService shared].currentUser.nickname ?: NSLocalizedString(@"你", nil);
    pl.tracks = @[];

    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        pl.colorHex = [self paletteHexForIndex:self.playlistsStorage.count];
        [self.playlistsStorage insertObject:pl atIndex:0];
        [self saveToDisk];
    }
    [self postDidUpdate];
    return pl;
}

- (SPPlaylist *)createPlaylistWithName:(NSString *)name
                                  desc:(nullable NSString *)desc
                                tracks:(NSArray<SPTrack *> *)tracks {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) trimmed = NSLocalizedString(@"一起听歌单", nil);

    NSMutableArray<SPTrack *> *unique = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (SPTrack *t in tracks) {
        if (!t || t.identifier.length == 0 || [seen containsObject:t.identifier]) continue;
        [seen addObject:t.identifier];
        [unique addObject:t];
    }

    SPPlaylist *pl = [SPPlaylist new];
    long long ts = (long long)(NSDate.date.timeIntervalSince1970 * 1000.0);
    pl.identifier = [NSString stringWithFormat:@"user_pl_%lld_%u", ts, arc4random_uniform(1000)];
    pl.name = trimmed;
    pl.desc = desc.length > 0 ? desc : NSLocalizedString(@"由一起听房间保存的歌单", nil);
    pl.creatorName = [SPAuthService shared].currentUser.nickname ?: NSLocalizedString(@"你", nil);
    pl.tracks = unique;
    for (SPTrack *t in unique) {
        if (t.coverURL.length > 0) {
            pl.coverURL = t.coverURL;
            break;
        }
    }

    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        pl.colorHex = [self paletteHexForIndex:self.playlistsStorage.count];
        [self.playlistsStorage insertObject:pl atIndex:0];
        [self saveToDisk];
    }
    [self postDidUpdate];
    return pl;
}

- (BOOL)deletePlaylistWithId:(NSString *)playlistId {
    if (playlistId.length == 0) return NO;
    BOOL deleted = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        NSUInteger idx = [self.playlistsStorage indexOfObjectPassingTest:^BOOL(SPPlaylist *obj, NSUInteger i, BOOL *stop) {
            return [obj.identifier isEqualToString:playlistId];
        }];
        if (idx != NSNotFound) {
            [self.playlistsStorage removeObjectAtIndex:idx];
            [self saveToDisk];
            deleted = YES;
        }
    }
    if (deleted) [self postDidUpdate];
    return deleted;
}

- (BOOL)addTrack:(SPTrack *)track toPlaylistId:(NSString *)playlistId {
    if (!track || track.identifier.length == 0 || playlistId.length == 0) return NO;
    if ([playlistId isEqualToString:SPLikedSongsPlaylistId]) {
        if ([self isTrackLiked:track.identifier]) return NO;
        return [self toggleLikeTrack:track];
    }

    BOOL added = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        for (SPPlaylist *pl in self.playlistsStorage) {
            if (![pl.identifier isEqualToString:playlistId]) continue;
            for (SPTrack *existing in pl.tracks) {
                if ([existing.identifier isEqualToString:track.identifier]) {
                    return NO;
                }
            }
            NSMutableArray<SPTrack *> *updated = [NSMutableArray arrayWithObject:track];
            if (pl.tracks.count > 0) [updated addObjectsFromArray:pl.tracks];
            pl.tracks = updated;
            if (pl.coverURL.length == 0 && track.coverURL.length > 0) {
                pl.coverURL = track.coverURL;
            }
            [self saveToDisk];
            added = YES;
            break;
        }
    }
    if (added) [self postDidUpdate];
    return added;
}

- (BOOL)removeTrackId:(NSString *)trackId fromPlaylistId:(NSString *)playlistId {
    if (trackId.length == 0 || playlistId.length == 0) return NO;
    BOOL removed = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        if ([playlistId isEqualToString:SPLikedSongsPlaylistId]) {
            NSUInteger idx = [self.likedStorage indexOfObjectPassingTest:^BOOL(SPTrack *obj, NSUInteger i, BOOL *stop) {
                return [obj.identifier isEqualToString:trackId];
            }];
            if (idx != NSNotFound) {
                [self.likedStorage removeObjectAtIndex:idx];
                [self saveToDisk];
                removed = YES;
            }
        } else {
            for (SPPlaylist *pl in self.playlistsStorage) {
                if (![pl.identifier isEqualToString:playlistId]) continue;
                NSMutableArray<SPTrack *> *mutable = [NSMutableArray arrayWithArray:pl.tracks ?: @[]];
                NSUInteger idx = [mutable indexOfObjectPassingTest:^BOOL(SPTrack *obj, NSUInteger i, BOOL *stop) {
                    return [obj.identifier isEqualToString:trackId];
                }];
                if (idx != NSNotFound) {
                    [mutable removeObjectAtIndex:idx];
                    pl.tracks = mutable;
                    [self saveToDisk];
                    removed = YES;
                }
                break;
            }
        }
    }
    if (removed) [self postDidUpdate];
    return removed;
}

- (nullable SPPlaylist *)localPlaylistWithId:(nullable NSString *)playlistId {
    if (playlistId.length == 0) return nil;
    if ([playlistId isEqualToString:SPLikedSongsPlaylistId]) {
        return [self likedSongsPlaylist];
    }
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        for (SPPlaylist *pl in self.playlistsStorage) {
            if ([pl.identifier isEqualToString:playlistId]) {
                SPPlaylist *copy = [SPPlaylist new];
                copy.identifier = pl.identifier;
                copy.name = pl.name;
                copy.desc = pl.desc;
                copy.coverURL = pl.coverURL;
                copy.colorHex = pl.colorHex;
                copy.creatorName = pl.creatorName;
                copy.creatorUserId = pl.creatorUserId;
                copy.followerCount = pl.followerCount;
                copy.tracks = [pl.tracks copy] ?: @[];
                return copy;
            }
        }
    }
    return nil;
}

#pragma mark - Followed Artists

- (NSArray<SPArtist *> *)followedArtists {
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        return [self.followedArtistsStorage copy];
    }
}

- (BOOL)isArtistFollowed:(nullable NSString *)artistId {
    if (artistId.length == 0) return NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        for (SPArtist *ar in self.followedArtistsStorage) {
            if ([ar.identifier isEqualToString:artistId]) return YES;
        }
        return NO;
    }
}

- (BOOL)toggleFollowArtist:(SPArtist *)artist {
    if (!artist || artist.identifier.length == 0) return NO;
    BOOL followedNow = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        NSUInteger idx = [self.followedArtistsStorage indexOfObjectPassingTest:^BOOL(SPArtist *obj, NSUInteger i, BOOL *stop) {
            return [obj.identifier isEqualToString:artist.identifier];
        }];
        if (idx != NSNotFound) {
            [self.followedArtistsStorage removeObjectAtIndex:idx];
            followedNow = NO;
        } else {
            [self.followedArtistsStorage insertObject:artist atIndex:0];
            followedNow = YES;
        }
        [self saveToDisk];
    }
    [self syncFollowWithNeteaseIfSignedIn:artist.identifier follow:followedNow];
    [self postDidUpdate];
    return followedNow;
}

- (void)syncFollowWithNeteaseIfSignedIn:(NSString *)artistId follow:(BOOL)follow {
    SPNeteaseSession *session = [SPNeteaseSession shared];
    NSString *cookie = session.userCookie;
    if (cookie.length == 0 || artistId.length == 0) return;
    NSString *baseStr = [SPNeteaseSession baseURLString];
    NSURL *base = [NSURL URLWithString:baseStr];
    if (!base) return;
    SPHTTPClient *client = nil;
    @synchronized (self) {
        if (!self.syncHTTPClient || ![self.syncHTTPBaseURL isEqualToString:baseStr]) {
            self.syncHTTPBaseURL = baseStr;
            self.syncHTTPClient = [[SPHTTPClient alloc] initWithBaseURL:base];
        }
        client = self.syncHTTPClient;
    }
    [client GET:@"/artist/sub"
     parameters:@{@"id": artistId, @"t": follow ? @1 : @0}
         cookie:cookie
    bypassCache:YES
     completion:^(NSDictionary *json, NSError *err) {}];
}

#pragma mark - Saved Collections

- (BOOL)isCollectionSaved:(nullable NSString *)collectionId {
    if (collectionId.length == 0) return NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        return [self.savedCollectionIdsStorage containsObject:collectionId];
    }
}

- (BOOL)toggleSaveCollectionWithId:(NSString *)collectionId {
    if (collectionId.length == 0) return NO;
    BOOL savedNow = NO;
    @synchronized (self) {
        [self ensureScopeMatchesCurrentUserLocked];
        if ([self.savedCollectionIdsStorage containsObject:collectionId]) {
            [self.savedCollectionIdsStorage removeObject:collectionId];
            savedNow = NO;
        } else {
            [self.savedCollectionIdsStorage addObject:collectionId];
            savedNow = YES;
        }
        [self saveToDisk];
    }
    [self postDidUpdate];
    return savedNow;
}

@end
