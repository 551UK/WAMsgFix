// Reports a newer WhatsApp version and iOS version to WhatsApp's servers, in the app
// and in the extension that receives pushes while the app is closed.
//
// The app version idea comes from WASendFix 0.0.4 by Mhster_Nice; this is a separate
// implementation that reports a real release rather than 99.99.99.99. The iOS fields
// and the camera fix come from WAOSVersion. Only what is sent out changes: WhatsApp
// itself still sees the real iOS version, so it never calls features this iOS lacks.
// Values another tweak has already changed are left alone.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <sys/sysctl.h>
#import "Settings.h"
#import "Version.h"

static WMFSettings settings;
static WMFVersion installed, target;
static NSString *systemShort, *systemFull, *systemBuild;
static NSString *(*foreignVersion)(void);     // another tweak's WABuildVersion
static NSString *(*trueVersion)(void);
static NSString *(*trueAgent)(void);

// Decided on first use, after every other tweak has loaded.
static BOOL reporting(void) {
    static BOOL result;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        WMFVersion seen;
        NSString *value = trueVersion ? trueVersion() : nil;
        result = !foreignVersion && [value isKindOfClass:NSString.class] &&
                 parseVersion(value.UTF8String, &seen) == (int)value.length && !compareVersions(&seen, &installed);
    });
    return result;
}
static NSString *reportedVersion(void) {
    NSString *value = trueVersion();
    WMFVersion seen;
    if (!reporting() || parseVersion(value.UTF8String, &seen) != (int)value.length || compareVersions(&seen, &installed)) return value;
    char text[32];
    formatVersion(text, sizeof text, &target, seen.prefixed);
    return [NSString stringWithUTF8String:text];
}
static BOOL isRealSystem(NSString *value) {
    return [value isKindOfClass:NSString.class] && ([value isEqualToString:systemShort] || [value isEqualToString:systemFull]);
}
// "WhatsApp/2.25.1.80 iOS/14.4 Device/..." - only the two versions change.
static NSString *reportedAgent(void) {
    NSString *agent = trueAgent();
    if (![agent isKindOfClass:NSString.class] || ![agent hasPrefix:@"WhatsApp"]) return agent;
    NSMutableArray *words = [[agent componentsSeparatedByString:@" "] mutableCopy];
    for (NSUInteger i = 0; i < words.count; i++) {
        NSRange slash = [words[i] rangeOfString:@"/"];
        if (slash.location == NSNotFound) continue;
        NSString *name = [words[i] substringToIndex:NSMaxRange(slash)], *value = [words[i] substringFromIndex:NSMaxRange(slash)];
        WMFVersion seen;
        if (i == 0 && settings.reportApp && parseVersion(value.UTF8String, &seen) == (int)value.length &&
            !compareVersions(&seen, &installed) && reporting()) {
            char text[32];
            formatVersion(text, sizeof text, &target, seen.prefixed);
            words[i] = [name stringByAppendingString:[NSString stringWithUTF8String:text]];
        } else if (settings.reportSystem && [name isEqualToString:@"iOS/"] && isRealSystem(value)) {
            words[i] = [name stringByAppendingString:settings.system];
        }
    }
    return [words componentsJoinedByString:@" "];
}
static BOOL afterCutoff(void) { return NO; }
static NSDate *cutoffDate(void) {
    // 5 May 2025, when support for these builds ended, plus a hundred years.
    return [NSDate dateWithTimeIntervalSince1970:4902138000.0];
}

// The version number sent at login: 2 . major . minor . patch
static unsigned (*getters[3])(id, SEL);
static void (*setters[3])(id, SEL, unsigned);
static unsigned swap(int i, unsigned value) {
    return value == installed.part[i] && reporting() ? target.part[i] : value;
}
#define PART(i) \
    static unsigned get##i(id obj, SEL cmd) { return swap(i, getters[i](obj, cmd)); } \
    static void set##i(id obj, SEL cmd, unsigned value) { setters[i](obj, cmd, swap(i, value)); }
PART(0) PART(1) PART(2)

static BOOL installPayload(void) {
    Class cls = objc_getClass("WAPBClientPayload_UserAgent_AppVersion");
    if (!cls) return NO;
    const char *get[] = {"secondary", "tertiary", "quaternary"};
    const char *set[] = {"setSecondary:", "setTertiary:", "setQuaternary:"};
    IMP getHook[] = {(IMP)get0, (IMP)get1, (IMP)get2}, setHook[] = {(IMP)set0, (IMP)set1, (IMP)set2};
    Method g[3], s[3];
    // All three parts or none: a mixture would be a version that never existed.
    for (int i = 0; i < 3; i++) {
        g[i] = class_getInstanceMethod(cls, sel_registerName(get[i]));
        if (!g[i]) return NO;
        const char *type = method_getTypeEncoding(g[i]);
        if (!type || (strcmp(type, "I16@0:8") && strcmp(type, "i16@0:8"))) return YES;
        if (method_getImplementation(g[i]) == getHook[i]) return YES;
        s[i] = class_getInstanceMethod(cls, sel_registerName(set[i]));
        type = s[i] ? method_getTypeEncoding(s[i]) : NULL;
        if (type && strcmp(type, "v20@0:8I16") && strcmp(type, "v20@0:8i16")) s[i] = NULL;
    }
    BOOL allSetters = s[0] && s[1] && s[2];
    for (int i = 0; i < 3; i++) {
        getters[i] = (__typeof__(getters[i]))method_getImplementation(g[i]);
        class_replaceMethod(cls, sel_registerName(get[i]), getHook[i], method_getTypeEncoding(g[i]));
        if (!allSetters) continue;
        setters[i] = (__typeof__(setters[i]))method_getImplementation(s[i]);
        class_replaceMethod(cls, sel_registerName(set[i]), setHook[i], method_getTypeEncoding(s[i]));
    }
    return YES;
}

// The iOS version and build number sent with it.
static NSString *(*getSystem)(id, SEL), *(*getBuild)(id, SEL);
static void (*setSystem)(id, SEL, NSString *), (*setBuild)(id, SEL, NSString *);
static NSString *system_(NSString *value) { return isRealSystem(value) ? settings.system : value; }
static NSString *build_(NSString *value) {
    return [value isKindOfClass:NSString.class] && [value isEqualToString:systemBuild] ? settings.build : value;
}
static NSString *onGetSystem(id obj, SEL cmd) { return system_(getSystem(obj, cmd)); }
static NSString *onGetBuild(id obj, SEL cmd) { return build_(getBuild(obj, cmd)); }
static void onSetSystem(id obj, SEL cmd, NSString *value) { setSystem(obj, cmd, system_(value)); }
static void onSetBuild(id obj, SEL cmd, NSString *value) { setBuild(obj, cmd, build_(value)); }
static BOOL installSystem(void) {
    Class cls = objc_getClass("WAPBClientPayload_UserAgent");
    if (!cls) return NO;
    const char *names[] = {"osVersion", "osBuildNumber", "setOsVersion:", "setOsBuildNumber:"};
    IMP hooks[] = {(IMP)onGetSystem, (IMP)onGetBuild, (IMP)onSetSystem, (IMP)onSetBuild}, prior[4];
    Method m[4];
    for (int i = 0; i < 4; i++) {
        m[i] = class_getInstanceMethod(cls, sel_registerName(names[i]));
        if (!m[i]) return NO;
        const char *type = method_getTypeEncoding(m[i]);
        if (!type || strcmp(type, i < 2 ? "@16@0:8" : "v24@0:8@16")) return YES;
        prior[i] = method_getImplementation(m[i]);
        if (prior[i] == hooks[i]) return YES;
    }
    getSystem = (__typeof__(getSystem))prior[0];
    getBuild = (__typeof__(getBuild))prior[1];
    setSystem = (__typeof__(setSystem))prior[2];
    setBuild = (__typeof__(setBuild))prior[3];
    for (int i = 0; i < 4; i++) class_replaceMethod(cls, sel_registerName(names[i]), hooks[i], method_getTypeEncoding(m[i]));
    return YES;
}
// Told it is on a new iOS, the server can switch on a camera path that needs iOS 17.
static BOOL noOpticCamera(id obj, SEL cmd) { return NO; }
static void installCameraFix(void) {
    Class cls = objc_getClass("WAABProperties");
    SEL sel = sel_registerName("enable_calling_optic_camera_ios");
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    const char *type = m ? method_getTypeEncoding(m) : NULL;
    if (type && !strcmp(type, "B16@0:8")) class_replaceMethod(cls, sel, (IMP)noOpticCamera, type);
}

// These are plain functions exported by WhatsApp's shared framework, so the pointers
// that WhatsApp's own images import them through are changed.
typedef struct { const char *name; void *replacement, *original; } WMFImport;
static WMFImport imports[] = {
    {"_WABuildVersion", (void *)reportedVersion, NULL},
    {"_WABuildHTTPUserAgentString", (void *)reportedAgent, NULL},
    {"_WAIsAfterDeprecatedPlatformCutoffDate", (void *)afterCutoff, NULL},
    {"_WADeprecatedPlatformCutOffDate", (void *)cutoffDate, NULL},
};
enum { ImportCount = sizeof(imports) / sizeof(imports[0]) };
static char appPath[1024];
// dyld may name the same place with or without /private.
static const char *plain(const char *path) { return strncmp(path, "/private/", 9) ? path : path + 8; }

static void patchSection(const struct section_64 *section, intptr_t slide, const struct nlist_64 *symbols,
                         const char *strings, const uint32_t *indirect, uint32_t indirectCount, uint32_t symbolCount,
                         uint32_t stringSize, const void *header) {
    uint64_t count = section->size / sizeof(void *);
    if (section->reserved1 > indirectCount || count > indirectCount - section->reserved1) return;
    void **slots = (void **)(section->addr + (uint64_t)slide);
    for (uint64_t i = 0; i < count; i++) {
        uint32_t index = indirect[section->reserved1 + i];
        if (index >= symbolCount) continue;                    // also skips the LOCAL and ABS markers
        uint32_t offset = symbols[index].n_un.n_strx;
        if (offset >= stringSize) continue;
        for (int k = 0; k < ImportCount; k++) {
            WMFImport *import = &imports[k];
            if (!import->original || strcmp(strings + offset, import->name)) continue;
            void *current = slots[i];
            if (current == import->replacement) break;
            // Anything but the real function or this image's own lazy stub is another tweak's hook.
            Dl_info owner;
            if (current != import->original &&
                (!dladdr(current, &owner) || owner.dli_fbase != header)) {
                // A tweak that sets the app version keeps it. One that wraps the web request text
                // may only be changing iOS, so ours runs on top of its result.
                if (k == 0) foreignVersion = (__typeof__(foreignVersion))current;
                if (k != 1) break;
                trueAgent = (__typeof__(trueAgent))current;
            }
            vm_address_t page = (vm_address_t)&slots[i] & ~(vm_address_t)0x3fff;
            if (vm_protect(mach_task_self(), page, 0x4000, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) == KERN_SUCCESS)
                slots[i] = import->replacement;
            break;
        }
    }
}
static void patchImage(const struct mach_header *image, intptr_t slide) {
    const struct mach_header_64 *header = (const struct mach_header_64 *)image;
    Dl_info info;
    if (!header || header->magic != MH_MAGIC_64 || !dladdr(header, &info) || !info.dli_fname ||
        strncmp(plain(info.dli_fname), plain(appPath), strlen(plain(appPath)))) return;
    const struct symtab_command *table = NULL;
    const struct dysymtab_command *dynamic = NULL;
    const struct segment_command_64 *linkedit = NULL;
    const struct load_command *command = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, command = (const void *)((const char *)command + command->cmdsize)) {
        if (command->cmd == LC_SYMTAB) table = (const void *)command;
        else if (command->cmd == LC_DYSYMTAB) dynamic = (const void *)command;
        else if (command->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)command)->segname, SEG_LINKEDIT))
            linkedit = (const void *)command;
    }
    if (!table || !dynamic || !linkedit || !dynamic->nindirectsyms) return;
    const char *base = (const char *)(linkedit->vmaddr - linkedit->fileoff + (uint64_t)slide);
    command = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, command = (const void *)((const char *)command + command->cmdsize)) {
        if (command->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *segment = (const void *)command;
        if (strcmp(segment->segname, "__DATA") && strcmp(segment->segname, "__DATA_CONST")) continue;
        const struct section_64 *section = (const void *)(segment + 1);
        for (uint32_t j = 0; j < segment->nsects; j++, section++) {
            uint32_t type = section->flags & SECTION_TYPE;
            if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS) continue;
            patchSection(section, slide, (const void *)(base + table->symoff), base + table->stroff,
                         (const void *)(base + dynamic->indirectsymoff), dynamic->nindirectsyms, table->nsyms,
                         table->strsize, header);
        }
    }
}

static BOOL wantApp, wantSystem, wantCamera;
static void prepareSystem(void) {
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    systemShort = [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion];
    systemFull = [systemShort stringByAppendingFormat:@".%ld", (long)v.patchVersion];
    // 16.3 must not be mistaken for 16.3.1.
    if (v.patchVersion) systemShort = systemFull;
    char build[32] = {0};
    size_t size = sizeof build - 1;
    if (!sysctlbyname("kern.osversion", build, &size, NULL, 0)) systemBuild = [NSString stringWithUTF8String:build];
    // Never report an older iOS than the phone has.
    wantSystem = systemBuild.length && [systemFull compare:settings.system options:NSNumericSearch] == NSOrderedAscending;
    wantCamera = wantSystem && v.majorVersion < 17;
}
void WMFPrepareVersion(void) {
    settings = WMFReadSettings();
    NSString *own = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
    parseVersion(settings.app.UTF8String, &target);
    wantApp = settings.reportApp && [own isKindOfClass:NSString.class] &&
              parseVersion(own.UTF8String, &installed) == (int)own.length && compareVersions(&installed, &target) < 0;
    if (settings.reportSystem) prepareSystem();
    settings.reportApp = wantApp;
    settings.reportSystem = wantSystem;
    if (!wantApp && !wantSystem) return;
    // ".../WhatsApp.app/", also from inside PlugIns, to cover everything WhatsApp ships.
    uint32_t size = sizeof appPath;
    char *end = _NSGetExecutablePath(appPath, &size) ? NULL : strstr(appPath, ".app/");
    if (!end) return;
    end[5] = 0;
    for (int i = 0; i < ImportCount; i++)
        if (wantApp || i == 1) imports[i].original = dlsym(RTLD_DEFAULT, imports[i].name + 1);
    trueVersion = (__typeof__(trueVersion))imports[0].original;
    trueAgent = (__typeof__(trueAgent))imports[1].original;
    _dyld_register_func_for_add_image(patchImage);
}
// Returns NO while there is still something to wait for.
BOOL WMFInstallVersion(void) {
    if (wantCamera) installCameraFix();
    if (wantApp && (!trueVersion || installPayload())) wantApp = NO;
    if (wantSystem && installSystem()) wantSystem = NO;
    return !wantApp && !wantSystem;
}
BOOL WMFShowsStatus(void) { return settings.showStatus; }
NSString *WMFStatus(void) {
    NSString *app, *system;
    char from[32], to[32];
    formatVersion(from, sizeof from, &installed, 1);
    formatVersion(to, sizeof to, &target, 1);
    if (!settings.reportApp) app = @"not changed";
    else if (!reporting()) {
        // Show the real value, so a genuine spoof can be told from a misread version.
        NSString *seen = foreignVersion ? foreignVersion() : trueVersion ? trueVersion() : nil;
        app = [NSString stringWithFormat:@"%s, already reported as %@ (%@)", from, seen ?: @"unknown",
               foreignVersion ? @"import hook" : @"WABuildVersion"];
    }
    else app = [NSString stringWithFormat:@"%s reported as %s", from, to];
    system = !settings.reportSystem ? @"not changed" :
             !getSystem ? @"couldn\u2019t be changed in this build" :
             [NSString stringWithFormat:@"%@ reported as %@ (%@)", systemShort, settings.system, settings.build];
    return [NSString stringWithFormat:@"WhatsApp: %@\niOS: %@", app, system];
}
