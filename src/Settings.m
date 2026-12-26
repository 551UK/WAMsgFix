// Choices from Settings > WAMsgFix. The page is a plain PreferenceLoader plist.
#import "Settings.h"
#import "Version.h"

// Keep in step with layout/uk.551.wamsgfix.plist.
static NSString *const DefaultApp = @"2.26.49.75";
static NSString *const DefaultSystem = @"27.3.1";
static NSString *const DefaultBuild = @"24C101";

static NSString *text(NSDictionary *saved, NSString *key) {
    id value = saved[key];
    if (![value isKindOfClass:NSString.class]) return nil;
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static BOOL flag(NSDictionary *saved, NSString *key, BOOL fallback) {
    id value = saved[key];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : fallback;
}
WMFSettings WMFReadSettings(void) {
    // Rootless jailbreaks keep tweak preferences under /var/jb, which apps can read.
    NSDictionary *saved = nil;
    for (NSString *root in @[@"/var/jb", @""]) {
        saved = [NSDictionary dictionaryWithContentsOfFile:
                 [root stringByAppendingString:@"/var/mobile/Library/Preferences/uk.551.wamsgfix.plist"]];
        if (saved) break;
    }
    WMFSettings s = {0};
    s.reportApp = flag(saved, @"ReportApp", YES);
    s.reportSystem = flag(saved, @"ReportSystem", YES);
    s.showStatus = flag(saved, @"ShowStatus", NO);
    // A mistyped value falls back to the default. The iOS pair is used together or not at all.
    WMFVersion parsed;
    NSString *app = text(saved, @"AppVersion");
    s.app = app.length && parseVersion(app.UTF8String, &parsed) == (int)app.length ? app : DefaultApp;
    NSString *system = text(saved, @"SystemVersion") ?: DefaultSystem, *build = text(saved, @"SystemBuild") ?: DefaultBuild;
    BOOL valid = validSystemVersion(system.UTF8String) && validSystemBuild(build.UTF8String);
    s.system = valid ? system : DefaultSystem;
    s.build = valid ? build : DefaultBuild;
    return s;
}
