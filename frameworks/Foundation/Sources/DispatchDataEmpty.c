// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// dispatch_data_empty is a global object that releasing never frees. Observed on the macOS 26.7 VM: objc_release and
// dispatch_release of dispatch_data_empty, three times each, leave it usable. In Reef its class OS_dispatch_data
// inherits NSData's (NSObject's) reference counting, so a release freed the static object: "free(): invalid pointer"
// when a dispatch I/O read operation ends (libdispatch's io.c releases its initial empty data), e.g. when Keynote,
// Pages or Numbers create a document. OS_dispatch_data gets retain/release that leave the empty object alone.
// Plain C (no ARC): returning self from these must not retain it.
#include <dispatch/dispatch.h>
#include <objc/runtime.h>
#include <dlfcn.h>
#include <stdint.h>

typedef void *obj;
// the root implementations take only the object
static obj (*rootRetain)(obj);
static void (*rootRelease)(obj);
static obj (*rootAutorelease)(obj);
static uintptr_t (*rootRetainCount)(obj);
static const void *empty;

static obj retainData(obj self, SEL _cmd) { return self == empty ? self : rootRetain(self); }
static void releaseData(obj self, SEL _cmd) { if (self != empty) rootRelease(self); }
static obj autoreleaseData(obj self, SEL _cmd) { return self == empty ? self : rootAutorelease(self); }
static uintptr_t retainCountData(obj self, SEL _cmd) { return self == empty ? UINTPTR_MAX : rootRetainCount(self); }

__attribute__((constructor)) static void ReefImmortalEmptyDispatchData(void) {
    Class data = objc_getClass("OS_dispatch_data");
    if (!data) return;
    empty = (const void *)dispatch_data_empty;
    // NSObject's methods call objc_retain/objc_release, which would come back here: use the runtime's root ones.
    rootRetain = (obj (*)(obj))dlsym(RTLD_DEFAULT, "_objc_rootRetain");
    rootRelease = (void (*)(obj))dlsym(RTLD_DEFAULT, "_objc_rootRelease");
    rootAutorelease = (obj (*)(obj))dlsym(RTLD_DEFAULT, "_objc_rootAutorelease");
    rootRetainCount = (uintptr_t (*)(obj))dlsym(RTLD_DEFAULT, "_objc_rootRetainCount");
    if (!rootRetain || !rootRelease || !rootAutorelease || !rootRetainCount) return;
    class_addMethod(data, sel_registerName("retain"), (IMP)retainData, "@@:");
    class_addMethod(data, sel_registerName("release"), (IMP)releaseData, "v@:");
    class_addMethod(data, sel_registerName("autorelease"), (IMP)autoreleaseData, "@@:");
    class_addMethod(data, sel_registerName("retainCount"), (IMP)retainCountData, "Q@:");
}
