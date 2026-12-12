// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// Child windows (-[NSWindow addChildWindow:ordered:]). On macOS a child window keeps its place relative to its parent
// and moves with it; it is drawn above the parent. Reef's AppKit only records the relation and orders the child in, so
// the child becomes a toplevel of its own that the Wayland compositor places anywhere (Tumult Hype: the scene overlay
// window lands away from the scene editor). Reef's AppKit already has popups tied to a parent window
// (-_setPopupParent:origin:, used for menus): a borderless child is made such a popup, without a pointer grab, at its
// place relative to the parent. The popup setup also clears opacity and background, which are kept as the app set them.

#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@interface NSWindow (ReefPopup)
- (void)_setPopupParent:(NSWindow *)parent origin:(NSPoint)origin;
- (void)_setPopupGrabsPointer:(BOOL)grabs;
- (NSWindow *)_popupParent;
@end

static void (*originalAddChild)(id, SEL, NSWindow *, NSWindowOrderingMode);
static void (*originalSetFrame)(id, SEL, NSRect, BOOL);
static const void *PopupOriginKey = &PopupOriginKey;

static BOOL wantsPopup(NSWindow *child, NSWindow *parent) {
    return child && parent && child != parent && !(child.styleMask & NSWindowStyleMaskTitled) &&
           [child respondsToSelector:@selector(_setPopupParent:origin:)];
}

// Makes the child a popup of the parent at its current place; again when that place changes. A child without a size
// yet (apps often add the child first and give it its frame later) waits for its frame.
static void attachAsPopup(NSWindow *child, NSWindow *parent, BOOL adding) {
    NSRect frame = child.frame, parentFrame = parent.frame;
    if (frame.size.width <= 0 || frame.size.height <= 0)
        return;
    // origin: from the parent's left edge and bottom edge to the child's top left corner
    NSPoint origin = NSMakePoint(frame.origin.x - parentFrame.origin.x, NSMaxY(frame) - parentFrame.origin.y);
    NSValue *previous = objc_getAssociatedObject(child, PopupOriginKey);
    if (previous && NSEqualPoints(previous.pointValue, origin) && [child _popupParent] == parent)
        return;
    objc_setAssociatedObject(child, PopupOriginKey, [NSValue valueWithPoint:origin], OBJC_ASSOCIATION_RETAIN);
    BOOL wasVisible = child.visible;
    BOOL opaque = child.opaque;
    NSColor *background = child.backgroundColor;
    if (wasVisible)
        [child orderOut:nil];   // its host window is made again, as a popup at the new place
    [child _setPopupParent:parent origin:origin];
    [child _setPopupGrabsPointer:NO];
    child.opaque = opaque;
    child.backgroundColor = background;
    if (getenv("REEF_LOG_CHILD_WINDOWS"))
        fprintf(stderr, "child window %s %s of %s as popup at %s\n", object_getClassName(child), NSStringFromRect(frame).UTF8String,
                object_getClassName(parent), NSStringFromPoint(origin).UTF8String);
    if (wasVisible && !adding && parent.visible)
        [child orderWindow:NSWindowAbove relativeTo:parent.windowNumber];
}

static void reefAddChildWindow(NSWindow *self, SEL _cmd, NSWindow *child, NSWindowOrderingMode place) {
    if (wantsPopup(child, self))
        attachAsPopup(child, self, YES);
    originalAddChild(self, _cmd, child, place);
}

static void reefSetFrame(NSWindow *self, SEL _cmd, NSRect frame, BOOL display) {
    originalSetFrame(self, _cmd, frame, display);
    NSWindow *parent = self.parentWindow;
    if (parent && wantsPopup(self, parent))
        attachAsPopup(self, parent, NO);
}

__attribute__((constructor)) static void ReefChildWindows(void) {
    Method m = class_getInstanceMethod([NSWindow class], @selector(addChildWindow:ordered:));
    if (m)
        originalAddChild = (void (*)(id, SEL, NSWindow *, NSWindowOrderingMode))method_setImplementation(m, (IMP)reefAddChildWindow);
    m = class_getInstanceMethod([NSWindow class], @selector(setFrame:display:));
    if (m)
        originalSetFrame = (void (*)(id, SEL, NSRect, BOOL))method_setImplementation(m, (IMP)reefSetFrame);
}
