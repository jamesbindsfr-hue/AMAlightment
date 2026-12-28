#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSMutableDictionary<NSString *, NSNumber *> *LAAlignmentByLyric;
static NSRegularExpression *LATimestampExpression;
static char LAApplyingAlignmentKey;

static void LAInitializeState(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        LAAlignmentByLyric = [NSMutableDictionary dictionary];
        LATimestampExpression = [NSRegularExpression regularExpressionWithPattern:@"\\[(?:[0-9]{1,3}:)?[0-9]{1,2}:[0-9]{2}(?:\\.[0-9]{1,3})?\\]" options:0 error:nil];
    });
}

static NSString *LANormalizedLyric(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    LAInitializeState();
    NSString *withoutTimes = [LATimestampExpression stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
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

        NSRange wholeRange = NSMakeRange(0, line.length);
        if ([LATimestampExpression numberOfMatchesInString:line options:0 range:wholeRange] > 0) {
            hasTimedLine = YES;
            NSString *lyric = LANormalizedLyric(line);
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
    NSString *key = LANormalizedLyric(label.text);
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
    LAInitializeState();
    %init;
}
