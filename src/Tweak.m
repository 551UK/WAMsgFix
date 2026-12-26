// WAMsgFix 1.1.0 - ordinary messages stuck on one tick, WhatsApp Messenger 25.1.80
// and WhatsApp Business builds with the same classes
//
// WhatsApp attaches a reporting token to texts, photos, videos and voice notes.
// AB property 8860 (rt_sender_reporting_token_version, default 1) sets its version.
// On-device test, 22 Dec 2026: version 1 stays on one tick; 0 (no token), 2 and 3
// are delivered. This raises the version to at least 2.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <float.h>

// Version.m
void WMFPrepareVersion(void);
BOOL WMFInstallVersion(void);
// Status.m
void WMFStartStatus(BOOL mainApp);

enum { MinimumVersion=2 };
static long (*original)(id,SEL,id,long);
static long integerForKey(id self,SEL _cmd,id key,long fallback) {
    long value=original(self,_cmd,key,fallback);
    if (value<MinimumVersion && [key isKindOfClass:NSString.class] && [key isEqualToString:@"8860"]) return MinimumVersion;
    return value;
}

// The optional send monitor runs only in the main Messenger or Business app. Never retain a task,
// read a message body or enqueue another send. All state lives on the main queue.
@protocol WMFService
- (void)connect;
- (void)bumpAllSendQueues;
- (BOOL)isConnected;
- (BOOL)hasPendingSendTask;
- (int)connectionId;
- (void)disconnect;
+ (id)sharedApplication;
- (NSInteger)applicationState;
@end

static BOOL matches(Method method, const char *types) {
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && !strcmp(actual, types);
}
// The service keeps its connection in an ivar and has no getter for it.
static id connectionOf(id service) {
    Ivar ivar = class_getInstanceVariable(object_getClass(service), "_xmppConnection");
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    return type && type[0] == '@' ? object_getIvar(service, ivar) : nil;
}
static BOOL active(void) {
    Class appClass = objc_getClass("UIApplication");
    if (![appClass respondsToSelector:@selector(sharedApplication)]) return NO;
    id app = [(Class<WMFService>)appClass sharedApplication];
    return [app respondsToSelector:@selector(applicationState)] &&
           [(id<WMFService>)app applicationState] == 0;
}
static void refresh(id service, BOOL wakeQueue) {
    @try {
        // As WhatsApp does on foregrounding: checks a live connection, reopens a closed one.
        id conn = connectionOf(service);
        if (conn && matches(class_getInstanceMethod(object_getClass(conn), @selector(connect)), "v16@0:8"))
            [(id<WMFService>)conn connect];
    } @catch (NSException *exception) {}
    if (!wakeQueue) return;
    @try {
        if (matches(class_getInstanceMethod(object_getClass(service), @selector(bumpAllSendQueues)), "v16@0:8"))
            [(id<WMFService>)service bumpAllSendQueues];
    } @catch (NSException *exception) {}
}

// Seconds before each nudge: 5, 20, 60 and 180 s after a send is first queued.
static const NSTimeInterval nudgeGaps[] = {5, 15, 40, 120};
enum { NudgeCount = sizeof(nudgeGaps) / sizeof(nudgeGaps[0]) };

@interface WMFPending : NSObject {
    @public
    NSTimeInterval due;
    unsigned nudges;
    NSTimeInterval recheck;
}
@end
@implementation WMFPending
@end

@interface WMFSendMonitor : NSObject {
    __weak id _service;
    NSMapTable<id, WMFPending *> *_pending;
    NSTimer *_timer;
    NSTimeInterval _nextResume, _nextQueueCheck;
    BOOL _resume;
}
- (instancetype)initWithService:(id)service;
- (void)evaluate;
- (void)update:(id)task queued:(BOOL)queued;
@end
// Only a real background transition qualifies. Temporary interruptions
// (Control Centre, permission sheets) still resume normal timer processing.
static BOOL backgrounded;
static NSTimeInterval recentReturn = -DBL_MAX;
static NSHashTable<WMFSendMonitor *> *monitors;
@implementation WMFSendMonitor
+ (void)observeLifecycle {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        monitors = [NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(background:)
                       name:@"UIApplicationDidEnterBackgroundNotification" object:nil];
        [center addObserver:self selector:@selector(wake:)
                       name:@"UIApplicationDidBecomeActiveNotification" object:nil];
    });
}
+ (void)background:(NSNotification *)note {
    backgrounded = YES;
    for (WMFSendMonitor *m in monitors.allObjects) {
        [m->_timer invalidate];
        m->_timer = nil;
    }
}
+ (void)wake:(NSNotification *)note {
    BOOL returned = backgrounded;
    backgrounded = NO;
    if (returned) recentReturn = NSProcessInfo.processInfo.systemUptime;
    for (WMFSendMonitor *m in monitors.allObjects) {
        m->_resume = returned;
        [m evaluate];
    }
}
- (instancetype)initWithService:(id)service {
    if ((self = [super init])) {
        _service = service;
        _pending = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory |
                    NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
        [monitors addObject:self];
        // A first send may be the first time we see the service after returning.
        _resume = NSProcessInfo.processInfo.systemUptime - recentReturn <= 5;
    }
    return self;
}
- (void)evaluate {
    [_timer invalidate];
    _timer = nil;
    id service = _service;
    if (!service || backgrounded || !active()) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime, next = DBL_MAX;
    BOOL resume = _resume && now >= _nextResume;
    _resume = NO;
    if (resume) _nextResume = now + 10;
    BOOL nudge = NO;
    for (id item in _pending) {
        WMFPending *state = [_pending objectForKey:item];
        if (!state) continue;
        if (resume) {
            nudge = YES;
            state->recheck = now + 2;
        }
        if (state->recheck > 0) {
            if (state->recheck <= now) {
                state->recheck = 0;
                nudge = YES;
            } else {
                next = MIN(next, state->recheck);
            }
        }
        if (state->nudges >= NudgeCount) continue;
        if (state->due <= now) {
            if (now < _nextQueueCheck && !nudge) {
                next = MIN(next, _nextQueueCheck);
                continue;
            }
            nudge = YES;
            if (++state->nudges >= NudgeCount) continue;
            state->due = now + nudgeGaps[state->nudges];
        }
        if (state->due < next) next = state->due;
    }
    if (next != DBL_MAX) {
        __weak WMFSendMonitor *weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:next - now repeats:NO block:^(NSTimer *timer) {
            [weakSelf evaluate];
        }];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    }
    // One refresh covers every message that is due.
    if (nudge) _nextQueueCheck = now + 2;
    if (resume || nudge) refresh(service, nudge);
}
- (void)update:(id)task queued:(BOOL)queued {
    if (queued) {
        if ([_pending objectForKey:task]) return;
        WMFPending *state = [WMFPending new];
        state->due = NSProcessInfo.processInfo.systemUptime + nudgeGaps[0];
        [_pending setObject:state forKey:task];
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

// WhatsApp 25.1.80 drops its connection whenever a sent message goes 20 seconds
// without a server ack, then reconnects and sends it again. If acks are slow this
// repeats and the clock never clears. Allow 40 seconds
// after a timeout, no more, so a dead connection is still replaced quickly.
// Any ack resets it to 20 s.
enum { AckTimeout = 20, MaxDoublings = 1 };
@interface WMFAckWait : NSObject {
    @public
    BOOL armed;
    int connection;
    unsigned generation, timeouts;
    unsigned long acks;
}
@end
@implementation WMFAckWait
@end

// Main queue only.
static WMFAckWait *ackWait(id service) {
    static char key;
    WMFAckWait *wait = objc_getAssociatedObject(service, &key);
    if (!wait) {
        wait = [WMFAckWait new];
        objc_setAssociatedObject(service, &key, wait, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return wait;
}
static void onMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}
static void armAckTimeout(id service) {
    id<WMFService> conn = connectionOf(service);
    if (![conn isConnected] || ![(id<WMFService>)service hasPendingSendTask]) return;
    WMFAckWait *wait = ackWait(service);
    int connection = [conn connectionId];
    // A timer left over from an earlier connection is replaced.
    if (wait->armed && wait->connection == connection) return;
    wait->armed = YES;
    wait->connection = connection;
    unsigned generation = ++wait->generation;
    unsigned long acks = wait->acks;
    int64_t delay = (int64_t)AckTimeout << MIN(wait->timeouts, (unsigned)MaxDoublings);
    __weak id weakService = service;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        id owner = weakService;
        if (!owner) return;
        WMFAckWait *current = ackWait(owner);
        if (current->generation != generation) return;
        current->armed = NO;
        id<WMFService> live = connectionOf(owner);
        // Sending again after a reconnect arms a new timer.
        if (![live isConnected]) return;
        if (![(id<WMFService>)owner hasPendingSendTask]) {
            current->timeouts = 0;
            return;
        }
        if ([live connectionId] != connection || current->acks != acks) {
            armAckTimeout(owner);
            return;
        }
        if (current->timeouts < MaxDoublings) current->timeouts++;
        [live disconnect];
    });
}
static void (*startTimeout)(id,SEL);
static void (*serverAck)(id,SEL,id,id,id,long);
static void onStartTimeout(id obj, SEL cmd) {
    id conn = connectionOf(obj);
    Class cls = conn ? object_getClass(conn) : Nil;
    // Anything unfamiliar keeps WhatsApp's own timer.
    if (!cls || !matches(class_getInstanceMethod(cls, @selector(isConnected)), "B16@0:8") ||
        !matches(class_getInstanceMethod(cls, @selector(connectionId)), "i16@0:8") ||
        !matches(class_getInstanceMethod(cls, @selector(disconnect)), "v16@0:8")) {
        startTimeout(obj, cmd);
        return;
    }
    onMain(^{ armAckTimeout(obj); });
}
static void onServerAck(id obj, SEL cmd, id message, id device, id date, long error) {
    onMain(^{
        WMFAckWait *wait = ackWait(obj);
        wait->acks++;
        if (!wait->timeouts) return;
        // Do not leave a lengthened timer running for the next message.
        wait->timeouts = 0;
        wait->armed = NO;
        wait->generation++;
    });
    serverAck(obj, cmd, message, device, date, error);
    onMain(^{ armAckTimeout(obj); });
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
    [WMFSendMonitor observeLifecycle];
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
static BOOL installAckTimeout(void) {
    Class cls = objc_getClass("WAMessagingService");
    if (!cls) return NO;
    // Newer builds already lengthen the wait themselves.
    Class props = objc_getClass("WAABProperties");
    if (props && class_getInstanceMethod(props, sel_registerName("ios_message_ack_timeout_max_doublings"))) return YES;
    SEL start = sel_registerName("startMessageTimeoutTimerIfNeeded");
    SEL ack = sel_registerName("didReceiveServerAckForMessageID:deviceJID:onDate:serverErrorCode:");
    Method startMethod = class_getInstanceMethod(cls, start), ackMethod = class_getInstanceMethod(cls, ack);
    if (!startMethod || !ackMethod) return NO;
    if (!matches(startMethod, "v16@0:8") || !matches(ackMethod, "v48@0:8@16@24@32q40") ||
        !class_getInstanceVariable(cls, "_xmppConnection") ||
        !matches(class_getInstanceMethod(cls, @selector(hasPendingSendTask)), "B16@0:8")) return YES;
    if (method_getImplementation(startMethod) == (IMP)onStartTimeout) return YES;
    startTimeout = (__typeof__(startTimeout))method_getImplementation(startMethod);
    serverAck = (__typeof__(serverAck))method_getImplementation(ackMethod);
    class_replaceMethod(cls, ack, (IMP)onServerAck, "v48@0:8@16@24@32q40");
    class_replaceMethod(cls, start, (IMP)onStartTimeout, "v16@0:8");
    return YES;
}
static void install(unsigned attempt, BOOL needToken, BOOL needMonitor, BOOL needAck, BOOL needVersion) {
    if (needToken) needToken = !installToken();
    if (needMonitor) needMonitor = !installMonitor();
    if (needAck) needAck = !installAckTimeout();
    if (needVersion) needVersion = !WMFInstallVersion();
    // One bounded chain, starting immediately and backing off for late loaders.
    static const int delays[] = {100, 200, 400, 800, 1500, 4000, 8000};
    if ((needToken || needMonitor || needAck || needVersion) && attempt < sizeof(delays)/sizeof(delays[0])) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delays[attempt]*NSEC_PER_MSEC),
                       dispatch_get_main_queue(), ^{ install(attempt+1, needToken, needMonitor, needAck, needVersion); });
    }
}
__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        if (!bundle) return;
        NSArray *apps = @[@"net.whatsapp.WhatsApp", @"net.whatsapp.WhatsAppSMB"];
        NSArray *extensions = @[@"ServiceExtension", @"NotificationExtension", @"Intents",
                                @"ShareExtension", @"WidgetExtension", @"BroadcastUploadExtension"];
        BOOL mainApp = [apps containsObject:bundle], supported = mainApp;
        for (NSString *app in apps)
            for (NSString *extension in extensions)
                if ([bundle isEqualToString:[NSString stringWithFormat:@"%@.%@", app, extension]]) supported = YES;
        if (!supported) return;
        // ServiceExtension receives pushes while the app is closed, on its own connection.
        BOOL connects = mainApp || [bundle hasSuffix:@".ServiceExtension"];
        if (connects) WMFPrepareVersion();
        install(0, YES, mainApp, mainApp, connects);
        if (connects) WMFStartStatus(mainApp);
    }
}
