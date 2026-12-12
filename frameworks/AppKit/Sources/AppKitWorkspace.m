// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// -[NSWorkspace openURLs:withApplicationAtURL:options:configuration:error:] (NSWorkspace.h, macOS 10.10, deprecated in 11):
// opens the URLs with that application and answers the running application, or nil and the error. Reef has the
// replacement with a completion handler; the old call waits for it (Tumult Hype: Preview in Browser).
// Test aids: REEF_OPEN_URL_LOG=file appends the URLs that would be opened (and the application) to the file instead of
// opening them; REEF_SAVE_PANEL="path|path..." answers save and open panels with those paths in turn, without showing them.

#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static const char *openLog;

static void logOpen(NSArray<NSURL *> *urls, NSURL *app) {
    FILE *f = fopen(openLog, "a");
    if (!f) return;
    for (NSURL *url in urls)
        fprintf(f, "%s %s\n", url.absoluteString.UTF8String, app ? app.path.UTF8String : "-");
    fclose(f);
}

static NSRunningApplication *workspaceOpenURLsOptions(NSWorkspace *self, SEL _cmd, NSArray<NSURL *> *urls, NSURL *app,
                                                      NSWorkspaceLaunchOptions options, NSDictionary *configuration, NSError **error) {
    if (openLog) {
        logOpen(urls, app);
        return [NSRunningApplication currentApplication];
    }
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    config.activates = !(options & NSWorkspaceLaunchWithoutActivation);
    __block BOOL done = NO;
    __block NSRunningApplication *result = nil;
    __block NSError *failure = nil;
    [self openURLs:urls withApplicationAtURL:app configuration:config completionHandler:^(NSRunningApplication *running, NSError *e) {
        result = running;
        failure = e;
        done = YES;
    }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done && [limit timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    if (!done) return [NSRunningApplication currentApplication];   // still starting: Apple's call does not wait that long either
    if (error) *error = failure;
    return failure ? nil : (result ?: [NSRunningApplication currentApplication]);
}

static void (*originalOpenURLsCompletion)(id, SEL, NSArray *, NSURL *, id, id);
static void workspaceOpenURLsLogged(NSWorkspace *self, SEL _cmd, NSArray<NSURL *> *urls, NSURL *app, id config,
                                    void (^handler)(NSRunningApplication *, NSError *)) {
    logOpen(urls, app);
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler([NSRunningApplication currentApplication], nil); });
}

static BOOL (*originalOpenURL)(id, SEL, NSURL *);
static BOOL workspaceOpenURLLogged(NSWorkspace *self, SEL _cmd, NSURL *url) {
    logOpen(@[url], nil);
    return YES;
}

static const char *savePath;
static NSArray<NSString *> *savePaths;
static NSUInteger savePanels;   // panels answered so far: the last one answered uses savePaths[savePanels - 1]
static NSModalResponse panelRunModal(NSSavePanel *self, SEL _cmd) { savePanels++; return NSModalResponseOK; }
static void panelBeginSheet(NSSavePanel *self, SEL _cmd, NSWindow *window, void (^handler)(NSModalResponse)) {
    savePanels++;
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(NSModalResponseOK); });
}
static NSURL *panelURL(NSSavePanel *self, SEL _cmd) {
    if (!savePaths) savePaths = [[NSString stringWithUTF8String:savePath] componentsSeparatedByString:@"|"];
    NSUInteger i = savePanels ? MIN(savePanels - 1, savePaths.count - 1) : 0;
    fprintf(stderr, "panel: %s\n", savePaths[i].UTF8String);
    return [NSURL fileURLWithPath:savePaths[i]];
}
static NSArray *panelURLs(NSSavePanel *self, SEL _cmd) { return @[panelURL(self, _cmd)]; }

__attribute__((constructor)) static void ReefWorkspace(void) {
    openLog = getenv("REEF_OPEN_URL_LOG");
    Class ws = [NSWorkspace class];
    class_addMethod(ws, NSSelectorFromString(@"openURLs:withApplicationAtURL:options:configuration:error:"), (IMP)workspaceOpenURLsOptions,
                    "@@:@@Q@^@");
    if (openLog) {
        Method m = class_getInstanceMethod(ws, @selector(openURLs:withApplicationAtURL:configuration:completionHandler:));
        if (m) originalOpenURLsCompletion = (void (*)(id, SEL, NSArray *, NSURL *, id, id))method_setImplementation(m, (IMP)workspaceOpenURLsLogged);
        m = class_getInstanceMethod(ws, @selector(openURL:));
        if (m) originalOpenURL = (BOOL (*)(id, SEL, NSURL *))method_setImplementation(m, (IMP)workspaceOpenURLLogged);
    }
    savePath = getenv("REEF_SAVE_PANEL");
    if (savePath) {
        Class panel = [NSSavePanel class];
        method_setImplementation(class_getInstanceMethod(panel, @selector(runModal)), (IMP)panelRunModal);
        method_setImplementation(class_getInstanceMethod(panel, @selector(beginSheetModalForWindow:completionHandler:)), (IMP)panelBeginSheet);
        method_setImplementation(class_getInstanceMethod(panel, @selector(URL)), (IMP)panelURL);
        Method urls = class_getInstanceMethod([NSOpenPanel class], @selector(URLs));
        if (urls) method_setImplementation(urls, (IMP)panelURLs);
    }
}
