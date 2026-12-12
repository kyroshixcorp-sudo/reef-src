// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Files named on the command line are opened at launch, as macOS's AppKit does when an application's executable is
// started with paths (`TextEdit.app/Contents/MacOS/TextEdit file.txt` opens the file). Arguments
// of the form `-Key value` belong to the argument defaults domain and are skipped, as is `-psn_...`. The files go the
// way of an open-documents Apple event: the delegate's application:openURLs:, else application:openFiles:, else
// application:openFile: per file, else the shared document controller.

#import <AppKit/AppKit.h>

static NSArray<NSURL *> *ReefArgumentFiles(void) {
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSUInteger i = 1; i < arguments.count; i++) {
        NSString *a = arguments[i];
        if ([a hasPrefix:@"-psn_"]) continue;
        if ([a hasPrefix:@"-"]) { i++; continue; } // -Key value
        if (![a isAbsolutePath]) a = [files.currentDirectoryPath stringByAppendingPathComponent:a];
        if ([files fileExistsAtPath:a]) [urls addObject:[NSURL fileURLWithPath:a.stringByStandardizingPath]];
    }
    return urls;
}

static void ReefOpenArgumentFiles(NSArray<NSURL *> *urls) {
    id<NSApplicationDelegate> delegate = NSApp.delegate;
    if ([delegate respondsToSelector:@selector(application:openURLs:)]) {
        [delegate application:NSApp openURLs:urls];
        return;
    }
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    for (NSURL *url in urls) [paths addObject:url.path];
    if ([delegate respondsToSelector:@selector(application:openFiles:)]) {
        [delegate application:NSApp openFiles:paths];
        return;
    }
    if ([delegate respondsToSelector:@selector(application:openFile:)]) {
        for (NSString *path in paths) [delegate application:NSApp openFile:path];
        return;
    }
    for (NSURL *url in urls)
        [NSDocumentController.sharedDocumentController openDocumentWithContentsOfURL:url display:YES
            completionHandler:^(NSDocument *document, BOOL alreadyOpen, NSError *error) {
                if (error) fprintf(stderr, "reef: cannot open %s: %s\n", url.path.UTF8String, error.localizedDescription.UTF8String);
            }];
}

__attribute__((constructor)) static void ReefOpenArgumentsAtLaunch(void) {
    NSArray<NSURL *> *urls = ReefArgumentFiles();
    if (!urls.count) return;
    // The open-documents event arrives after applicationWillFinishLaunching: and before applicationDidFinishLaunching:.
    __block id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillFinishLaunchingNotification object:nil
        queue:nil usingBlock:^(NSNotification *note) {
            [NSNotificationCenter.defaultCenter removeObserver:observer];
            CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ ReefOpenArgumentFiles(urls); });
            CFRunLoopWakeUp(CFRunLoopGetMain());
        }];
}
