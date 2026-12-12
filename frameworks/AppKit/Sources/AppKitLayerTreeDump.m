// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Debug aids (environment variables, nothing happens without them).
// REEF_DUMP_LAYER_TREE=<seconds> prints, after that many seconds, the whole Core Animation layer tree of
// every window (class, frame, hidden, opacity, transform when not identity), sublayers included, which the view dump
// (-ReefDumpViews) does not descend into.

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/objc-exception.h>

static void ReefDumpLayer(CALayer *layer, int depth)
{
    CATransform3D t = layer.transform;
    fprintf(stderr, "%*s%s %p name %s bg %s frame %s%s%s opacity %.2f%s%s sublayers %lu\n", depth * 2, "", object_getClassName(layer),
            (__bridge void *)layer, layer.name.UTF8String ?: "-",
            layer.backgroundColor ? [NSColor colorWithCGColor:layer.backgroundColor].description.UTF8String : "-", NSStringFromRect(NSRectFromCGRect(layer.frame)).UTF8String, layer.hidden ? " hidden" : "", layer.geometryFlipped ? " geometryFlipped" : "",
            layer.opacity, CATransform3DIsIdentity(t) ? "" : " transformed",
            layer.delegate ? [NSString stringWithFormat:@" delegate %s", object_getClassName(layer.delegate)].UTF8String : "",
            (unsigned long)layer.sublayers.count);
    for (CALayer *sub in layer.sublayers) ReefDumpLayer(sub, depth + 1);
}

__attribute__((constructor)) static void ReefLayerTreeDumpAtLaunch(void)
{
    const char *after = getenv("REEF_DUMP_LAYER_TREE");
    if (!after) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(atof(after) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (NSWindow *window in NSApp.windows) {
            fprintf(stderr, "window \"%s\"\n", window.title.UTF8String);
            NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObject:window.contentView];
            while (views.count) {
                NSView *view = views.firstObject;
                [views removeObjectAtIndex:0];
                if (view.layer) {
                    fprintf(stderr, " view %s\n", object_getClassName(view));
                    ReefDumpLayer(view.layer, 1);
                }
                [views addObjectsFromArray:view.subviews];
            }
        }
    });
}

// Debug aid: REEF_LOG_NOTIFICATION=<name> prints each posting of that notification (thread and object).
__attribute__((constructor)) static void ReefLogNotificationAtLaunch(void)
{
    const char *name = getenv("REEF_LOG_NOTIFICATION");
    if (!name) return;
    [NSNotificationCenter.defaultCenter addObserverForName:@(name) object:nil queue:nil usingBlock:^(NSNotification *note) {
        fprintf(stderr, "notification %s object %s main %d\n", name, object_getClassName(note.object), NSThread.isMainThread);
    }];
}

// Debug aid: REEF_DEBUG_WATCH_REMOVE=<class> prints the call stack of every -removeFromSuperlayer sent to that class.
__attribute__((constructor)) static void ReefWatchRemove(void)
{
    const char *cls = getenv("REEF_DEBUG_WATCH_REMOVE");
    if (!cls) return;
    Class c = objc_getClass(cls);
    fprintf(stderr, "watch %s: class %p\n", cls, (__bridge void *)c);
    if (!c) return;
    Method m = class_getInstanceMethod(c, @selector(removeFromSuperlayer));
    IMP orig = method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(id self) {
        fprintf(stderr, "removeFromSuperlayer sent to %s %p\n%s\n", cls, (__bridge void *)self, NSThread.callStackSymbols.description.UTF8String);
        ((void (*)(id, SEL))orig)(self, @selector(removeFromSuperlayer));
    }));
}

// REEF_LOG_EXCEPTIONS=1 prints every Objective-C exception thrown (name, reason, call stack) before it unwinds.
static objc_exception_preprocessor reefPreviousPreprocessor;
static id ReefLogException(id exception)
{
    if ([exception isKindOfClass:[NSException class]]) {
        NSException *e = exception;
        fprintf(stderr, "exception %s: %s\n%s\n", e.name.UTF8String, e.reason.UTF8String,
                NSThread.callStackSymbols.description.UTF8String);
    }
    return reefPreviousPreprocessor ? reefPreviousPreprocessor(exception) : exception;
}
__attribute__((constructor)) static void ReefLogExceptionsAtLaunch(void)
{
    if (getenv("REEF_LOG_EXCEPTIONS")) reefPreviousPreprocessor = objc_setExceptionPreprocessor(ReefLogException);
}
