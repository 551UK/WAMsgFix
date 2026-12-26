#import <Foundation/Foundation.h>
typedef struct {
    BOOL reportApp, reportSystem, showStatus;
    NSString *app, *system, *build;
} WMFSettings;
WMFSettings WMFReadSettings(void);
