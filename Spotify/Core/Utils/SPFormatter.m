//
//  SPFormatter.m
//  Spotify
//

#import "SPFormatter.h"

@implementation SPFormatter

+ (NSString *)timeString:(NSTimeInterval)seconds {
    if (isnan(seconds) || seconds < 0) seconds = 0;
    NSInteger total = (NSInteger)floor(seconds);
    NSInteger h = total / 3600, m = (total % 3600) / 60, s = total % 60;
    if (h > 0) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
    return [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
}

+ (NSString *)totalDurationString:(NSTimeInterval)seconds {
    NSInteger minutes = (NSInteger)round(seconds / 60.0);
    if (minutes >= 60) {
        return [NSString stringWithFormat:SPText(@"%ld 小时 %ld 分钟"), (long)(minutes / 60), (long)(minutes % 60)];
    }
    return [NSString stringWithFormat:SPText(@"%ld 分钟"), (long)MAX(minutes, 1)];
}

+ (NSString *)countString:(NSInteger)count {
    if ([SPLanguageCode() isEqual:@"en"]) {
        if (count >= 1000000000) return [NSString stringWithFormat:@"%.1fB", count / 1e9];
        if (count >= 1000000) return [NSString stringWithFormat:@"%.1fM", count / 1e6];
        if (count >= 1000) return [NSString stringWithFormat:@"%.1fK", count / 1e3];
    }
    if (count >= 100000000) return [NSString stringWithFormat:@"%.1f亿", count / 100000000.0];
    if (count >= 10000) return [NSString stringWithFormat:@"%.1f万", count / 10000.0];
    NSNumberFormatter *f = [NSNumberFormatter new];
    f.numberStyle = NSNumberFormatterDecimalStyle;
    return [f stringFromNumber:@(count)] ?: @"0";
}

+ (NSString *)greeting {
    NSInteger hour = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
    if (hour >= 5 && hour < 12) return SPText(@"早上好");
    if (hour >= 12 && hour < 18) return SPText(@"下午好");
    return SPText(@"晚上好");
}

+ (NSDateFormatter *)monthDayDisplayFormatter {
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.locale = [NSLocale localeWithLocaleIdentifier:SPLanguageCode()];
    fmt.calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    fmt.dateFormat = SPText(@"M月d日");
    return fmt;
}

@end
