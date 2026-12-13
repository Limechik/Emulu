#import "EMLocalization.h"

static NSString *const EnglishPreference = @"Emulu.UseEnglish";

BOOL EMUsesEnglish(void)
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:EnglishPreference];
}

void EMSetUsesEnglish(BOOL english)
{
    [[NSUserDefaults standardUserDefaults] setBool:english forKey:EnglishPreference];
}

NSString *EMLocalized(NSString *key)
{
    static NSBundle *russianBundle, *englishBundle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *resources = [[NSBundle mainBundle] resourcePath];
        russianBundle = [[NSBundle alloc] initWithPath:[resources stringByAppendingPathComponent:@"ru.lproj"]];
        englishBundle = [[NSBundle alloc] initWithPath:[resources stringByAppendingPathComponent:@"en.lproj"]];
    });
    NSBundle *bundle = EMUsesEnglish() ? englishBundle : russianBundle;
    return [bundle localizedStringForKey:key value:nil table:nil] ?: key;
}

NSLocale *EMInterfaceLocale(void)
{
    return [[[NSLocale alloc] initWithLocaleIdentifier:EMUsesEnglish() ? @"en_US" : @"ru_RU"] autorelease];
}
