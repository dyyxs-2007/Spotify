//
//  SPPlaylist.m
//  Spotify
//

#import "SPPlaylist.h"
#import "SPTrack.h"
#import <YYModel/YYModel.h>

NSString * const SPLikedSongsPlaylistId = @"liked";

@implementation SPPlaylist

+ (NSDictionary<NSString *, id> *)modelContainerPropertyGenericClass {
    return @{ @"tracks": SPTrack.class };
}

- (BOOL)isLikedSongs { return [self.identifier isEqualToString:SPLikedSongsPlaylistId]; }
- (BOOL)isPodcast { return [self.identifier hasPrefix:@"dj:"]; }

- (SPMediaType)mediaType { return SPMediaTypePlaylist; }
- (NSString *)title { return self.name ?: @""; }
- (NSString *)subtitle {
    if (self.isLikedSongs) return [NSString stringWithFormat:NSLocalizedString(@"歌单 · %lu 首歌曲", nil), (unsigned long)self.tracks.count];
    if (self.isPodcast) return self.creatorName.length ? [NSString stringWithFormat:NSLocalizedString(@"播客 · %@", nil), self.creatorName] : NSLocalizedString(@"播客电台", nil);
    if ([self.identifier hasPrefix:@"user_pl_"]) return [NSString stringWithFormat:NSLocalizedString(@"自建歌单 · %lu 首", nil), (unsigned long)self.tracks.count];
    return self.creatorName.length ? [NSString stringWithFormat:NSLocalizedString(@"歌单 · %@", nil), self.creatorName] : NSLocalizedString(@"歌单", nil);
}
- (UIColor *)themeColor { return [UIColor sp_colorWithHexString:self.colorHex]; }

@end
