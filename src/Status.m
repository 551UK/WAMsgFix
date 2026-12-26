// "Show status" in Settings: an alert when WhatsApp opens, saying what is reported and
// when the notification extension last started. Off by default, and nothing is written
// unless it is on. UIKit is looked up at run time to keep it out of the extension.
#import <Foundation/Foundation.h>
#import <objc/message.h>

BOOL WMFShowsStatus(void);
NSString *WMFStatus(void);

@protocol WMFAlerts
+ (id)sharedApplication;
- (NSArray *)windows;
- (BOOL)isKeyWindow;
- (id)rootViewController;
- (id)presentedViewController;
+ (id)alertControllerWithTitle:(NSString *)title message:(NSString *)message preferredStyle:(NSInteger)style;
+ (id)actionWithTitle:(NSString *)title style:(NSInteger)style handler:(id)handler;
- (void)addAction:(id)action;
- (void)presentViewController:(id)controller animated:(BOOL)animated completion:(id)completion;
@end

static NSURL *extensionRecord(void) {
    NSString *app = [NSBundle.mainBundle.bundleIdentifier hasPrefix:@"net.whatsapp.WhatsAppSMB"] ? @"WhatsAppSMB" : @"WhatsApp";
    NSURL *shared = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:
                     [NSString stringWithFormat:@"group.net.whatsapp.%@.shared", app]];
    return [shared URLByAppendingPathComponent:@"WAMsgFix-status.plist"];
}
static void present(void) {
    NSDictionary *last = [NSDictionary dictionaryWithContentsOfURL:extensionRecord()];
    NSDate *date = last[@"date"];
    NSString *extension = @"hasn\u2019t started since status was turned on";
    if ([date isKindOfClass:NSDate.class])
        extension = [NSString stringWithFormat:@"last started %@\n%@", [NSDateFormatter localizedStringFromDate:date
            dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle], last[@"status"]];
    NSString *message = [NSString stringWithFormat:@"%@\n\nNotification extension: %@", WMFStatus(), extension];
    id window = nil;
    for (id item in [[(Class<WMFAlerts>)NSClassFromString(@"UIApplication") sharedApplication] windows])
        if (!window || [item isKeyWindow]) window = item;
    id top = [window rootViewController];
    while ([top presentedViewController]) top = [top presentedViewController];
    id alert = [(Class<WMFAlerts>)NSClassFromString(@"UIAlertController") alertControllerWithTitle:@"WAMsgFix" message:message preferredStyle:1];
    [alert addAction:[(Class<WMFAlerts>)NSClassFromString(@"UIAlertAction") actionWithTitle:@"OK" style:0 handler:nil]];
    if (top && alert) [top presentViewController:alert animated:YES completion:nil];
}
void WMFStartStatus(BOOL mainApp) {
    if (!WMFShowsStatus()) return;
    if (!mainApp) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [@{@"date": NSDate.date, @"status": WMFStatus()} writeToURL:extensionRecord() atomically:YES];
        });
        return;
    }
    __block id token = [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationDidBecomeActiveNotification"
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [NSNotificationCenter.defaultCenter removeObserver:token];
            token = nil;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ present(); });
        }];
}
