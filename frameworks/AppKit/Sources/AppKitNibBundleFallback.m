// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// -[NSNib initWithNibNamed:bundle:] looks in the main bundle when the nib is not in the given bundle. Observed on
// the macOS 26.7 VM: NSNib with TSApplication.framework's bundle and "TemplateChooserSidebarView" (a nib that only
// the app's Base.lproj has) reports "could not load the nib ... in bundle NSBundle <main bundle>", i.e. the last place
// searched is the main bundle. Keynote/Pages/Numbers' template chooser relies on this: its view controllers live in
// TSApplication.framework (Bundle(for:) gives that framework) and their nibs in the app. NSViewController's loadView
// goes through the same initializer.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>

@interface NSNib (ReefNibPath)
+ (NSString *)_pathForNibNamed:(NSString *)name bundle:(NSBundle *)bundle;
@end

static id (*originalInit)(id, SEL, NSString *, NSBundle *);

static id initWithNibNamedBundle(id self, SEL _cmd, NSString *name, NSBundle *bundle) {
    NSBundle *main = [NSBundle mainBundle];
    if (name && bundle && bundle != main && [NSNib respondsToSelector:@selector(_pathForNibNamed:bundle:)] &&
        ![NSNib _pathForNibNamed:name bundle:bundle] && [NSNib _pathForNibNamed:name bundle:main])
        bundle = main;
    return originalInit(self, _cmd, name, bundle);
}

__attribute__((constructor)) static void ReefNibMainBundleFallback(void) {
    Method m = class_getInstanceMethod([NSNib class], @selector(initWithNibNamed:bundle:));
    if (m) originalInit = (id (*)(id, SEL, NSString *, NSBundle *))method_setImplementation(m, (IMP)initWithNibNamedBundle);
}
