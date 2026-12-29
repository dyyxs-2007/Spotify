//
//  SPNeteaseMusicSource.m
//  Spotify
//

#import "SPNeteaseMusicSource.h"
#import "SPHTTPClient.h"
#import "SPNeteaseSession.h"
#import "SPNeteaseParser.h"

@interface SPNeteaseMusicSource ()
@property (nonatomic, strong) SPHTTPClient *client;
@end

@implementation SPNeteaseMusicSource

- (instancetype)init {
    return [self initWithBaseURLString:[SPNeteaseSession baseURLString]];
}

- (instancetype)initWithBaseURLString:(NSString *)baseURLString {
    if (self = [super init]) {
        NSURL *url = [NSURL URLWithString:baseURLString] ?: [NSURL URLWithString:SPNeteaseDefaultBaseURL];
        _client = [[SPHTTPClient alloc] initWithBaseURL:url];
    }
    return self;
}

- (NSString *)sourceName {
    NSString *host = self.client.baseURL.host;
    NSNumber *port = self.client.baseURL.port;
    NSString *display = host.length > 0
        ? (port ? [NSString stringWithFormat:@"%@:%@", host, port] : host)
        : @"music.api.yezau.com";
    return [NSString stringWithFormat:NSLocalizedString(@"网易云音乐 API (%@)", nil), display];
}

- (NSError *)musicErrorFrom:(nullable NSError *)error fallbackCode:(SPMusicErrorCode)code fallbackMessage:(NSString *)message {
    if (!error) {
        return [NSError errorWithDomain:SPMusicErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey: message}];
    }
    return [NSError errorWithDomain:SPMusicErrorDomain
                               code:(error.code == 451 ? SPMusicErrorNoCopyright : code)
                           userInfo:@{NSLocalizedDescriptionKey: error.localizedDescription ?: message}];
}

#pragma mark - Home Sections

- (void)fetchHomeSectionsWithCompletion:(void (^)(NSArray<SPHomeSection *> *, NSError *))completion {
    [self fetchHomeSectionsForCategory:SPHomeCategoryAll completion:completion];
}

- (void)fetchHomeSectionsForCategory:(SPHomeCategory)category
                          completion:(void (^)(NSArray<SPHomeSection *> *, NSError *))completion {
    if (category == SPHomeCategoryMusic) {
        [self fetchMusicHomeSectionsWithCompletion:completion];
        return;
    }
    if (category == SPHomeCategoryPodcast) {
        [self fetchPodcastHomeSectionsWithCompletion:completion];
        return;
    }
    [self fetchAllHomeSectionsWithCompletion:completion];
}

- (void)fetchAllHomeSectionsWithCompletion:(void (^)(NSArray<SPHomeSection *> *, NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        __block NSArray<SPPlaylist *> *toplists = @[];
        __block NSArray<SPPlaylist *> *personalized = @[];
        __block NSArray<SPPlaylist *> *hotPlaylists = @[];
        __block NSArray<SPPlaylist *> *podcasts = @[];
        __block NSArray<SPAlbum *> *newestAlbums = @[];
        __block NSArray<SPArtist *> *topArtists = @[];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/toplist" parameters:nil cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) toplists = [SPNeteaseParser playlistsFromArray:json[@"list"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/personalized" parameters:@{@"limit": @14} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) personalized = [SPNeteaseParser playlistsFromArray:json[@"result"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/hot" parameters:@{@"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) podcasts = [SPNeteaseParser podcastRadiosFromArray:json[@"djRadios"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/playlist" parameters:@{@"order": @"hot", @"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) hotPlaylists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/album/newest" parameters:nil cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) newestAlbums = [SPNeteaseParser albumsFromArray:json[@"albums"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/artists" parameters:@{@"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) topArtists = [SPNeteaseParser artistsFromArray:json[@"artists"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<SPHomeSection *> *sections = [NSMutableArray array];

            NSMutableArray<id<SPMediaItem>> *shortcuts = [NSMutableArray array];
            NSUInteger persHead = MIN((NSUInteger)6, personalized.count);
            for (NSUInteger i = 0; i < persHead && shortcuts.count < 8; i++) [shortcuts addObject:personalized[i]];
            NSUInteger hotHead = MIN((NSUInteger)2, hotPlaylists.count);
            for (NSUInteger i = 0; i < hotHead && shortcuts.count < 8; i++) [shortcuts addObject:hotPlaylists[i]];
            for (NSUInteger i = 0; i < toplists.count && shortcuts.count < 8; i++) [shortcuts addObject:toplists[i]];
            if (shortcuts.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = @"";
                sec.style = SPHomeSectionStyleShortcut;
                sec.items = shortcuts;
                [sections addObject:sec];
            }

            if (personalized.count > persHead) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"为你推荐", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = [personalized subarrayWithRange:NSMakeRange(persHead, MIN((NSUInteger)10, personalized.count - persHead))];
                [sections addObject:sec];
            }

            if (podcasts.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"精选播客电台", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = podcasts;
                [sections addObject:sec];
            }

            if (hotPlaylists.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"热门精选歌单", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = hotPlaylists;
                [sections addObject:sec];
            }

            if (newestAlbums.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"最新发行专辑", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = [newestAlbums subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)10, newestAlbums.count))];
                [sections addObject:sec];
            }

            if (topArtists.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"热门艺人", nil);
                sec.style = SPHomeSectionStyleArtist;
                sec.items = topArtists;
                [sections addObject:sec];
            }

            if (sections.count == 0) {
                completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载网易云首页失败", nil)]);
            } else {
                completion(sections, nil);
            }
        });
    }];
}

- (void)fetchMusicHomeSectionsWithCompletion:(void (^)(NSArray<SPHomeSection *> *, NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        __block NSArray<SPPlaylist *> *hqPlaylists = @[];
        __block NSArray<SPAlbum *> *newAlbums = @[];
        __block NSArray<SPPlaylist *> *cnPlaylists = @[];
        __block NSArray<SPArtist *> *musicArtists = @[];
        __block NSArray<SPPlaylist *> *westernPlaylists = @[];
        __block NSArray<SPPlaylist *> *rockPlaylists = @[];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/playlist/highquality" parameters:@{@"limit": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) hqPlaylists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/album/new" parameters:@{@"area": @"ALL", @"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) newAlbums = [SPNeteaseParser albumsFromArray:json[@"albums"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/playlist" parameters:@{@"cat": @"华语", @"order": @"hot", @"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) cnPlaylists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/artists" parameters:@{@"limit": @10, @"offset": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) musicArtists = [SPNeteaseParser artistsFromArray:json[@"artists"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/playlist" parameters:@{@"cat": @"欧美", @"order": @"hot", @"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) westernPlaylists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/playlist" parameters:@{@"cat": @"摇滚", @"order": @"hot", @"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) rockPlaylists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<SPHomeSection *> *sections = [NSMutableArray array];
            if (hqPlaylists.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = @"";
                sec.style = SPHomeSectionStyleShortcut;
                sec.items = hqPlaylists;
                [sections addObject:sec];
            }
            if (newAlbums.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"新碟首发", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = newAlbums;
                [sections addObject:sec];
            }
            if (cnPlaylists.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"华语精选歌单", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = cnPlaylists;
                [sections addObject:sec];
            }
            if (musicArtists.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"实力音乐人", nil);
                sec.style = SPHomeSectionStyleArtist;
                sec.items = musicArtists;
                [sections addObject:sec];
            }
            if (westernPlaylists.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"欧美流行热榜", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = westernPlaylists;
                [sections addObject:sec];
            }
            if (rockPlaylists.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"摇滚与现场", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = rockPlaylists;
                [sections addObject:sec];
            }
            if (sections.count == 0) {
                completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载音乐专区失败", nil)]);
            } else {
                completion(sections, nil);
            }
        });
    }];
}

- (void)fetchPodcastHomeSectionsWithCompletion:(void (^)(NSArray<SPHomeSection *> *, NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        __block NSArray<SPPlaylist *> *hotHead = @[];
        __block NSArray<SPPlaylist *> *toplistRadios = @[];
        __block NSArray<SPPlaylist *> *personalizedRadios = @[];
        __block NSArray<SPPlaylist *> *editorRadios = @[];
        __block NSArray<SPPlaylist *> *moreHotRadios = @[];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/hot" parameters:@{@"limit": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) hotHead = [SPNeteaseParser podcastRadiosFromArray:json[@"djRadios"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/toplist" parameters:@{@"type": @"hot", @"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) toplistRadios = [SPNeteaseParser podcastRadiosFromArray:json[@"toplist"]];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/personalize/recommend" parameters:@{@"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) personalizedRadios = [SPNeteaseParser podcastRadiosFromArray:json[@"data"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/recommend" parameters:nil cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) editorRadios = [SPNeteaseParser podcastRadiosFromArray:json[@"djRadios"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/hot" parameters:@{@"limit": @10, @"offset": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) moreHotRadios = [SPNeteaseParser podcastRadiosFromArray:json[@"djRadios"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<SPHomeSection *> *sections = [NSMutableArray array];
            if (hotHead.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = @"";
                sec.style = SPHomeSectionStyleShortcut;
                sec.items = hotHead;
                [sections addObject:sec];
            }
            if (toplistRadios.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"热门播客榜", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = toplistRadios;
                [sections addObject:sec];
            }
            if (personalizedRadios.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"个性播客推荐", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = personalizedRadios;
                [sections addObject:sec];
            }
            if (editorRadios.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"编辑严选电台", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = editorRadios;
                [sections addObject:sec];
            }
            if (moreHotRadios.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = NSLocalizedString(@"人气声音电台", nil);
                sec.style = SPHomeSectionStyleCard;
                sec.items = moreHotRadios;
                [sections addObject:sec];
            }
            if (sections.count == 0) {
                completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载播客电台失败", nil)]);
            } else {
                completion(sections, nil);
            }
        });
    }];
}

- (void)fetchHomeMoreSectionsForPage:(NSInteger)page
                          completion:(void (^)(NSArray<SPHomeSection *> *, BOOL, NSError *))completion {
    [self fetchHomeMoreSectionsForCategory:SPHomeCategoryAll page:page completion:completion];
}

- (void)fetchHomeMoreSectionsForCategory:(SPHomeCategory)category
                                    page:(NSInteger)page
                              completion:(void (^)(NSArray<SPHomeSection *> *, BOOL, NSError *))completion {
    if (category == SPHomeCategoryPodcast) {
        [self fetchPodcastMoreSectionsForPage:page completion:completion];
        return;
    }
    if (category == SPHomeCategoryMusic) {
        [self fetchMusicMoreSectionsForPage:page completion:completion];
        return;
    }
    if (page < 1 || page > 6) {
        completion(@[], NO, nil);
        return;
    }

    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(@[], NO, nil);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        NSMutableArray<SPHomeSection *> *slots = [NSMutableArray arrayWithObjects:NSNull.null, NSNull.null, NSNull.null, nil];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        void (^loadPlaylistCat)(NSInteger, NSString *, NSString *) = ^(NSInteger idx, NSString *title, NSString *cat) {
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/top/playlist"
                        parameters:@{@"cat": cat, @"order": @"hot", @"limit": @10}
                            cookie:cookie
                       bypassCache:NO
                        completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPPlaylist *> *pls = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
                if (pls.count > 0) {
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = title;
                    sec.style = SPHomeSectionStyleCard;
                    sec.items = pls;
                    @synchronized (slots) { slots[idx] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        };

        if (page == 1) {
            loadPlaylistCat(0, NSLocalizedString(@"华语金曲精选", nil), @"华语");
            loadPlaylistCat(1, NSLocalizedString(@"流行风向标", nil), @"流行");
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/toplist" parameters:nil cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPPlaylist *> *tops = [SPNeteaseParser playlistsFromArray:json[@"list"]];
                if (tops.count > 4) {
                    NSRange range = NSMakeRange(4, MIN((NSUInteger)10, tops.count - 4));
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = NSLocalizedString(@"官方热门榜单", nil);
                    sec.style = SPHomeSectionStyleCard;
                    sec.items = [tops subarrayWithRange:range];
                    @synchronized (slots) { slots[2] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        } else if (page == 2) {
            loadPlaylistCat(0, NSLocalizedString(@"摇滚与现场能量", nil), @"摇滚");
            loadPlaylistCat(1, NSLocalizedString(@"民谣与温柔时刻", nil), @"民谣");
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/top/artists" parameters:@{@"limit": @10, @"offset": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPArtist *> *artists = [SPNeteaseParser artistsFromArray:json[@"artists"]];
                if (artists.count > 0) {
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = NSLocalizedString(@"更多实力艺人", nil);
                    sec.style = SPHomeSectionStyleArtist;
                    sec.items = artists;
                    @synchronized (slots) { slots[2] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        } else if (page == 3) {
            loadPlaylistCat(0, NSLocalizedString(@"电子节拍空间", nil), @"电子");
            loadPlaylistCat(1, NSLocalizedString(@"轻音乐与专注", nil), @"轻音乐");
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/album/new" parameters:@{@"limit": @10, @"offset": @0} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPAlbum *> *albums = [SPNeteaseParser albumsFromArray:json[@"albums"]];
                if (albums.count > 0) {
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = NSLocalizedString(@"新碟上架速递", nil);
                    sec.style = SPHomeSectionStyleCard;
                    sec.items = albums;
                    @synchronized (slots) { slots[2] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        } else if (page == 4) {
            loadPlaylistCat(0, NSLocalizedString(@"欧美流行精选", nil), @"欧美");
            loadPlaylistCat(1, NSLocalizedString(@"影视原声与配乐", nil), @"影视原声");
            loadPlaylistCat(2, NSLocalizedString(@"独立与另类声浪", nil), @"另类/独立");
        } else if (page == 5) {
            loadPlaylistCat(0, NSLocalizedString(@"ACG 与二次元", nil), @"ACG");
            loadPlaylistCat(1, NSLocalizedString(@"说唱与街头节拍", nil), @"说唱");
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/top/artists" parameters:@{@"limit": @10, @"offset": @20} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPArtist *> *artists = [SPNeteaseParser artistsFromArray:json[@"artists"]];
                if (artists.count > 0) {
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = NSLocalizedString(@"人气歌手榜", nil);
                    sec.style = SPHomeSectionStyleArtist;
                    sec.items = artists;
                    @synchronized (slots) { slots[2] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        } else {
            loadPlaylistCat(0, NSLocalizedString(@"治愈系歌单", nil), @"治愈");
            loadPlaylistCat(1, NSLocalizedString(@"夜晚与微醺", nil), @"夜晚");
            loadPlaylistCat(2, NSLocalizedString(@"运动与燃脂", nil), @"运动");
        }

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<SPHomeSection *> *result = [NSMutableArray array];
            for (id obj in slots) {
                if ([obj isKindOfClass:SPHomeSection.class]) {
                    [result addObject:(SPHomeSection *)obj];
                }
            }
            BOOL hasMore = (page < 6);
            if (result.count == 0 && lastError) {
                completion(nil, hasMore, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载更多精选内容失败", nil)]);
            } else {
                completion(result, hasMore, nil);
            }
        });
    }];
}

- (void)fetchMusicMoreSectionsForPage:(NSInteger)page
                           completion:(void (^)(NSArray<SPHomeSection *> *, BOOL, NSError *))completion {
    if (page < 1 || page > 4) {
        completion(@[], NO, nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(@[], NO, nil);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        NSMutableArray *slots = [NSMutableArray arrayWithObjects:NSNull.null, NSNull.null, nil];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        void (^loadCat)(NSInteger, NSString *, NSString *) = ^(NSInteger idx, NSString *title, NSString *cat) {
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/top/playlist" parameters:@{@"cat": cat, @"order": @"hot", @"limit": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPPlaylist *> *pls = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
                if (pls.count > 0) {
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = title;
                    sec.style = SPHomeSectionStyleCard;
                    sec.items = pls;
                    @synchronized (slots) { slots[idx] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        };

        if (page == 1) {
            loadCat(0, NSLocalizedString(@"民谣与木吉他", nil), @"民谣");
            loadCat(1, NSLocalizedString(@"电子节拍空间", nil), @"电子");
        } else if (page == 2) {
            loadCat(0, NSLocalizedString(@"说唱与节奏律动", nil), @"说唱");
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/album/new" parameters:@{@"area": @"ALL", @"limit": @10, @"offset": @10} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPAlbum *> *albums = [SPNeteaseParser albumsFromArray:json[@"albums"]];
                if (albums.count > 0) {
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = NSLocalizedString(@"全球新碟速递", nil);
                    sec.style = SPHomeSectionStyleCard;
                    sec.items = albums;
                    @synchronized (slots) { slots[1] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        } else if (page == 3) {
            loadCat(0, NSLocalizedString(@"古典与器乐演奏", nil), @"古典");
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/top/artists" parameters:@{@"limit": @10, @"offset": @16} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPArtist *> *artists = [SPNeteaseParser artistsFromArray:json[@"artists"]];
                if (artists.count > 0) {
                    SPHomeSection *sec = [SPHomeSection new];
                    sec.title = NSLocalizedString(@"人气音乐人", nil);
                    sec.style = SPHomeSectionStyleArtist;
                    sec.items = artists;
                    @synchronized (slots) { slots[1] = sec; }
                } else {
                    recordError(err);
                }
                dispatch_group_leave(group);
            }];
        } else {
            loadCat(0, NSLocalizedString(@"轻音乐与放松", nil), @"轻音乐");
            loadCat(1, NSLocalizedString(@"古风国韵精选", nil), @"古风");
        }

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<SPHomeSection *> *result = [NSMutableArray array];
            for (id obj in slots) {
                if ([obj isKindOfClass:SPHomeSection.class]) [result addObject:(SPHomeSection *)obj];
            }
            BOOL hasMore = (page < 4);
            if (result.count == 0 && lastError) {
                completion(nil, hasMore, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载更多音乐失败", nil)]);
            } else {
                completion(result, hasMore, nil);
            }
        });
    }];
}

- (void)fetchPodcastMoreSectionsForPage:(NSInteger)page
                             completion:(void (^)(NSArray<SPHomeSection *> *, BOOL, NSError *))completion {
    if (page < 1 || page > 2) {
        completion(@[], NO, nil);
        return;
    }
    NSInteger offset = (page == 1) ? 16 : 26;
    NSString *title = (page == 1) ? NSLocalizedString(@"深度播客探索", nil) : NSLocalizedString(@"更多精选电台", nil);
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(@[], NO, nil);
            return;
        }
        [strongSelf.client GET:@"/dj/hot"
                  parameters:@{@"limit": @10, @"offset": @(offset)}
                      cookie:cookie
                 bypassCache:NO
                  completion:^(NSDictionary *json, NSError *err) {
            NSArray<SPPlaylist *> *radios = [SPNeteaseParser podcastRadiosFromArray:json[@"djRadios"]];
            BOOL hasMore = (page < 2 && radios.count > 0);
            if (radios.count > 0) {
                SPHomeSection *sec = [SPHomeSection new];
                sec.title = title;
                sec.style = SPHomeSectionStyleCard;
                sec.items = radios;
                completion(@[sec], hasMore, nil);
            } else if (err) {
                completion(nil, hasMore, [weakSelf musicErrorFrom:err fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载更多播客失败", nil)]);
            } else {
                completion(@[], NO, nil);
            }
        }];
    }];
}

#pragma mark - Search Categories

- (void)fetchSearchCategoriesWithCompletion:(void (^)(NSArray<SPSearchCategory *> *, NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        __block NSArray *rawTags = @[];
        __block NSMutableArray<NSString *> *covers = [NSMutableArray array];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/playlist/hot" parameters:nil cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) rawTags = [SPNeteaseParser arrayValue:json[@"tags"]] ?: @[];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/playlist/highquality" parameters:@{@"limit": @12} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            NSArray<SPPlaylist *> *lists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
            for (SPPlaylist *pl in lists) {
                if (pl.coverURL.length > 0) [covers addObject:pl.coverURL];
            }
            dispatch_group_leave(group);
        }];

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSArray<SPSearchCategory *> *cats = [SPNeteaseParser categoriesFromHotTags:rawTags coverURLs:covers];
            if (cats.count == 0) {
                completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载分类失败", nil)]);
            } else {
                completion(cats, nil);
            }
        });
    }];
}

#pragma mark - Search (1018 Comprehensive + Cloudsearch Fallback)

- (void)searchWithKeyword:(NSString *)keyword completion:(void (^)(SPSearchResult *, NSError *))completion {
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) {
        completion([SPSearchResult new], nil);
        return;
    }

    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        [strongSelf.client GET:@"/search"
                  parameters:@{@"keywords": trimmed, @"type": @1018}
                      cookie:cookie
                 bypassCache:NO
                  completion:^(NSDictionary *json, NSError *error) {
            NSDictionary *res = [SPNeteaseParser dictValue:json[@"result"]];
            SPSearchResult *parsed = [SPSearchResult new];
            parsed.keyword = trimmed;

            NSDictionary *songBox = [SPNeteaseParser dictValue:res[@"song"]];
            NSDictionary *artistBox = [SPNeteaseParser dictValue:res[@"artist"]];
            NSDictionary *albumBox = [SPNeteaseParser dictValue:res[@"album"]];
            NSDictionary *plBox = [SPNeteaseParser dictValue:res[@"playList"]];

            parsed.tracks = [SPNeteaseParser tracksFromArray:songBox[@"songs"] fallbackAlbum:nil];
            parsed.artists = [SPNeteaseParser artistsFromArray:artistBox[@"artists"]];
            parsed.albums = [SPNeteaseParser albumsFromArray:albumBox[@"albums"]];
            parsed.playlists = [SPNeteaseParser playlistsFromArray:plBox[@"playLists"]];

            if (!error && !parsed.isEmpty) {
                completion(parsed, nil);
                return;
            }
            [weakSelf fallbackCloudSearchWithKeyword:trimmed cookie:cookie completion:completion];
        }];
    }];
}

- (void)fallbackCloudSearchWithKeyword:(NSString *)keyword
                                cookie:(nullable NSString *)cookie
                            completion:(void (^)(SPSearchResult *, NSError *))completion {
    dispatch_group_t group = dispatch_group_create();
    SPSearchResult *result = [SPSearchResult new];
    result.keyword = keyword;
    __block NSError *lastError = nil;
    void (^recordError)(NSError *) = ^(NSError *err) {
        if (!err) return;
        @synchronized (group) { if (!lastError) lastError = err; }
    };

    dispatch_group_enter(group);
    [self.client GET:@"/cloudsearch" parameters:@{@"keywords": keyword, @"type": @1, @"limit": @20} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
        NSDictionary *r = [SPNeteaseParser dictValue:json[@"result"]];
        if (r) result.tracks = [SPNeteaseParser tracksFromArray:r[@"songs"] fallbackAlbum:nil];
        else recordError(err);
        dispatch_group_leave(group);
    }];

    dispatch_group_enter(group);
    [self.client GET:@"/cloudsearch" parameters:@{@"keywords": keyword, @"type": @100, @"limit": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
        NSDictionary *r = [SPNeteaseParser dictValue:json[@"result"]];
        if (r) result.artists = [SPNeteaseParser artistsFromArray:r[@"artists"]];
        dispatch_group_leave(group);
    }];

    dispatch_group_enter(group);
    [self.client GET:@"/cloudsearch" parameters:@{@"keywords": keyword, @"type": @10, @"limit": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
        NSDictionary *r = [SPNeteaseParser dictValue:json[@"result"]];
        if (r) result.albums = [SPNeteaseParser albumsFromArray:r[@"albums"]];
        dispatch_group_leave(group);
    }];

    dispatch_group_enter(group);
    [self.client GET:@"/cloudsearch" parameters:@{@"keywords": keyword, @"type": @1000, @"limit": @8} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
        NSDictionary *r = [SPNeteaseParser dictValue:json[@"result"]];
        if (r) result.playlists = [SPNeteaseParser playlistsFromArray:r[@"playlists"]];
        dispatch_group_leave(group);
    }];

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (result.isEmpty && lastError) {
            completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"搜索失败", nil)]);
        } else {
            completion(result, nil);
        }
    });
}

#pragma mark - Playlist / Album / Artist Detail

- (void)fetchPlaylistWithId:(NSString *)playlistId completion:(void (^)(SPPlaylist *, NSError *))completion {
    if (playlistId.length == 0) {
        completion(nil, [self musicErrorFrom:nil fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"歌单 ID 无效", nil)]);
        return;
    }
    if ([playlistId hasPrefix:@"dj:"]) {
        [self fetchPodcastRadioWithId:[playlistId substringFromIndex:3] completion:completion];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        __block SPPlaylist *detailPl = nil;
        __block NSArray<SPTrack *> *fullTracks = @[];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/playlist/detail" parameters:@{@"id": playlistId} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            detailPl = [SPNeteaseParser playlistFromJSON:[SPNeteaseParser dictValue:json[@"playlist"]]];
            if (!detailPl) recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/playlist/track/all" parameters:@{@"id": playlistId, @"limit": @50, @"offset": @0} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) {
                fullTracks = [SPNeteaseParser tracksFromArray:json[@"songs"] fallbackAlbum:nil];
            } else {
                recordError(err);
            }
            dispatch_group_leave(group);
        }];

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (!detailPl && fullTracks.count > 0) {
                detailPl = [SPPlaylist new];
                detailPl.identifier = playlistId;
                detailPl.name = NSLocalizedString(@"歌单", nil);
            }
            if (!detailPl) {
                completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"歌单加载失败", nil)]);
                return;
            }
            if (fullTracks.count > 0) {
                detailPl.tracks = fullTracks;
            }
            completion(detailPl, nil);
        });
    }];
}

- (void)fetchPodcastRadioWithId:(NSString *)radioId completion:(void (^)(SPPlaylist *, NSError *))completion {
    if (radioId.length == 0) {
        completion(nil, [self musicErrorFrom:nil fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"播客 ID 无效", nil)]);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        __block SPPlaylist *radio = nil;
        __block NSArray *rawPrograms = @[];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/detail" parameters:@{@"rid": radioId} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            radio = [SPNeteaseParser podcastRadioFromJSON:[SPNeteaseParser dictValue:json[@"data"]]];
            if (!radio) recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/dj/program" parameters:@{@"rid": radioId, @"limit": @30, @"offset": @0} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            NSArray *arr = [SPNeteaseParser arrayValue:json[@"programs"]];
            if (arr) rawPrograms = arr;
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (!radio && rawPrograms.count > 0) {
                NSDictionary *firstProg = [SPNeteaseParser dictValue:rawPrograms.firstObject];
                radio = [SPNeteaseParser podcastRadioFromJSON:[SPNeteaseParser dictValue:firstProg[@"radio"]]];
                if (!radio) {
                    radio = [SPPlaylist new];
                    radio.identifier = [@"dj:" stringByAppendingString:radioId];
                    radio.name = NSLocalizedString(@"精选播客", nil);
                }
            }
            if (!radio) {
                completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"播客加载失败", nil)]);
                return;
            }
            radio.tracks = [SPNeteaseParser podcastEpisodesFromArray:rawPrograms fallbackRadio:radio];
            completion(radio, nil);
        });
    }];
}

- (void)fetchAlbumWithId:(NSString *)albumId completion:(void (^)(SPAlbum *, NSError *))completion {
    if (albumId.length == 0) {
        completion(nil, [self musicErrorFrom:nil fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"专辑 ID 无效", nil)]);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        [strongSelf.client GET:@"/album" parameters:@{@"id": albumId} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            SPAlbum *album = [SPNeteaseParser albumFromJSON:[SPNeteaseParser dictValue:json[@"album"]]];
            if (!album) {
                completion(nil, [weakSelf musicErrorFrom:err fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"专辑加载失败", nil)]);
                return;
            }
            album.tracks = [SPNeteaseParser tracksFromArray:json[@"songs"] fallbackAlbum:album];
            completion(album, nil);
        }];
    }];
}

- (void)fetchArtistTopTracksWithId:(NSString *)artistId
                        completion:(void (^)(SPArtist *, NSArray<SPTrack *> *, NSError *))completion {
    if (artistId.length == 0) {
        completion(nil, nil, [self musicErrorFrom:nil fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"艺人 ID 无效", nil)]);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        [strongSelf.client GET:@"/artists" parameters:@{@"id": artistId} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            SPArtist *artist = [SPNeteaseParser artistFromJSON:[SPNeteaseParser dictValue:json[@"artist"]]];
            NSArray<SPTrack *> *tracks = [SPNeteaseParser tracksFromArray:json[@"hotSongs"] fallbackAlbum:nil];
            if (!artist && tracks.count == 0) {
                completion(nil, nil, [weakSelf musicErrorFrom:err fallbackCode:SPMusicErrorNotFound fallbackMessage:NSLocalizedString(@"歌手详情加载失败", nil)]);
                return;
            }
            completion(artist, tracks, nil);
        }];
    }];
}

#pragma mark - Library

- (void)fetchLibraryItemsWithCompletion:(void (^)(NSArray<id<SPMediaItem>> *, NSError *))completion {
    __weak typeof(self) weakSelf = self;
    SPNeteaseSession *session = [SPNeteaseSession shared];
    [session ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        dispatch_group_t group = dispatch_group_create();
        __block NSArray<SPPlaylist *> *playlists = @[];
        __block NSArray<SPPlaylist *> *extraPlaylists = @[];
        __block NSArray<SPAlbum *> *albums = @[];
        __block NSArray<SPArtist *> *artists = @[];
        __block NSError *lastError = nil;
        void (^recordError)(NSError *) = ^(NSError *err) {
            if (!err) return;
            @synchronized (group) { if (!lastError) lastError = err; }
        };

        NSString *uid = session.userId;
        NSString *userCookie = session.userCookie;
        if (uid.length > 0 && userCookie.length > 0) {
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/user/playlist"
                        parameters:@{@"uid": uid, @"limit": @20}
                            cookie:userCookie
                       bypassCache:YES
                        completion:^(NSDictionary *json, NSError *err) {
                if (json) playlists = [SPNeteaseParser playlistsFromArray:json[@"playlist"]];
                else recordError(err);
                dispatch_group_leave(group);
            }];
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/top/playlist/highquality" parameters:@{@"limit": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                if (json) extraPlaylists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
                dispatch_group_leave(group);
            }];
        } else {
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/top/playlist/highquality" parameters:@{@"limit": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                if (json) playlists = [SPNeteaseParser playlistsFromArray:json[@"playlists"]];
                else recordError(err);
                dispatch_group_leave(group);
            }];
            dispatch_group_enter(group);
            [strongSelf.client GET:@"/toplist" parameters:nil cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
                NSArray<SPPlaylist *> *tops = [SPNeteaseParser playlistsFromArray:json[@"list"]];
                if (tops.count > 0) {
                    extraPlaylists = [tops subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)4, tops.count))];
                }
                dispatch_group_leave(group);
            }];
        }

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/album/newest" parameters:nil cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            NSArray<SPAlbum *> *arr = [SPNeteaseParser albumsFromArray:json[@"albums"]];
            if (arr.count > 0) albums = [arr subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)6, arr.count))];
            else recordError(err);
            dispatch_group_leave(group);
        }];

        dispatch_group_enter(group);
        [strongSelf.client GET:@"/top/artists" parameters:@{@"limit": @6} cookie:cookie bypassCache:NO completion:^(NSDictionary *json, NSError *err) {
            if (json) artists = [SPNeteaseParser artistsFromArray:json[@"artists"]];
            dispatch_group_leave(group);
        }];

        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<id<SPMediaItem>> *merged = [NSMutableArray array];
            [merged addObjectsFromArray:playlists];
            [merged addObjectsFromArray:extraPlaylists];
            [merged addObjectsFromArray:albums];
            [merged addObjectsFromArray:artists];
            if (merged.count == 0) {
                completion(nil, [weakSelf musicErrorFrom:lastError fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载音乐库失败", nil)]);
            } else {
                completion(merged, nil);
            }
        });
    }];
}

#pragma mark - Playable URL

- (void)fetchPlayURLForTrack:(SPTrack *)track completion:(void (^)(NSURL *, NSError *))completion {
    if (track.identifier.length == 0) {
        completion(nil, [self musicErrorFrom:nil fallbackCode:SPMusicErrorNoCopyright fallbackMessage:NSLocalizedString(@"歌曲 ID 无效", nil)]);
        return;
    }

    // 仅在用户主动扫码登录网易云时携带 userCookie；未登录网易云时优先不带降级匿名 Cookie，
    // 避免服务端被低权限 MUSIC_A 覆盖导致 VIP/受限曲目返回 404（0 秒无法播放）
    NSString *userCookie = [SPNeteaseSession shared].userCookie;
    [self requestPlayURLForTrack:track cookie:(userCookie.length > 0 ? userCookie : nil) allowCookielessFallback:(userCookie.length > 0) completion:completion];
}

- (void)requestPlayURLForTrack:(SPTrack *)track
                        cookie:(nullable NSString *)cookie
         allowCookielessFallback:(BOOL)allowCookielessFallback
                    completion:(void (^)(NSURL *, NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [self.client POST:@"/song/url/v1"
           parameters:@{@"id": track.identifier, @"level": @"standard"}
               cookie:cookie
           completion:^(NSDictionary *json, NSError *error) {
        __strong typeof(weakSelf) innerSelf = weakSelf;
        if (!innerSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        NSURL *resolved = [innerSelf extractURLFromSongURLPayload:json];
        if (resolved) {
            completion(resolved, nil);
            return;
        }
        if (allowCookielessFallback && cookie.length > 0) {
            [innerSelf requestPlayURLForTrack:track cookie:nil allowCookielessFallback:NO completion:completion];
            return;
        }
        [innerSelf fallbackLegacySongURLForTrack:track cookie:nil primaryError:error completion:completion];
    }];
}

- (void)fallbackLegacySongURLForTrack:(SPTrack *)track
                               cookie:(nullable NSString *)cookie
                         primaryError:(nullable NSError *)primaryError
                           completion:(void (^)(NSURL *, NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [self.client POST:@"/song/url"
           parameters:@{@"id": track.identifier, @"br": @320000}
               cookie:cookie
           completion:^(NSDictionary *fallbackJson, NSError *fallbackErr) {
        __strong typeof(weakSelf) finalSelf = weakSelf;
        NSURL *fallbackURL = [finalSelf extractURLFromSongURLPayload:fallbackJson];
        if (fallbackURL) {
            completion(fallbackURL, nil);
        } else {
            NSString *tip = ([SPNeteaseSession shared].userCookie.length == 0)
                ? NSLocalizedString(@"该歌曲版权受限（可在设置扫码登录网易云解锁完整曲库）", nil)
                : NSLocalizedString(@"该歌曲暂无播放版权", nil);
            NSError *outErr = finalSelf
                ? [finalSelf musicErrorFrom:(fallbackErr ?: primaryError) fallbackCode:SPMusicErrorNoCopyright fallbackMessage:tip]
                : [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNoCopyright userInfo:@{NSLocalizedDescriptionKey: tip}];
            completion(nil, outErr);
        }
    }];
}

- (nullable NSURL *)extractURLFromSongURLPayload:(nullable NSDictionary *)json {
    NSArray *data = [SPNeteaseParser arrayValue:json[@"data"]];
    NSDictionary *first = [SPNeteaseParser dictValue:data.firstObject];
    NSString *urlStr = [SPNeteaseParser stringValue:first[@"url"]];
    return urlStr.length > 0 ? [NSURL URLWithString:urlStr] : nil;
}

#pragma mark - Lyrics

- (void)fetchLyricsForTrack:(SPTrack *)track completion:(void (^)(SPLyricDocument *, NSError *))completion {
    if (track.identifier.length == 0) {
        completion([SPLyricDocument parseLRC:nil translationLRC:nil], nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[SPNeteaseSession shared] ensureCookieWithClient:self.client completion:^(NSString *cookie) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(nil, [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"数据源已切换", nil)}]);
            return;
        }
        [strongSelf.client GET:@"/lyric"
                    parameters:@{@"id": track.identifier}
                        cookie:cookie
                   bypassCache:NO
                    completion:^(NSDictionary *json, NSError *error) {
            if (error || !json) {
                NSError *outErr = weakSelf
                    ? [weakSelf musicErrorFrom:error fallbackCode:SPMusicErrorNetwork fallbackMessage:NSLocalizedString(@"加载歌词失败", nil)]
                    : (error ?: [NSError errorWithDomain:SPMusicErrorDomain code:SPMusicErrorNetwork userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"加载歌词失败", nil)}]);
                completion(nil, outErr);
                return;
            }
            NSDictionary *lrcDict = [SPNeteaseParser dictValue:json[@"lrc"]];
            NSDictionary *tlyricDict = [SPNeteaseParser dictValue:json[@"tlyric"]];
            NSString *lrcText = [SPNeteaseParser stringValue:lrcDict[@"lyric"]];
            NSString *tlyricText = [SPNeteaseParser stringValue:tlyricDict[@"lyric"]];
            SPLyricDocument *doc = [SPLyricDocument parseLRC:lrcText translationLRC:tlyricText];
            id noLyricVal = json[@"nolyric"];
            BOOL noLyric = [noLyricVal respondsToSelector:@selector(boolValue)] && [noLyricVal boolValue];
            if (noLyric && doc.lines.count == 0) {
                doc.isInstrumental = YES;
            }
            completion(doc, nil);
        }];
    }];
}

@end
