#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSMutableDictionary<NSString *, NSNumber *> *LAAlignmentByLyric;
static char LAApplyingAlignmentKey;

static void LAInitializeState(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        LAAlignmentByLyric = [[NSMutableDictionary alloc] init];
    });
}

static NSUInteger LAConsumeDigits(NSString *text, NSUInteger *index, NSUInteger maximum) {
    NSUInteger count = 0;
    NSUInteger length = text.length;
    while (*index < length && count < maximum) {
        unichar character = [text characterAtIndex:*index];
        if (character < '0' || character > '9') break;
        (*index)++;
        count++;
    }
    return count;
}

static BOOL LAMatchTimestampAt(NSString *text, NSUInteger start, NSRange *matchedRange) {
    NSUInteger length = text.length;
    if (start >= length || [text characterAtIndex:start] != '[') return NO;

    NSUInteger cursor = start + 1;
    NSUInteger firstFieldDigits = LAConsumeDigits(text, &cursor, 3);
    if (firstFieldDigits == 0 || cursor >= length || [text characterAtIndex:cursor] != ':') return NO;
    cursor++;

    NSUInteger secondFieldDigits = LAConsumeDigits(text, &cursor, 2);
    if (secondFieldDigits == 0) return NO;

    if (cursor < length && [text characterAtIndex:cursor] == ':') {
        // Hours:minutes:seconds. The first field may contain one to three digits.
        cursor++;
        if (LAConsumeDigits(text, &cursor, 2) != 2) return NO;
    } else {
        // Minutes:seconds. Seconds must be exactly two digits.
        if (firstFieldDigits > 2 || secondFieldDigits != 2) return NO;
    }

    if (cursor < length && [text characterAtIndex:cursor] == '.') {
        cursor++;
        NSUInteger fractionDigits = LAConsumeDigits(text, &cursor, 3);
        if (fractionDigits == 0) return NO;
    }

    if (cursor >= length || [text characterAtIndex:cursor] != ']') return NO;
    if (matchedRange) *matchedRange = NSMakeRange(start, cursor - start + 1);
    return YES;
}

static NSString *LARemoveTimestamps(NSString *text, BOOL *foundTimestamp) {
    if (foundTimestamp) *foundTimestamp = NO;
    if (![text isKindOfClass:NSString.class]) return @"";

    NSMutableString *clean = [NSMutableString stringWithCapacity:text.length];
    NSUInteger segmentStart = 0;
    NSUInteger cursor = 0;
    NSUInteger length = text.length;

    while (cursor < length) {
        NSRange match = NSMakeRange(NSNotFound, 0);
        if ([text characterAtIndex:cursor] == '[' && LAMatchTimestampAt(text, cursor, &match)) {
            if (cursor > segmentStart) {
                [clean appendString:[text substringWithRange:NSMakeRange(segmentStart, cursor - segmentStart)]];
            }
            cursor = NSMaxRange(match);
            segmentStart = cursor;
            if (foundTimestamp) *foundTimestamp = YES;
            continue;
        }
        cursor++;
    }

    if (segmentStart < length) {
        [clean appendString:[text substringWithRange:NSMakeRange(segmentStart, length - segmentStart)]];
    }
    return clean;
}

static NSString *LANormalizedLyric(NSString *text, BOOL *foundTimestamp) {
    if (![text isKindOfClass:NSString.class]) {
        if (foundTimestamp) *foundTimestamp = NO;
        return @"";
    }

    NSString *withoutTimes = LARemoveTimestamps(text, foundTimestamp);
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *part in [withoutTimes componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (part.length) [words addObject:part];
    }
    return [words componentsJoinedByString:@" "];
}

static NSString *LAProcessLyrics(NSString *raw, BOOL resetWithoutDirectives) {
    if (![raw isKindOfClass:NSString.class]) return raw;
    LAInitializeState();

    NSArray<NSString *> *lines = [raw componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSMutableArray<NSString *> *cleanLines = [NSMutableArray arrayWithCapacity:lines.count];
    NSMutableDictionary<NSString *, NSNumber *> *nextAlignment = [NSMutableDictionary dictionary];
    NSTextAlignment currentAlignment = NSTextAlignmentCenter;
    BOOL hasDirective = NO;
    BOOL hasTimedLine = NO;

    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *lowercase = trimmed.lowercaseString;

        if ([lowercase isEqualToString:@"<left>"]) {
            currentAlignment = NSTextAlignmentLeft;
            hasDirective = YES;
            continue;
        }
        if ([lowercase isEqualToString:@"<right>"]) {
            currentAlignment = NSTextAlignmentRight;
            hasDirective = YES;
            continue;
        }
        if ([lowercase isEqualToString:@"<center>"]) {
            currentAlignment = NSTextAlignmentCenter;
            hasDirective = YES;
            continue;
        }

        BOOL hasTimestamp = NO;
        NSString *lyric = LANormalizedLyric(line, &hasTimestamp);
        if (hasTimestamp) {
            hasTimedLine = YES;
            if (lyric.length) nextAlignment[lyric] = @(currentAlignment);
        }
        [cleanLines addObject:line];
    }

    if (hasDirective || (resetWithoutDirectives && hasTimedLine)) {
        @synchronized (LAAlignmentByLyric) {
            [LAAlignmentByLyric removeAllObjects];
            [LAAlignmentByLyric addEntriesFromDictionary:nextAlignment];
        }
    }

    if (!hasDirective) return raw;
    return [cleanLines componentsJoinedByString:@"\n"];
}

static void LAApplyAlignment(UILabel *label) {
    if (!label || !label.text.length || [objc_getAssociatedObject(label, &LAApplyingAlignmentKey) boolValue]) return;
    LAInitializeState();

    NSString *key = LANormalizedLyric(label.text, NULL);
    if (!key.length) return;

    NSNumber *value = nil;
    @synchronized (LAAlignmentByLyric) {
        value = LAAlignmentByLyric[key];
    }
    if (!value) return;

    NSTextAlignment alignment = (NSTextAlignment)value.integerValue;
    if (label.textAlignment != alignment) label.textAlignment = alignment;

    NSAttributedString *attributed = label.attributedText;
    if (attributed.length) {
        NSMutableAttributedString *updated = [attributed mutableCopy];
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.alignment = alignment;
        [updated addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(0, updated.length)];
        if (![updated isEqualToAttributedString:attributed]) {
            objc_setAssociatedObject(label, &LAApplyingAlignmentKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            @try {
                label.attributedText = updated;
            } @finally {
                objc_setAssociatedObject(label, &LAApplyingAlignmentKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
}

%hook MPMediaItem
- (id)valueForProperty:(NSString *)property {
    id value = %orig;
    if ([property isEqualToString:MPMediaItemPropertyLyrics] && [value isKindOfClass:NSString.class]) {
        return LAProcessLyrics(value, YES);
    }
    return value;
}
%end

%hook AVMetadataItem
- (NSString *)stringValue {
    NSString *value = %orig;
    if ([value isKindOfClass:NSString.class] && ([value rangeOfString:@"<left>" options:NSCaseInsensitiveSearch].location != NSNotFound || [value rangeOfString:@"<right>" options:NSCaseInsensitiveSearch].location != NSNotFound || [value rangeOfString:@"<center>" options:NSCaseInsensitiveSearch].location != NSNotFound)) {
        return LAProcessLyrics(value, NO);
    }
    return value;
}
%end

%hook UILabel
- (void)setText:(NSString *)text {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([trimmed.lowercaseString isEqualToString:@"<left>"] || [trimmed.lowercaseString isEqualToString:@"<right>"] || [trimmed.lowercaseString isEqualToString:@"<center>"]) {
        %orig(@"");
        return;
    }
    %orig(text);
    LAApplyAlignment(self);
}

- (void)setAttributedText:(NSAttributedString *)text {
    NSString *plain = text.string;
    NSString *trimmed = [plain stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([trimmed.lowercaseString isEqualToString:@"<left>"] || [trimmed.lowercaseString isEqualToString:@"<right>"] || [trimmed.lowercaseString isEqualToString:@"<center>"]) {
        %orig([[NSAttributedString alloc] initWithString:@""]);
        return;
    }
    %orig(text);
    LAApplyAlignment(self);
}

- (void)layoutSubviews {
    %orig;
    LAApplyAlignment(self);
}
%end

%ctor {
    %init;
}
