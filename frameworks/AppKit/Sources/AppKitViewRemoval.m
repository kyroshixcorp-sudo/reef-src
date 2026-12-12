// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// A view being removed from its superview stays alive until the removal is over. Reef's
// -[NSView removeFromSuperviewWithoutNeedingDisplay] drops the superview's reference (the subviews array) and then
// still reports the removal to the superview's layout (AKLayoutSubviewRemoved), which retained a freed view when the
// superview held the last reference. Keynote's template chooser hits this: NSClipView setDocumentView: removes the
// placeholder document view that TemplateChooserOrthogonalSectionScrollView put there. On macOS removing such a view
// is safe; it is released once removeFromSuperview returns.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>

static void (*originalRemove)(__unsafe_unretained id, SEL);
static void (*originalRemoveQuietly)(__unsafe_unretained id, SEL);

// The extra reference goes to the autorelease pool, so the view outlives every step of the removal.
static void removeKeepingAlive(__unsafe_unretained id self, SEL _cmd) {
    CFAutorelease(CFBridgingRetain(self));
    originalRemove(self, _cmd);
}
static void removeQuietlyKeepingAlive(__unsafe_unretained id self, SEL _cmd) {
    CFAutorelease(CFBridgingRetain(self));
    originalRemoveQuietly(self, _cmd);
}

__attribute__((constructor)) static void ReefKeepRemovedViewAlive(void) {
    Method m = class_getInstanceMethod([NSView class], @selector(removeFromSuperview));
    if (m) originalRemove = (void (*)(__unsafe_unretained id, SEL))method_setImplementation(m, (IMP)removeKeepingAlive);
    m = class_getInstanceMethod([NSView class], @selector(removeFromSuperviewWithoutNeedingDisplay));
    if (m) originalRemoveQuietly = (void (*)(__unsafe_unretained id, SEL))method_setImplementation(m, (IMP)removeQuietlyKeepingAlive);
}
