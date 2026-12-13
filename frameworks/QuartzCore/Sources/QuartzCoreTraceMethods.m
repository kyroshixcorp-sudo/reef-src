// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Debug aid: REEF_TRACE_METHODS="Class:selector,Class:selector..." prints every call of those instance methods (time,
// thread, receiver and the first four arguments as raw words) to stderr, without stopping the process as a debugger
// does (a race that a debugger hides shows with this). Only for methods whose arguments are integers or pointers
// (x86-64: they arrive in registers, so the logging trampoline passes them on unchanged).

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <pthread.h>

typedef void *(*ReefWordIMP)(id, SEL, void *, void *, void *, void *);

static void ReefTraceOne(NSString *spec)
{
    NSArray *parts = [spec componentsSeparatedByString:@":"];
    if (parts.count < 2) return;
    Class cls = NSClassFromString(parts[0]);
    NSString *selName = [[parts subarrayWithRange:NSMakeRange(1, parts.count - 1)] componentsJoinedByString:@":"];
    SEL sel = NSSelectorFromString(selName);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) {
        fprintf(stderr, "trace: no method %s\n", spec.UTF8String);
        return;
    }
    ReefWordIMP original = (ReefWordIMP)method_getImplementation(m);
    const char *label = strdup(spec.UTF8String);
    IMP traced = imp_implementationWithBlock(^void *(id self, void *a, void *b, void *c, void *d) {
        fprintf(stderr, "trace %.3f %s %s %p %p %p\n", CACurrentMediaTime(), pthread_main_np() ? "main" : "other", label,
                (__bridge void *)self, a, b);
        return original(self, sel, a, b, c, d);
    });
    // Install on the class that defines it, so subclasses that call super are traced once.
    if (!class_addMethod(cls, sel, traced, method_getTypeEncoding(m))) method_setImplementation(m, traced);
}

__attribute__((constructor)) static void ReefTraceMethods(void)
{
    const char *env = getenv("REEF_TRACE_METHODS");
    if (!env || !*env) return;
    NSString *list = [NSString stringWithUTF8String:env];
    // The app's own classes are there once it runs.
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSString *spec in [list componentsSeparatedByString:@","]) ReefTraceOne(spec);
    });
}
