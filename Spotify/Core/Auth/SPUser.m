//
//  SPUser.m
//  Spotify
//

#import "SPUser.h"

@implementation SPUser

- (NSString *)avatarInitial {
    NSString *source = self.nickname.length > 0 ? self.nickname : self.account;
    if (source.length == 0) return @"S";
    NSRange firstRange = [source rangeOfComposedCharacterSequenceAtIndex:0];
    NSString *first = [source substringWithRange:firstRange];
    return first.uppercaseString;
}

- (NSString *)displayHandle {
    NSString *raw = [self.account stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    if (raw.length == 0) return @"";
    if ([raw.lowercaseString hasSuffix:@"@spotify.local"]) {
        NSString *prefix = [raw substringToIndex:(raw.length - @"@spotify.local".length)];
        return prefix.length > 0 ? [NSString stringWithFormat:@"@%@", prefix] : @"";
    }
    if (![raw containsString:@"@"]) {
        return [NSString stringWithFormat:@"@%@", raw];
    }
    return raw;
}

@end
