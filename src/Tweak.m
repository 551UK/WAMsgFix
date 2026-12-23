// WAMsgFix 1.0.5 - ordinary messages stuck on one tick, WhatsApp Messenger 25.1.80
//
// WhatsApp attaches a reporting token to texts, photos, videos and voice notes.
// AB property 8860 (rt_sender_reporting_token_version, default 1) sets its version.
// On-device test, 22 Dec 2026: version 1 stays on one tick; 0 (no token), 2 and 3
// are delivered. This raises the version to at least 2.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <float.h>

enum { MinimumVersion=2 };
static long (*original)(id,SEL,id,long);
static long integerForKey(id self,SEL _cmd,id key,long fallback) {
    long value=original(self,_cmd,key,fallback);
    if (value<MinimumVersion && [key isKindOfClass:NSString.class] && [key isEqualToString:@"8860"]) return MinimumVersion;
    return value;
}

// The optional send monitor runs only in Messenger. Never retain a task,
// read a message body or enqueue another send. All state lives on the main queue.
@protocol WMFService
- (id)xmppConnection;
- (void)checkConnection;
- (void)bumpAllSendQueues;
+ (id)sharedApplication;
- (NSInteger)applicationState;
@end

static BOOL matches(Method method, const char *types) {
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && !strcmp(actual, types);
}
static BOOL active(void) {
    Class appClass = objc_getClass("UIApplication");
    if (![appClass respondsToSelector:@selector(sharedApplication)]) return NO;
    id app = [(Class<WMFService>)appClass sharedApplication];
    return [app respondsToSelector:@selector(applicationState)] &&
           [(id<WMFService>)app applicationState] == 0;
}
static void refresh(id service) {
    @try {
        if (matches(class_getInstanceMethod(object_getClass(service), @selector(xmppConnection)), "@16@0:8")) {
            id conn = [(id<WMFService>)service xmppConnection];
            if (conn && matches(class_getInstanceMethod(object_getClass(conn), @selector(checkConnection)), "v16@0:8"))
                [(id<WMFService>)conn checkConnection];
        }
    } @catch (NSException *exception) {}
    @try {
        if (matches(class_getInstanceMethod(object_getClass(service), @selector(bumpAllSendQueues)), "v16@0:8"))
            [(id<WMFService>)service bumpAllSendQueues];
    } @catch (NSException *exception) {}
}

static const NSTimeInterval stallSeconds = 5;
@interface WMFSendMonitor : NSObject {
    __weak id _service;
    NSMapTable<id, NSNumber *> *_pending;
    NSTimer *_timer;
    BOOL _checked;
}
- (instancetype)initWithService:(id)service;
- (void)evaluate;
- (void)update:(id)task queued:(BOOL)queued;
@end
@implementation WMFSendMonitor
- (instancetype)initWithService:(id)service {
    if ((self = [super init])) {
        _service = service;
        _pending = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory |
                    NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(wake:)
            name:@"UIApplicationDidBecomeActiveNotification" object:nil];
    }
    return self;
}
- (void)wake:(NSNotification *)note { [self evaluate]; }
- (void)evaluate {
    [_timer invalidate];
    _timer = nil;
    NSTimeInterval oldest = DBL_MAX;
    for (id item in _pending) {
        NSNumber *start = [_pending objectForKey:item];
        if (start && start.doubleValue < oldest) oldest = start.doubleValue;
    }
    if (oldest == DBL_MAX) { _checked = NO; return; }
    id service = _service;
    if (_checked || !service) return;
    NSTimeInterval remaining = oldest + stallSeconds - NSProcessInfo.processInfo.systemUptime;
    if (remaining > 0) {
        __weak WMFSendMonitor *weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:remaining repeats:NO block:^(NSTimer *timer) {
            [weakSelf evaluate];
        }];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    } else if (active()) {
        _checked = YES;
        refresh(service);
    }
}
- (void)update:(id)task queued:(BOOL)queued {
    if (queued) {
        if ([_pending objectForKey:task]) return;
        if (![_pending keyEnumerator].nextObject) _checked = NO;
        [_pending setObject:@(NSProcessInfo.processInfo.systemUptime) forKey:task];
    } else {
        [_pending removeObjectForKey:task];
    }
    [self evaluate];
}
@end

static void record(id service, id task, BOOL queued) {
    if (!task) return;
    static char monitorKey;
    __weak id weakService = service, weakTask = task;
    dispatch_async(dispatch_get_main_queue(), ^{
        id owner = weakService, item = weakTask;
        if (!owner || (!item && queued)) return;
        WMFSendMonitor *monitor = objc_getAssociatedObject(owner, &monitorKey);
        if (!monitor && queued) {
            monitor = [[WMFSendMonitor alloc] initWithService:owner];
            objc_setAssociatedObject(owner, &monitorKey, monitor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (item) [monitor update:item queued:queued];
        else [monitor evaluate];
    });
}
static void (*enqueue)(id,SEL,id);
static void (*complete)(id,SEL,id,BOOL);
static void (*fail)(id,SEL,id,long,id);
static void onEnqueue(id obj, SEL cmd, id task) {
    record(obj, task, YES);
    enqueue(obj, cmd, task);
}
static void onComplete(id obj, SEL cmd, id task, BOOL ok) {
    record(obj, task, NO);
    complete(obj, cmd, task, ok);
}
static void onFail(id obj, SEL cmd, id task, long reason, id detail) {
    record(obj, task, NO);
    fail(obj, cmd, task, reason, detail);
}

// A missing method may appear later. Incompatible signatures are left untouched.
static BOOL installToken(void) {
    Class cls = objc_getClass("WAABProperties");
    SEL sel = sel_registerName("integerForKey:defaultValue:");
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return NO;
    if (!matches(m,"q32@0:8@16q24")) return YES;
    IMP current = method_getImplementation(m);
    if (!current || current == (IMP)integerForKey) return YES;
    original = (__typeof__(original))current;
    class_replaceMethod(cls, sel, (IMP)integerForKey, method_getTypeEncoding(m));
    return YES;
}
static BOOL installMonitor(void) {
    Class cls = objc_getClass("WAMessagingService");
    if (!cls) return NO;
    SEL selectors[] = {sel_registerName("enqueueSendTask:"), sel_registerName("completeSendTask:sendSuccess:"),
                       sel_registerName("failSendTask:reason:e2eFailureReason:")};
    const char *types[] = {"v24@0:8@16", "v28@0:8@16B24", "v40@0:8@16q24@32"};
    IMP hooks[] = {(IMP)onEnqueue, (IMP)onComplete, (IMP)onFail}, prior[3];
    for (int i=0; i<3; i++) {
        Method m = class_getInstanceMethod(cls, selectors[i]);
        if (!m) return NO;
        if (!matches(m, types[i])) return YES;
        prior[i] = method_getImplementation(m);
        if (!prior[i] || prior[i] == hooks[i]) return YES;
    }
    enqueue = (__typeof__(enqueue))prior[0];
    complete = (__typeof__(complete))prior[1];
    fail = (__typeof__(fail))prior[2];
    for (int i=2; i>=0; i--) class_replaceMethod(cls, selectors[i], hooks[i], types[i]);
    return YES;
}
static void install(unsigned attempt, BOOL needToken, BOOL needMonitor) {
    if (needToken) needToken = !installToken();
    if (needMonitor) needMonitor = !installMonitor();
    // One bounded chain, starting immediately and backing off for late loaders.
    static const int delays[] = {100, 200, 400, 800, 1500, 4000, 8000};
    if ((needToken || needMonitor) && attempt < sizeof(delays)/sizeof(delays[0])) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delays[attempt]*NSEC_PER_MSEC),
                       dispatch_get_main_queue(), ^{ install(attempt+1, needToken, needMonitor); });
    }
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
        install(0, YES, [bundle isEqualToString:@"net.whatsapp.WhatsApp"]);
    }
}
