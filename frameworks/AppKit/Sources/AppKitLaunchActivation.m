// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// On macOS an application becomes active when the window server's activation event reaches it, which is after
// -[NSApplication finishLaunching] has returned and the main run loop has run the work queued during
// applicationDidFinishLaunching: (performSelectorOnMainThread:..., dispatch_async to the main queue). Reef's
// finishLaunching updated the active state inline, so applicationDidBecomeActive: came before that queued work.
// Photo Booth starts its camera preview from applicationDidBecomeActive: (-[PBView setVideoRunning:YES]) and only
// once the camera was chosen by -[PBApplicationControl _finishLaunching], which applicationDidFinishLaunching:
// queues with performSelectorOnMainThread:withObject:waitUntilDone:NO; with the early activation the preview never
// started. The update of the active state made during finishLaunching now runs on a later turn of the run loop.

#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static BOOL reefInFinishLaunching;
static BOOL reefActivationPending;
static IMP reefOriginalFinishLaunching;
static IMP reefOriginalUpdateActive;

static void ReefFinishLaunching(id self, SEL _cmd)
{
    reefInFinishLaunching = YES;
    ((void (*)(id, SEL))reefOriginalFinishLaunching)(self, _cmd);
    reefInFinishLaunching = NO;
}

static void ReefUpdateActive(id self, SEL _cmd)
{
    if (reefInFinishLaunching) {
        if (!reefActivationPending) {
            reefActivationPending = YES;
            // A timer of the main run loop fires after the blocks and sources already queued.
            [self performSelector:_cmd withObject:nil afterDelay:0];
        }
        return;
    }
    reefActivationPending = NO;
    ((void (*)(id, SEL))reefOriginalUpdateActive)(self, _cmd);
}

__attribute__((constructor)) static void ReefDeferLaunchActivation(void)
{
    if (getenv("REEF_ACTIVATE_INLINE")) return;
    Class app = objc_getClass("NSApplication");
    Method finish = class_getInstanceMethod(app, @selector(finishLaunching));
    Method update = class_getInstanceMethod(app, NSSelectorFromString(@"_updateActive"));
    if (!finish || !update) return;
    reefOriginalFinishLaunching = method_setImplementation(finish, (IMP)ReefFinishLaunching);
    reefOriginalUpdateActive = method_setImplementation(update, (IMP)ReefUpdateActive);
}
