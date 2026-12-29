//
//  SPArtist.m
//  Spotify
//

#import "SPArtist.h"

@implementation SPArtist

- (SPMediaType)mediaType { return SPMediaTypeArtist; }
- (NSString *)title { return self.name ?: @""; }
- (NSString *)subtitle { return NSLocalizedString(@"艺人", nil); }
- (UIColor *)themeColor { return nil; }

@end
