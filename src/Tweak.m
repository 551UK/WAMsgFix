// WAMsgFix 1.0.4 - ordinary messages stuck on one tick, WhatsApp Messenger 25.1.80
//
// WhatsApp attaches a reporting token to texts, photos, videos and voice notes.
// AB property 8860 (rt_sender_reporting_token_version, default 1) sets its version.
// On-device test, 22 Dec 2026: version 1 stays on one tick; 0 (no token), 2 and 3
// are delivered. This raises the version to at least 2 and changes nothing else.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

enum { MinimumVersion=2, MaxAttempts=30 };
static long (*original)(id,SEL,id,long);
static long integerForKey(id self,SEL _cmd,id key,long fallback) {
    long value=original(self,_cmd,key,fallback);
    if (value<MinimumVersion && [key isKindOfClass:NSString.class] && [key isEqualToString:@"8860"]) return MinimumVersion;
    return value;
}
// Runs only on the main queue. Schedule one retry at a time.
static void install(unsigned attempt) {
    if (original) return;
    static const char *types="q32@0:8@16q24";
    Class cls=objc_getClass("WAABProperties");
    SEL sel=sel_registerName("integerForKey:defaultValue:");
    Method method=cls?class_getInstanceMethod(cls,sel):NULL;
    if (!method) {
        // First attempt at 200 ms, last at 14.7 s if the method loads late.
        if (attempt + 1 < MaxAttempts) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC),
                           dispatch_get_main_queue(), ^{ install(attempt + 1); });
        } else {
            NSLog(@"[WAMsgFix] not installed: method unavailable after %d attempts in %@", MaxAttempts, NSBundle.mainBundle.bundleIdentifier);
        }
        return;
    }
    const char *found=method_getTypeEncoding(method);
    if (!found || strcmp(found,types)) {
        NSLog(@"[WAMsgFix] not installed: this WhatsApp version is not compatible");
        return;
    }
    IMP current=method_getImplementation(method);
    if (!current || current==(IMP)integerForKey) return;
    original=(long(*)(id,SEL,id,long))current;
    class_replaceMethod(cls,sel,(IMP)integerForKey,types);
    NSLog(@"[WAMsgFix] installed in %@ on attempt %u", NSBundle.mainBundle.bundleIdentifier, attempt + 1);
}
__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        NSArray *supported = @[
            @"net.whatsapp.WhatsApp",
            @"net.whatsapp.WhatsApp.ServiceExtension",
            @"net.whatsapp.WhatsApp.NotificationExtension",
            @"net.whatsapp.WhatsApp.Intents",
            @"net.whatsapp.WhatsApp.ShareExtension",
            @"net.whatsapp.WhatsApp.WidgetExtension",
            @"net.whatsapp.WhatsApp.BroadcastUploadExtension"
        ];
        if (!bundle || ![supported containsObject:bundle]) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ install(0); });
    }
}
