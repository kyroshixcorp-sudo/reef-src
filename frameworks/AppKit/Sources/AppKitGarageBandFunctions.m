// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// AppKit functions GarageBand imports and Reef's AppKit lacks.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <ctype.h>
#import <pthread.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>

void NSAccessibilityUnregisterUniqueIdForUIElement(id element) {}

// Classic Mac 'TEXT' + 'styl' data: the plain text, in the system font
NSAttributedString *NSAttributedStringFromMacSimpleTextData(NSData *text, NSData *style) {
    if (!text) return nil;
    NSString *s = [[NSString alloc] initWithData:text encoding:NSMacOSRomanStringEncoding];
    return s ? [[NSAttributedString alloc] initWithString:s] : nil;
}

// Private text cell helpers: the size a cell's text needs, and editing through the field editor
NSSize _NSTextCellSize(NSCell *cell, NSSize size) {
    return [cell respondsToSelector:@selector(cellSizeForBounds:)] ? [cell cellSizeForBounds:NSMakeRect(0, 0, size.width, size.height)] : NSZeroSize;
}
void _NSEditTextCell(NSCell *cell, NSRect frame, NSView *view, NSText *editor, id delegate, NSEvent *event) {
    [cell editWithFrame:frame inView:view editor:editor delegate:delegate event:event];
}

// The window server connection of the application (private)
@interface NSApplication (ReefContextID)
- (int)contextID;
@end
@implementation NSApplication (ReefContextID)
- (int)contextID { return getpid(); }
@end

// Test aid: REEF_PRESS="seconds:Title;seconds:Title ..." presses the button with that title (in any window) that
// many seconds after launch, also during modal sessions; REEF_PRESS_LIST=seconds prints the buttons of every window.
static NSButton *ReefFindButton(NSView *v, NSString *title) {
    if ([v isKindOfClass:[NSButton class]] && !v.hidden && [((NSButton *)v).title isEqualToString:title]) return (NSButton *)v;
    for (NSView *s in v.subviews) {
        NSButton *b = ReefFindButton(s, title);
        if (b) return b;
    }
    return nil;
}

// Test aid: REEF_COLORWELL="seconds:N:#rrggbb;..." gives the Nth visible colour well (counted in the key window,
// then in the other windows, depth first) that colour as a user would: its value binding is updated and its action sent.
static Class ReefCollectClass;
static void ReefCollectWells(NSView *v, NSMutableArray *wells) {
    if (v.hidden) return;
    if ([v isKindOfClass:ReefCollectClass ?: [NSColorWell class]]) [wells addObject:v];
    for (NSView *s in v.subviews) ReefCollectWells(s, wells);
}

__attribute__((constructor)) static void ReefColorWells(void);

static void ReefListButtons(NSView *v, int depth) {
    if ([v isKindOfClass:[NSSlider class]])
        fprintf(stderr, "  slider %s %g..%g = %g\n", NSStringFromRect([v convertRect:v.bounds toView:nil]).UTF8String,
                ((NSSlider *)v).minValue, ((NSSlider *)v).maxValue, ((NSSlider *)v).doubleValue);
    if ([v isKindOfClass:[NSColorWell class]])
        fprintf(stderr, "  colorwell %s%s\n", NSStringFromRect([v convertRect:v.bounds toView:nil]).UTF8String, v.hidden ? " hidden" : "");
    if ([v isKindOfClass:[NSButton class]])
        fprintf(stderr, "  button '%s' %s%s target=%s action=%s\n", ((NSButton *)v).title.UTF8String, NSStringFromRect([v convertRect:v.bounds toView:nil]).UTF8String,
                v.hidden ? " hidden" : "", object_getClassName(((NSButton *)v).target), sel_getName(((NSButton *)v).action));
    for (NSView *s in v.subviews) ReefListButtons(s, depth + 1);
}

static void ReefOnMain(double seconds, void (^inner)(void)) {
    // flushed: apps may reopen stderr on a buffered log file (Tumult Hype: ~/Library/Logs/HypeLog.txt)
    void (^block)(void) = ^{ inner(); fflush(stderr); };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_global_queue(0, 0), ^{
        CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, block);
        CFRunLoopPerformBlock(CFRunLoopGetMain(), (__bridge CFStringRef)NSModalPanelRunLoopMode, block);
        CFRunLoopWakeUp(CFRunLoopGetMain());
    });
}

static void ReefPressLater(NSString *title, double seconds, int tries) {
    // the block is queued in two run loop modes: it runs once per try (a set of "title#seconds" keys stopped every
    // retry after the first, so a button that came later than one second was never pressed)
    __block BOOL done = NO;
    ReefOnMain(seconds, ^{
        if (done) return;
        done = YES;
        for (NSWindow *w in NSApp.windows) {
            NSButton *b = w.visible ? ReefFindButton(w.contentView.superview ?: w.contentView, title) : nil;
            if (b) {
                fprintf(stderr, "press: '%s' in '%s'\n", title.UTF8String, w.title.UTF8String);
                [b performClick:nil];
                return;
            }
        }
        if (tries > 0) ReefPressLater(title, 1, tries - 1);
        else fprintf(stderr, "press: no button '%s'\n", title.UTF8String);
    });
}

// The button is looked for once a second for 60 seconds from the given time.
__attribute__((constructor)) static void ReefPressButtons(void) {
    const char *list = getenv("REEF_PRESS_LIST");
    if (list) {
        ReefOnMain(atof(list), ^{
            static BOOL done;
            if (done) return;
            done = YES;
            for (NSWindow *w in NSApp.windows) {
                fprintf(stderr, "window '%s' %s %s visible=%d key=%d opaque=%d level=%ld parent=%s children=%lu\n", w.title.UTF8String, object_getClassName(w),
                        NSStringFromRect(w.frame).UTF8String, w.visible, w.keyWindow, w.opaque, (long)w.level,
                        w.parentWindow ? object_getClassName(w.parentWindow) : "-", (unsigned long)w.childWindows.count);
                ReefListButtons(w.contentView.superview ?: w.contentView, 1);
                for (NSToolbarItem *item in w.toolbar.items)
                    fprintf(stderr, "  toolbar item '%s' label '%s' action=%s view=%s\n", item.itemIdentifier.UTF8String, item.label.UTF8String,
                            sel_getName(item.action), object_getClassName(item.view));
            }
        });
    }
    const char *press = getenv("REEF_PRESS");
    if (!press) return;
    // presses happen in order: each waits for the previous one's window
    double t = 0;
    for (NSString *item in [[NSString stringWithUTF8String:press] componentsSeparatedByString:@";"]) {
        NSRange colon = [item rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        t = [[item substringToIndex:colon.location] doubleValue];
        ReefPressLater([item substringFromIndex:colon.location + 1], t, 60);
    }
}

static NSColor *ReefColorFromHex(NSString *hex) {
    unsigned value = 0;
    [[NSScanner scannerWithString:[hex stringByReplacingOccurrencesOfString:@"#" withString:@""]] scanHexInt:&value];
    return [NSColor colorWithSRGBRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0 blue:(value & 255) / 255.0 alpha:1];
}

// Test aid: REEF_SLIDER="seconds:N:value;..." moves the Nth visible slider (counted as for REEF_COLORWELL) to the value.
__attribute__((constructor)) static void ReefSliders(void) {
    const char *spec = getenv("REEF_SLIDER");
    if (!spec) return;
    for (NSString *item in [[NSString stringWithUTF8String:spec] componentsSeparatedByString:@";"]) {
        NSArray *parts = [item componentsSeparatedByString:@":"];
        if (parts.count != 3) continue;
        NSUInteger index = [parts[1] integerValue];
        double value = [parts[2] doubleValue];
        __block BOOL done = NO;
        ReefOnMain([parts[0] doubleValue], ^{
            if (done) return;
            done = YES;
            NSMutableArray *sliders = [NSMutableArray array];
            NSMutableArray *windows = [NSApp.windows mutableCopy];
            if (NSApp.keyWindow) { [windows removeObject:NSApp.keyWindow]; [windows insertObject:NSApp.keyWindow atIndex:0]; }
            ReefCollectClass = [NSSlider class];
            for (NSWindow *w in windows)
                if (w.visible) ReefCollectWells(w.contentView.superview ?: w.contentView, sliders);
            ReefCollectClass = nil;
            if (index >= sliders.count) { fprintf(stderr, "slider: no slider %lu\n", (unsigned long)index); return; }
            NSSlider *slider = sliders[index];
            slider.doubleValue = value;
            NSDictionary *binding = [slider infoForBinding:NSValueBinding];
            if (binding) [binding[NSObservedObjectKey] setValue:@(value) forKeyPath:binding[NSObservedKeyPathKey]];
            if (slider.action) [NSApp sendAction:slider.action to:slider.target from:slider];
            fprintf(stderr, "slider: %lu = %g (binding %s)\n", (unsigned long)index, value, binding ? "yes" : "no");
        });
    }
}

__attribute__((constructor)) static void ReefColorWells(void) {
    const char *spec = getenv("REEF_COLORWELL");
    if (!spec) return;
    for (NSString *item in [[NSString stringWithUTF8String:spec] componentsSeparatedByString:@";"]) {
        NSArray *parts = [item componentsSeparatedByString:@":"];
        if (parts.count != 3) continue;
        NSUInteger index = [parts[1] integerValue];
        NSColor *color = ReefColorFromHex(parts[2]);
        __block BOOL done = NO;
        ReefOnMain([parts[0] doubleValue], ^{
            if (done) return;
            done = YES;
            NSMutableArray *wells = [NSMutableArray array];
            NSMutableArray *windows = [NSApp.windows mutableCopy];
            if (NSApp.keyWindow) { [windows removeObject:NSApp.keyWindow]; [windows insertObject:NSApp.keyWindow atIndex:0]; }
            for (NSWindow *w in windows)
                if (w.visible) ReefCollectWells(w.contentView.superview ?: w.contentView, wells);
            if (index >= wells.count) { fprintf(stderr, "colorwell: no well %lu (%lu)\n", (unsigned long)index, (unsigned long)wells.count); return; }
            NSColorWell *well = wells[index];
            well.color = color;
            NSDictionary *binding = [well infoForBinding:NSValueBinding];
            if (binding) [binding[NSObservedObjectKey] setValue:color forKeyPath:binding[NSObservedKeyPathKey]];
            if (well.action) [NSApp sendAction:well.action to:well.target from:well];
            fprintf(stderr, "colorwell: %lu = %s (binding %s)\n", (unsigned long)index, [parts[2] UTF8String], binding ? "yes" : "no");
        });
    }
}

// Test aid: REEF_FOCUS="seconds:ClassName;..." makes the first view of that class in the key window its first responder.
static NSView *ReefFindViewOfClass(NSView *v, Class c) {
    if ([v isKindOfClass:c]) return v;
    for (NSView *s in v.subviews) { NSView *f = ReefFindViewOfClass(s, c); if (f) return f; }
    return nil;
}

__attribute__((constructor)) static void ReefFocusViews(void) {
    const char *spec = getenv("REEF_FOCUS");
    if (!spec) return;
    for (NSString *item in [[NSString stringWithUTF8String:spec] componentsSeparatedByString:@";"]) {
        NSRange colon = [item rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        NSString *name = [item substringFromIndex:colon.location + 1];
        __block BOOL done = NO;
        ReefOnMain([[item substringToIndex:colon.location] doubleValue], ^{
            if (done) return;
            done = YES;
            NSWindow *w = NSApp.keyWindow ?: NSApp.mainWindow;
            NSView *v = ReefFindViewOfClass(w.contentView, NSClassFromString(name));
            BOOL ok = v && [w makeFirstResponder:v];
            fprintf(stderr, "focus: %s %s\n", name.UTF8String, ok ? "ok" : "failed");
        });
    }
}

// Test aid: REEF_SEND="seconds:Window title:selector;..." sends the action message to the controller of that window
// (its window controller, else its delegate), with the window as sender.
__attribute__((constructor)) static void ReefSendActions(void) {
    const char *send = getenv("REEF_SEND");
    if (!send) return;
    for (NSString *item in [[NSString stringWithUTF8String:send] componentsSeparatedByString:@";"]) {
        NSArray *parts = [item componentsSeparatedByString:@":"];
        if (parts.count < 3) continue;
        double seconds = [parts[0] doubleValue];
        NSString *title = parts[1];
        NSString *selector = [[parts subarrayWithRange:NSMakeRange(2, parts.count - 2)] componentsJoinedByString:@":"];
        __block BOOL done = NO;
        ReefOnMain(seconds, ^{
            if (done) return;
            done = YES;
            SEL sel = NSSelectorFromString(selector);
            for (NSWindow *w in NSApp.windows) {
                if (![w.title isEqualToString:title]) continue;
                id target = [w.windowController respondsToSelector:sel] ? w.windowController : [w.delegate respondsToSelector:sel] ? w.delegate : nil;
                fprintf(stderr, "send: %s to %s of '%s'\n", selector.UTF8String, object_getClassName(target), title.UTF8String);
                if (target) [NSApp sendAction:sel to:target from:w];
                return;
            }
            fprintf(stderr, "send: no window '%s'\n", title.UTF8String);
        });
    }
}

// Methods of AppKit classes GarageBand sends that Reef's AppKit lacks (added only where missing)
static const void *ActionMaskKey = &ActionMaskKey;
static const void *OneShotKey = &OneShotKey;
static NSInteger cellSendActionOn(NSCell *self, SEL _cmd, NSInteger mask) {
    NSNumber *old = objc_getAssociatedObject(self, ActionMaskKey);
    objc_setAssociatedObject(self, ActionMaskKey, @(mask), OBJC_ASSOCIATION_RETAIN);
    return old ? old.integerValue : NSEventMaskLeftMouseUp;
}
static void windowSetOneShot(NSWindow *self, SEL _cmd, BOOL value) { objc_setAssociatedObject(self, OneShotKey, @(value), OBJC_ASSOCIATION_RETAIN); }
static BOOL windowIsOneShot(NSWindow *self, SEL _cmd) { return [objc_getAssociatedObject(self, OneShotKey) boolValue]; }
static void ignoreBool(id self, SEL _cmd, BOOL value) {}

__attribute__((constructor)) static void addAppKitMethods(void) {
    class_addMethod([NSCell class], @selector(sendActionOn:), (IMP)cellSendActionOn, "q@:q");
    class_addMethod([NSWindow class], @selector(setOneShot:), (IMP)windowSetOneShot, "v@:c");
    class_addMethod([NSWindow class], @selector(isOneShot), (IMP)windowIsOneShot, "c@:");
    class_addMethod([NSWindow class], sel_registerName("setTitlebarAppearsTransparentWhenFullscreen:"), (IMP)ignoreBool, "v@:c");
}

// The contents of a cell (private): the title of a button cell, else the object value
static id cellContents(NSCell *self, SEL _cmd) {
    if ([self isKindOfClass:[NSButtonCell class]]) return ((NSButtonCell *)self).title;
    return self.objectValue;
}
static id cellAltContents(NSCell *self, SEL _cmd) {
    return [self isKindOfClass:[NSButtonCell class]] ? ((NSButtonCell *)self).alternateTitle : nil;
}
static void cellSetContents(NSCell *self, SEL _cmd, id value) {
    if ([self isKindOfClass:[NSButtonCell class]] && [value isKindOfClass:[NSString class]]) ((NSButtonCell *)self).title = value;
    else self.objectValue = value;
}

__attribute__((constructor)) static void addCellContents(void) {
    class_addMethod([NSCell class], sel_registerName("_contents"), (IMP)cellContents, "@@:");
    class_addMethod([NSCell class], sel_registerName("_altContents"), (IMP)cellAltContents, "@@:");
    class_addMethod([NSCell class], sel_registerName("_setContents:"), (IMP)cellSetContents, "v@:@");
}

// Private AppKit methods that GarageBand's toolkit (MAToolKit) sends to its cells, views and windows (added only
// where Reef's AppKit has none): defaults that draw nothing extra.
static NSDictionary *cellTextAttributes(NSCell *self, SEL _cmd) {
    NSMutableParagraphStyle *p = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    p.alignment = self.alignment;
    p.lineBreakMode = self.lineBreakMode;
    // a mutable dictionary, as AppKit's: callers add their own attributes to it
    return [@{NSFontAttributeName: self.font ?: [NSFont systemFontOfSize:[NSFont systemFontSize]],
              NSForegroundColorAttributeName: self.isEnabled ? [NSColor controlTextColor] : [NSColor disabledControlTextColor],
              NSParagraphStyleAttributeName: p} mutableCopy];
}
static void noRectView(id self, SEL _cmd, NSRect r, id v) {}
static void noArg(id self, SEL _cmd, id a) {}
static void noInt(id self, SEL _cmd, long a) {}
static void noBool(id self, SEL _cmd, BOOL a) {}
static void noArgs(id self, SEL _cmd) {}
static BOOL boolNo(id self, SEL _cmd) { return NO; }
static BOOL boolNoArg(id self, SEL _cmd, id a) { return NO; }
static BOOL boolNoRectView(id self, SEL _cmd, NSRect r, id v) { return NO; }
static id nilResult(id self, SEL _cmd) { return nil; }
static id sameArg(id self, SEL _cmd, id a) { return a; }
static NSRect rectSame(id self, SEL _cmd, NSRect r) { return r; }
static NSRect viewVisibleRect(NSView *self, SEL _cmd) { return self.visibleRect; }
static long cellFocusRing(NSCell *self, SEL _cmd) { return self.focusRingType == NSFocusRingTypeDefault ? NSFocusRingTypeExterior : self.focusRingType; }
static NSAttributedString *cellUnformatted(NSCell *self, SEL _cmd, BOOL b) { return self.attributedStringValue; }
static id viewClipAncestor(NSView *self, SEL _cmd) {
    for (NSView *v = self.superview; v; v = v.superview) if ([v isKindOfClass:[NSClipView class]]) return v;
    return nil;
}
static BOOL viewIsAncestor(NSView *self, SEL _cmd, NSView *v) { return [v isDescendantOf:self]; }
static id windowBorderView(NSWindow *self, SEL _cmd) { return self.contentView.superview; }
static id windowParent(NSWindow *self, SEL _cmd) { return self.parentWindow; }

static void add(Class c, const char *name, IMP imp, const char *types) { class_addMethod(c, sel_registerName(name), imp, types); }

__attribute__((constructor)) static void addToolkitMethods(void) {
    Class cell = [NSCell class], view = [NSView class], window = [NSWindow class], app = [NSApplication class];
    add(cell, "_textAttributes", (IMP)cellTextAttributes, "@@:");
    add(cell, "_drawKeyboardFocusRingWithFrame:inView:", (IMP)noRectView, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}@");
    add(cell, "_drawSortIndicatorIfNecessaryWithFrame:inView:", (IMP)noRectView, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}@");
    add(cell, "_usingAlternateHighlightColorWithFrame:inView:", (IMP)boolNoRectView, "c@:{CGRect={CGPoint=dd}{CGSize=dd}}@");
    add(cell, "_effectiveFocusRingType", (IMP)cellFocusRing, "q@:");
    add(cell, "_shouldShowFocusRingInView:", (IMP)boolNoArg, "c@:@");
    add(cell, "_shouldShowHighlightForSort", (IMP)boolNo, "c@:");
    add(cell, "_setMouseDownFlags:", (IMP)noInt, "v@:i");
    add(cell, "_imageRectWithRect:", (IMP)rectSame, "{CGRect={CGPoint=dd}{CGSize=dd}}@:{CGRect={CGPoint=dd}{CGSize=dd}}");
    add(cell, "_updateInvalidatedObjectValue:", (IMP)noArg, "v@:@");
    add(cell, "_unformattedAttributedStringValue:", (IMP)cellUnformatted, "@@:c");
    add(cell, "_isWhite", (IMP)boolNo, "c@:");
    add(cell, "_setVerticallyCentered:", (IMP)noBool, "v@:c");
    add(cell, "_setEditOnSingleClick:", (IMP)noBool, "v@:c");
    add(cell, "_setLineBorderColor:", (IMP)noArg, "v@:@");
    add(view, "_focusRingClipAncestor", (IMP)nilResult, "@@:");
    add(view, "_focusRingVisibleRect", (IMP)viewVisibleRect, "{CGRect={CGPoint=dd}{CGSize=dd}}@:");
    add(view, "_clipViewAncestor", (IMP)viewClipAncestor, "@@:");
    add(view, "_isAncestorOfViewIdenticalTo:", (IMP)viewIsAncestor, "c@:@");
    add(view, "_findLastViewInKeyViewLoopStartingAtView:", (IMP)sameArg, "@@:@");
    add(view, "_setLastFocusRingView:bleedRegion:", (IMP)noArg, "v@:@{CGRect={CGPoint=dd}{CGSize=dd}}");
    add(window, "_borderView", (IMP)windowBorderView, "@@:");
    add(window, "_parentWindow", (IMP)windowParent, "@@:");
    add(window, "_setDefaultKeyViewLoop", (IMP)noArgs, "v@:");
    add(window, "_setDefaultButtonPaused:", (IMP)noBool, "v@:c");
    add(window, "_defaultButtonPaused", (IMP)boolNo, "c@:");
    add(window, "_setDefaultButtonIndicatorNeedsDisplay", (IMP)noArgs, "v@:");
    add(window, "_startLiveResizeAsTopLevel", (IMP)noArgs, "v@:");
    add(window, "_endLiveResizeAsTopLevel", (IMP)noArgs, "v@:");
    add(window, "_getPositionFromServer", (IMP)noArgs, "v@:");
    add(window, "_setCursorForMouseLocation:", (IMP)noArg, "v@:{CGPoint=dd}");
    add(window, "_windowButtonMouseUp:", (IMP)noArg, "v@:@");
    add(window, "_hasForceCapableTouchDevice", (IMP)boolNo, "c@:");
    add(window, "_eventRelativeToWindow:", (IMP)sameArg, "@@:@");
    add(window, "_setLastFocusRingView:bleedRegion:", (IMP)noArg, "v@:@{CGRect={CGPoint=dd}{CGSize=dd}}");
    add(app, "_cycleWindows:", (IMP)noArg, "v@:@");
    add(app, "_cycleWindowsBackwards:", (IMP)noArg, "v@:@");
    add(object_getClass(app), "_isRunningInIB", (IMP)boolNo, "c@:");
    add(app, "_isRunningInIB", (IMP)boolNo, "c@:");
}

static void textViewChangeBackground(NSTextView *self, SEL _cmd, id sender) {
    if ([sender respondsToSelector:@selector(color)]) self.backgroundColor = [sender color];
}
__attribute__((constructor)) static void addTextViewMethods(void) {
    add([NSTextView class], "changeDocumentBackgroundColor:", (IMP)textViewChangeBackground, "v@:@");
}

// Test aid: REEF_KEYS="seconds:key;seconds:key ..." types into the key window that many seconds after launch.
// A key is a character, Space, Return, Escape, Delete, Tab or an arrow (Left, Right, Up, Down), with "cmd+", "shift+", "alt+" or "ctrl+" in front for
// modifiers, and "/milliseconds" behind to hold it (default 120).
static void ReefPostKeyEvent(NSString *spec) {
    NSEventModifierFlags flags = 0;
    double hold = 0.12;
    NSRange slash = [spec rangeOfString:@"/" options:NSBackwardsSearch];
    if (slash.location != NSNotFound && slash.location > 0) {
        hold = [[spec substringFromIndex:slash.location + 1] doubleValue] / 1000.0;
        spec = [spec substringToIndex:slash.location];
    }
    for (;;) {
        if ([spec hasPrefix:@"cmd+"]) { flags |= NSEventModifierFlagCommand; spec = [spec substringFromIndex:4]; }
        else if ([spec hasPrefix:@"shift+"]) { flags |= NSEventModifierFlagShift; spec = [spec substringFromIndex:6]; }
        else if ([spec hasPrefix:@"alt+"]) { flags |= NSEventModifierFlagOption; spec = [spec substringFromIndex:4]; }
        else if ([spec hasPrefix:@"ctrl+"]) { flags |= NSEventModifierFlagControl; spec = [spec substringFromIndex:5]; }
        else break;
    }
    NSString *chars = spec;
    unsigned short code = 0;
    if ([spec isEqualToString:@"Space"]) { chars = @" "; code = 49; }
    else if ([spec isEqualToString:@"Return"]) { chars = @"\r"; code = 36; }
    else if ([spec isEqualToString:@"Escape"]) { chars = @"\x1b"; code = 53; }
    else if ([spec isEqualToString:@"Delete"]) { chars = @"\x7f"; code = 51; }
    else if ([spec isEqualToString:@"Tab"]) { chars = @"\t"; code = 48; }
    else if ([@[@"Left", @"Right", @"Down", @"Up"] containsObject:spec]) {
        NSUInteger i = [@[@"Left", @"Right", @"Down", @"Up"] indexOfObject:spec];
        unichar c = (unichar)(NSLeftArrowFunctionKey + (i == 0 ? 2 : i == 1 ? 3 : i == 2 ? 1 : 0));
        chars = [NSString stringWithCharacters:&c length:1];
        code = (unsigned short)(123 + i);   // kVK_LeftArrow, RightArrow, DownArrow, UpArrow
        flags |= NSEventModifierFlagFunction | NSEventModifierFlagNumericPad;
    }
    else {
        static const char *keys = "asdfhgzxcv?bqweryt123465=97-80]ou[ip?lj'k;\\,/nm.";
        const char *p = strchr(keys, tolower([spec characterAtIndex:0]));
        if (p && spec.length == 1) code = (unsigned short)(p - keys);
    }
    NSWindow *w = NSApp.keyWindow ?: NSApp.mainWindow ?: NSApp.windows.firstObject;
    fprintf(stderr, "key: %s (%s)\n", spec.UTF8String, w.title.UTF8String);
    NSEvent *down = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:NSProcessInfo.processInfo.systemUptime
                                 windowNumber:w.windowNumber context:nil characters:chars charactersIgnoringModifiers:chars isARepeat:NO keyCode:code];
    [NSApp sendEvent:down];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(hold * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSEvent *up = [NSEvent keyEventWithType:NSEventTypeKeyUp location:NSZeroPoint modifierFlags:flags timestamp:NSProcessInfo.processInfo.systemUptime
                                   windowNumber:w.windowNumber context:nil characters:chars charactersIgnoringModifiers:chars isARepeat:NO keyCode:code];
        [NSApp sendEvent:up];
    });
}

__attribute__((constructor)) static void ReefTypeKeys(void) {
    const char *keys = getenv("REEF_KEYS");
    if (!keys) return;
    for (NSString *item in [[NSString stringWithUTF8String:keys] componentsSeparatedByString:@";"]) {
        NSRange colon = [item rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        double seconds = [[item substringToIndex:colon.location] doubleValue];
        NSString *spec = [item substringFromIndex:colon.location + 1];
        __block BOOL done = NO;
        ReefOnMain(seconds, ^{
            if (done) return;
            done = YES;
            ReefPostKeyEvent(spec);
        });
    }
}

// Test aid: REEF_KEYS_FIFO=path reads commands from that named pipe (made if missing) while the app runs, so a script
// can act when it sees the app is ready instead of at fixed times. One command per line:
//   press:Title      press the button as REEF_PRESS does (looked for once a second for 60 seconds)
//   keys:SPEC        REEF_KEYS's "seconds:key;..." with the seconds counted from the moment the line is read
//   KEY              type the key now (REEF_KEYS's key syntax)
// Every command is acknowledged on stderr with "fifo: LINE" when it is read.
static void ReefFifoCommand(NSString *line) {
    fprintf(stderr, "fifo: %s\n", line.UTF8String);
    if ([line hasPrefix:@"press:"]) { ReefPressLater([line substringFromIndex:6], 0, 60); return; }
    if ([line hasPrefix:@"keys:"]) {
        for (NSString *item in [[line substringFromIndex:5] componentsSeparatedByString:@";"]) {
            NSRange colon = [item rangeOfString:@":"];
            if (colon.location == NSNotFound) continue;
            NSString *spec = [item substringFromIndex:colon.location + 1];
            __block BOOL done = NO;
            ReefOnMain([[item substringToIndex:colon.location] doubleValue], ^{
                if (done) return;
                done = YES;
                ReefPostKeyEvent(spec);
            });
        }
        return;
    }
    __block BOOL done = NO;
    ReefOnMain(0, ^{
        if (done) return;
        done = YES;
        ReefPostKeyEvent(line);
    });
}

// A thread of its own (not a dispatch worker): it blocks in open/read for the whole run. Plain read(2), not stdio:
// a FILE blocked in fgets would hold a lock that stderr's writers may wait for.
static void *ReefKeysFifoThread(void *arg) {
    const char *path = arg;
    static char line[65536];
    size_t length = 0;
    for (;;) {
        int fd = open(path, O_RDONLY);   // blocks until a writer opens the pipe
        if (fd < 0) { sleep(1); continue; }
        char chunk[4096];
        ssize_t got;
        while ((got = read(fd, chunk, sizeof chunk)) > 0) {
            for (ssize_t i = 0; i < got; i++) {
                if (chunk[i] != '\n') {
                    if (chunk[i] != '\r' && length < sizeof line - 1) line[length++] = chunk[i];
                    continue;
                }
                line[length] = 0;
                if (length) @autoreleasepool { ReefFifoCommand([NSString stringWithUTF8String:line]); }
                length = 0;
            }
        }
        close(fd);
    }
    return NULL;
}

__attribute__((constructor)) static void ReefKeysFifo(void) {
    const char *env = getenv("REEF_KEYS_FIFO");
    if (!env || !*env) return;
    char *path = strdup(env);
    mkfifo(path, 0600);
    // started once the program runs: a thread made while the loader is still running constructors waits for it
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_global_queue(0, 0), ^{
        pthread_t thread;
        if (pthread_create(&thread, NULL, ReefKeysFifoThread, path) == 0) pthread_detach(thread);
    });
}

// NSBrowser's matrix class (deprecated, column views are matrices of that class): kept, NSMatrix by default
static const void *MatrixClassKey = &MatrixClassKey;
static void browserSetMatrixClass(NSBrowser *self, SEL _cmd, Class cls) { objc_setAssociatedObject(self, MatrixClassKey, cls, OBJC_ASSOCIATION_ASSIGN); }
static Class browserMatrixClass(NSBrowser *self, SEL _cmd) { return objc_getAssociatedObject(self, MatrixClassKey) ?: [NSMatrix class]; }
__attribute__((constructor)) static void addBrowserMatrixClass(void) {
    add([NSBrowser class], "setMatrixClass:", (IMP)browserSetMatrixClass, "v@:#");
    add([NSBrowser class], "matrixClass", (IMP)browserMatrixClass, "#@:");
}

// -[NSTextField setPlaceholderAttributedString:] of Reef's AppKit also sends setPlaceholderString:; a subclass whose
// setPlaceholderString: sets an attributed placeholder through super (GarageBand's toolkit) loops forever. When the
// setter is entered again from there, only the cell's placeholder is set.
static IMP originalSetPlaceholderAttributed;
static __thread int settingPlaceholder;
static void textFieldSetPlaceholderAttributed(NSTextField *self, SEL _cmd, NSAttributedString *value) {
    if (settingPlaceholder) {
        if ([self.cell respondsToSelector:@selector(setPlaceholderAttributedString:)]) [(NSTextFieldCell *)self.cell setPlaceholderAttributedString:value];
        return;
    }
    settingPlaceholder++;
    ((void (*)(id, SEL, id))originalSetPlaceholderAttributed)(self, _cmd, value);
    settingPlaceholder--;
}
__attribute__((constructor)) static void guardPlaceholderSetter(void) {
    Method m = class_getInstanceMethod([NSTextField class], @selector(setPlaceholderAttributedString:));
    if (m) originalSetPlaceholderAttributed = method_setImplementation(m, (IMP)textFieldSetPlaceholderAttributed);
}

// The numeric values of a cell come from its stored object value, as AppKit's do, not through -stringValue: Reef's
// NSCell asked [self stringValue], which subclasses that format their number in stringValue (GarageBand's toolkit)
// answer by asking the number again, forever.
static id cellStoredValue(NSCell *self) {
    static Ivar ivar;
    if (!ivar) ivar = class_getInstanceVariable([NSCell class], "_objectValue");
    return ivar ? object_getIvar(self, ivar) : nil;
}
static double cellDoubleValue(NSCell *self, SEL _cmd) {
    id v = cellStoredValue(self);
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0;
}
static float cellFloatValue(NSCell *self, SEL _cmd) {
    id v = cellStoredValue(self);
    return [v respondsToSelector:@selector(floatValue)] ? [v floatValue] : 0;
}
static int cellIntValue(NSCell *self, SEL _cmd) {
    id v = cellStoredValue(self);
    return [v respondsToSelector:@selector(intValue)] ? [v intValue] : 0;
}
static NSInteger cellIntegerValue(NSCell *self, SEL _cmd) {
    id v = cellStoredValue(self);
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
}
__attribute__((constructor)) static void cellNumbersFromObjectValue(void) {
    if (!class_getInstanceVariable([NSCell class], "_objectValue")) return;
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(doubleValue)), (IMP)cellDoubleValue);
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(floatValue)), (IMP)cellFloatValue);
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(intValue)), (IMP)cellIntValue);
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(integerValue)), (IMP)cellIntegerValue);
}

// Setting a number stores it with NSCell's own setObjectValue:, not through the subclass's override: subclasses that
// turn every object value into setDoubleValue: (GarageBand's toolkit) would otherwise loop.
static IMP cellOwnSetObjectValue;
static void cellSetDouble(NSCell *self, SEL _cmd, double v) { ((void (*)(id, SEL, id))cellOwnSetObjectValue)(self, @selector(setObjectValue:), @(v)); }
static void cellSetFloat(NSCell *self, SEL _cmd, float v) { ((void (*)(id, SEL, id))cellOwnSetObjectValue)(self, @selector(setObjectValue:), @(v)); }
static void cellSetInt(NSCell *self, SEL _cmd, int v) { ((void (*)(id, SEL, id))cellOwnSetObjectValue)(self, @selector(setObjectValue:), @(v)); }
static void cellSetInteger(NSCell *self, SEL _cmd, NSInteger v) { ((void (*)(id, SEL, id))cellOwnSetObjectValue)(self, @selector(setObjectValue:), @(v)); }
__attribute__((constructor)) static void cellNumbersToObjectValue(void) {
    cellOwnSetObjectValue = class_getMethodImplementation([NSCell class], @selector(setObjectValue:));
    if (!cellOwnSetObjectValue) return;
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(setDoubleValue:)), (IMP)cellSetDouble);
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(setFloatValue:)), (IMP)cellSetFloat);
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(setIntValue:)), (IMP)cellSetInt);
    method_setImplementation(class_getInstanceMethod([NSCell class], @selector(setIntegerValue:)), (IMP)cellSetInteger);
}

// Test aid: REEF_MENU="seconds:Menu>Item;..." performs that item of the main menu; REEF_MENU_LIST=seconds prints the menus.
static void ReefListMenu(NSMenu *menu, int depth) {
    for (NSMenuItem *item in menu.itemArray) {
        if (item.isSeparatorItem) continue;
        fprintf(stderr, "%*smenu '%s' key '%s' action=%s\n", depth * 2, "", item.title.UTF8String, item.keyEquivalent.UTF8String, sel_getName(item.action));
        if (item.submenu && depth < 2) ReefListMenu(item.submenu, depth + 1);
    }
}
__attribute__((constructor)) static void ReefMenus(void) {
    const char *list = getenv("REEF_MENU_LIST");
    if (list) ReefOnMain(atof(list), ^{
        static BOOL done; if (done) return; done = YES;
        ReefListMenu(NSApp.mainMenu, 0);
    });
    const char *menus = getenv("REEF_MENU");
    if (!menus) return;
    for (NSString *entry in [[NSString stringWithUTF8String:menus] componentsSeparatedByString:@";"]) {
        NSRange colon = [entry rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        double seconds = [[entry substringToIndex:colon.location] doubleValue];
        NSArray *path = [[entry substringFromIndex:colon.location + 1] componentsSeparatedByString:@">"];
        __block BOOL done = NO;
        ReefOnMain(seconds, ^{
            if (done) return;
            done = YES;
            NSMenu *menu = NSApp.mainMenu;
            NSMenuItem *item = nil;
            for (NSString *title in path) {
                item = [menu itemWithTitle:title];
                if (!item) break;
                menu = item.submenu;
            }
            if (!item) { fprintf(stderr, "menu: no item %s\n", [path componentsJoinedByString:@">"].UTF8String); return; }
            fprintf(stderr, "menu: %s\n", [path componentsJoinedByString:@">"].UTF8String);
            NSMenu *parent = item.menu;
            [parent update];
            [parent performActionForItemAtIndex:[parent indexOfItem:item]];
        });
    }
}

// Test aid: REEF_WCLICK="seconds:x,y;..." clicks at a point of the key window in its base coordinates (origin at the
// bottom left of the frame, toolbars included): the release is queued before the press is delivered.
__attribute__((constructor)) static void ReefWindowClicks(void) {
    const char *clicks = getenv("REEF_WCLICK");
    if (!clicks) return;
    for (NSString *entry in [[NSString stringWithUTF8String:clicks] componentsSeparatedByString:@";"]) {
        NSRange colon = [entry rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        double seconds = [[entry substringToIndex:colon.location] doubleValue];
        NSArray *xy = [[entry substringFromIndex:colon.location + 1] componentsSeparatedByString:@","];
        if (xy.count != 2) continue;
        NSPoint p = NSMakePoint([xy[0] doubleValue], [xy[1] doubleValue]);
        __block BOOL done = NO;
        ReefOnMain(seconds, ^{
            if (done) return;
            done = YES;
            NSWindow *w = NSApp.keyWindow ?: NSApp.mainWindow;
            fprintf(stderr, "wclick: %g,%g in '%s'\n", p.x, p.y, w.title.UTF8String);
            NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                         windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:0];
            NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                           windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
            [NSApp postEvent:up atStart:NO];
            [NSApp sendEvent:down];
        });
    }
}

// -[NSWindow trackEventsMatchingMask:timeout:mode:handler:]: events matching the mask go to the handler until it sets
// stop; when the timeout passes without an event the handler gets nil (and tracking goes on until it stops it).
static void windowTrackEvents(NSWindow *self, SEL _cmd, NSEventMask mask, NSTimeInterval timeout, NSRunLoopMode mode, void (^handler)(NSEvent *, BOOL *)) {
    BOOL stop = NO;
    while (!stop) {
        NSEvent *event = [NSApp nextEventMatchingMask:mask untilDate:[NSDate dateWithTimeIntervalSinceNow:timeout]
                                               inMode:mode ?: NSEventTrackingRunLoopMode dequeue:YES];
        handler(event, &stop);
    }
}
__attribute__((constructor)) static void addWindowTracking(void) {
    add([NSWindow class], "trackEventsMatchingMask:timeout:mode:handler:", (IMP)windowTrackEvents, "v@:Qd@@?");
}

// Debug aid: REEF_LOG_NOTES=text prints the notifications posted whose name contains the text ("*" for all).
static IMP originalPostNote, originalPostNameObjectInfo;
static const char *noteFilter;
static void logNote(NSString *name) {
    if (!name) return;
    if (strcmp(noteFilter, "*") && ![name localizedCaseInsensitiveContainsString:[NSString stringWithUTF8String:noteFilter]]) return;
    fprintf(stderr, "note: %s\n", name.UTF8String);
}
static void postNote(id self, SEL _cmd, NSNotification *n) { logNote(n.name); ((void (*)(id, SEL, id))originalPostNote)(self, _cmd, n); }
static void postNameObjectInfo(id self, SEL _cmd, NSString *name, id object, NSDictionary *info) {
    logNote(name);
    ((void (*)(id, SEL, id, id, id))originalPostNameObjectInfo)(self, _cmd, name, object, info);
}
__attribute__((constructor)) static void ReefLogNotes(void) {
    noteFilter = getenv("REEF_LOG_NOTES");
    if (!noteFilter) return;
    Method m = class_getInstanceMethod([NSNotificationCenter class], @selector(postNotification:));
    if (m) originalPostNote = method_setImplementation(m, (IMP)postNote);
    m = class_getInstanceMethod([NSNotificationCenter class], @selector(postNotificationName:object:userInfo:));
    if (m) originalPostNameObjectInfo = method_setImplementation(m, (IMP)postNameObjectInfo);
}

// A control's target and action are its cell's, as in AppKit: a nib that connects an action to the cell (GarageBand's
// "Download Later" button cell) left Reef's NSControl, which keeps its own copies, without one.
static IMP originalControlAction, originalControlTarget;
static SEL controlAction(NSControl *self, SEL _cmd) {
    SEL a = ((SEL (*)(id, SEL))originalControlAction)(self, _cmd);
    if (!a) {
        NSCell *cell = self.cell;
        if ([cell respondsToSelector:@selector(action)]) a = cell.action;
    }
    return a;
}
static id controlTarget(NSControl *self, SEL _cmd) {
    id t = ((id (*)(id, SEL))originalControlTarget)(self, _cmd);
    if (!t) {
        NSCell *cell = self.cell;
        if ([cell respondsToSelector:@selector(target)]) t = cell.target;
    }
    return t;
}
__attribute__((constructor)) static void controlActionFromCell(void) {
    Method m = class_getInstanceMethod([NSControl class], @selector(action));
    if (m) originalControlAction = method_setImplementation(m, (IMP)controlAction);
    m = class_getInstanceMethod([NSControl class], @selector(target));
    if (m) originalControlTarget = method_setImplementation(m, (IMP)controlTarget);
}

// Geometry of segmented cells and slider tick marks (private and public methods Reef's AppKit lacks): segments side by
// side, a width of 0 shares what the fixed widths leave; labels inset in their segment.
static NSRect segmentRect(NSSegmentedCell *self, NSInteger segment, NSRect frame) {
    NSInteger n = self.segmentCount;
    if (n <= 0 || segment < 0 || segment >= n) return NSZeroRect;
    CGFloat fixed = 0;
    NSInteger flexible = 0;
    for (NSInteger i = 0; i < n; i++) {
        CGFloat w = [self widthForSegment:i];
        if (w > 0) fixed += w; else flexible++;
    }
    CGFloat share = flexible ? MAX(0, (frame.size.width - fixed) / flexible) : 0;
    CGFloat x = frame.origin.x;
    for (NSInteger i = 0; i < segment; i++) {
        CGFloat w = [self widthForSegment:i];
        x += w > 0 ? w : share;
    }
    CGFloat w = [self widthForSegment:segment];
    return NSMakeRect(x, frame.origin.y, w > 0 ? w : share, frame.size.height);
}
static NSRect segmentedRectForSegment(NSSegmentedCell *self, SEL _cmd, NSInteger segment, NSRect frame) { return segmentRect(self, segment, frame); }
static NSRect segmentedLabelRect(NSSegmentedCell *self, SEL _cmd, NSInteger segment, NSRect frame, NSView *view) {
    return NSInsetRect(segmentRect(self, segment, frame), 4, 2);
}
static long segmentedHighlightState(NSSegmentedCell *self, SEL _cmd, NSInteger segment) { return 0; }
static NSRect sliderTickRect(NSSliderCell *self, SEL _cmd, NSInteger index) {
    NSRect track = [self trackRect];
    NSInteger n = self.numberOfTickMarks;
    if (n <= 0) return NSZeroRect;
    BOOL vertical = self.vertical == 1;
    CGFloat fraction = n > 1 ? (CGFloat)index / (CGFloat)(n - 1) : 0.5;
    if (vertical) return NSMakeRect(NSMinX(track), NSMinY(track) + fraction * NSHeight(track) - 0.5, NSWidth(track), 1);
    return NSMakeRect(NSMinX(track) + fraction * NSWidth(track) - 0.5, NSMinY(track), 1, NSHeight(track));
}
static void cellCalcDrawInfo(NSCell *self, SEL _cmd, NSRect rect) {}

__attribute__((constructor)) static void addCellGeometry(void) {
    add([NSSegmentedCell class], "_rectForSegment:inFrame:", (IMP)segmentedRectForSegment, "{CGRect={CGPoint=dd}{CGSize=dd}}@:q{CGRect={CGPoint=dd}{CGSize=dd}}");
    add([NSSegmentedCell class], "rectForSegment:inFrame:", (IMP)segmentedRectForSegment, "{CGRect={CGPoint=dd}{CGSize=dd}}@:q{CGRect={CGPoint=dd}{CGSize=dd}}");
    add([NSSegmentedCell class], "_labelRectForSegment:inFrame:withView:", (IMP)segmentedLabelRect, "{CGRect={CGPoint=dd}{CGSize=dd}}@:q{CGRect={CGPoint=dd}{CGSize=dd}}@");
    add([NSSegmentedCell class], "_segmentHighlightState:", (IMP)segmentedHighlightState, "q@:q");
    add([NSSliderCell class], "rectOfTickMarkAtIndex:", (IMP)sliderTickRect, "{CGRect={CGPoint=dd}{CGSize=dd}}@:q");
    add([NSCell class], "calcDrawInfo:", (IMP)cellCalcDrawInfo, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}");
}

// Debug aid: REEF_CLASS_INFO="seconds:Class,Class" prints each class's superclasses and which of them implement
// drawRect:, drawWithFrame:inView: and layer-related methods.
__attribute__((constructor)) static void ReefClassInfo(void) {
    const char *spec = getenv("REEF_CLASS_INFO");
    if (!spec) return;
    NSString *s = [NSString stringWithUTF8String:spec];
    NSRange colon = [s rangeOfString:@":"];
    double seconds = colon.location == NSNotFound ? 30 : [[s substringToIndex:colon.location] doubleValue];
    NSArray *names = [[s substringFromIndex:colon.location == NSNotFound ? 0 : colon.location + 1] componentsSeparatedByString:@","];
    ReefOnMain(seconds, ^{
        static BOOL done; if (done) return; done = YES;
        SEL sels[] = {@selector(drawRect:), @selector(drawWithFrame:inView:), @selector(drawInteriorWithFrame:inView:), @selector(updateLayer),
                      @selector(wantsUpdateLayer), @selector(makeBackingLayer), @selector(drawLayer:inContext:), @selector(displayLayer:)};
        for (NSString *name in names) {
            Class c = NSClassFromString(name);
            fprintf(stderr, "class %s:", name.UTF8String);
            for (Class k = c; k; k = class_getSuperclass(k)) {
                fprintf(stderr, " %s", class_getName(k));
                unsigned n = 0;
                Method *ms = class_copyMethodList(k, &n);
                for (unsigned i = 0; i < n; i++)
                    for (unsigned j = 0; j < sizeof sels / sizeof *sels; j++)
                        if (method_getName(ms[i]) == sels[j]) fprintf(stderr, "[%s]", sel_getName(sels[j]));
                free(ms);
            }
            fprintf(stderr, "\n");
        }
    });
}

// A control's value, formatter, font and alignment live in its cell in AppKit: Reef's NSControl keeps its own copies,
// so a custom cell that draws its own value (GarageBand's LCD time and tempo scrubbers) never saw the value the app
// set on the control. The setters now also reach the cell (guarded: a cell may call back into its control).
static IMP originalControlSetObjectValue, originalControlSetFormatter, originalControlSetFont, originalControlSetAlignment;
static __thread int forwardingToCell;
static void controlSetObjectValue(NSControl *self, SEL _cmd, id value) {
    ((void (*)(id, SEL, id))originalControlSetObjectValue)(self, _cmd, value);
    if (forwardingToCell) return;
    NSCell *cell = self.cell;
    if (cell && [cell respondsToSelector:@selector(setObjectValue:)]) {
        forwardingToCell++;
        @try { [cell setObjectValue:value]; } @catch (id e) {}
        forwardingToCell--;
    }
}
static void controlSetFormatter(NSControl *self, SEL _cmd, NSFormatter *formatter) {
    ((void (*)(id, SEL, id))originalControlSetFormatter)(self, _cmd, formatter);
    if (forwardingToCell) return;
    NSCell *cell = self.cell;
    if (cell && cell.formatter != formatter) { forwardingToCell++; cell.formatter = formatter; forwardingToCell--; }
}
static void controlSetFont(NSControl *self, SEL _cmd, NSFont *font) {
    ((void (*)(id, SEL, id))originalControlSetFont)(self, _cmd, font);
    if (forwardingToCell || !font) return;
    NSCell *cell = self.cell;
    if (cell && cell.font != font) { forwardingToCell++; cell.font = font; forwardingToCell--; }
}
static void controlSetAlignment(NSControl *self, SEL _cmd, NSTextAlignment alignment) {
    ((void (*)(id, SEL, NSTextAlignment))originalControlSetAlignment)(self, _cmd, alignment);
    if (forwardingToCell) return;
    NSCell *cell = self.cell;
    if (cell && cell.alignment != alignment) { forwardingToCell++; cell.alignment = alignment; forwardingToCell--; }
}
__attribute__((constructor)) static void controlValueToCell(void) {
    Class c = [NSControl class];
    Method m = class_getInstanceMethod(c, @selector(setObjectValue:));
    if (m) originalControlSetObjectValue = method_setImplementation(m, (IMP)controlSetObjectValue);
    m = class_getInstanceMethod(c, @selector(setFormatter:));
    if (m) originalControlSetFormatter = method_setImplementation(m, (IMP)controlSetFormatter);
    m = class_getInstanceMethod(c, @selector(setFont:));
    if (m) originalControlSetFont = method_setImplementation(m, (IMP)controlSetFont);
    m = class_getInstanceMethod(c, @selector(setAlignment:));
    if (m) originalControlSetAlignment = method_setImplementation(m, (IMP)controlSetAlignment);
}

// Debug aid: REEF_HIDE_VIEWS="seconds:Class,Class" hides every view of those classes (finds what covers what).
static void hideViews(NSView *view, NSArray *names) {
    if ([names containsObject:NSStringFromClass([view class])]) { view.hidden = YES; fprintf(stderr, "hid %s\n", class_getName([view class])); }
    for (NSView *sub in view.subviews) hideViews(sub, names);
}
__attribute__((constructor)) static void ReefHideViews(void) {
    const char *spec = getenv("REEF_HIDE_VIEWS");
    if (!spec) return;
    NSString *s = [NSString stringWithUTF8String:spec];
    NSRange colon = [s rangeOfString:@":"];
    double seconds = colon.location == NSNotFound ? 30 : [[s substringToIndex:colon.location] doubleValue];
    NSArray *names = [[s substringFromIndex:colon.location == NSNotFound ? 0 : colon.location + 1] componentsSeparatedByString:@","];
    ReefOnMain(seconds, ^{
        for (NSWindow *w in NSApp.windows) hideViews(w.contentView.superview ?: w.contentView, names);
    });
}

// A view that moves into a window gets -viewDidChangeBackingProperties after the -viewDidMoveToWindow of the whole
// subtree, parent first (observed on macOS 14, EVIDENCE.md); not when it leaves its window. GarageBand's playhead
// view learns its scale factor there and draws nothing without it.
static IMP originalViewSetWindow;
static __thread int viewSetWindowDepth;
static void backingPropertiesChanged(NSView *view) {
    [view viewDidChangeBackingProperties];
    for (NSView *sub in [view.subviews copy]) backingPropertiesChanged(sub);
}
static void viewSetWindow(NSView *self, SEL _cmd, NSWindow *window) {
    NSWindow *old = self.window;
    viewSetWindowDepth++;
    ((void (*)(id, SEL, id))originalViewSetWindow)(self, _cmd, window);
    viewSetWindowDepth--;
    if (!viewSetWindowDepth && window && window != old && self.window == window) backingPropertiesChanged(self);
}
__attribute__((constructor)) static void viewBackingPropertiesOnWindow(void) {
    Method m = class_getInstanceMethod([NSView class], sel_registerName("_setWindow:"));
    if (m) originalViewSetWindow = method_setImplementation(m, (IMP)viewSetWindow);
}

// NSDocumentController error presentation, missing from Reef's AppKit (GarageBand's document controller presents the
// error of a document that cannot be reopened). As documented by Apple: willPresentError: answers the error unchanged;
// presentError: sends willPresentError: to self, then presentError: to NSApp; the sheet variant does the same with
// NSApp's presentError:modalForWindow:delegate:didPresentSelector:contextInfo:.
static NSError *controllerWillPresentError(id self, SEL _cmd, NSError *error) { return error; }
static BOOL controllerPresentError(id self, SEL _cmd, NSError *error) {
    return [NSApp presentError:[self willPresentError:error]];
}
static void controllerPresentErrorSheet(id self, SEL _cmd, NSError *error, NSWindow *window, id delegate, SEL selector, void *context) {
    [NSApp presentError:[self willPresentError:error] modalForWindow:window delegate:delegate didPresentSelector:selector contextInfo:context];
}
__attribute__((constructor)) static void addDocumentControllerErrors(void) {
    Class c = [NSDocumentController class];
    add(c, "willPresentError:", (IMP)controllerWillPresentError, "@@:@");
    add(c, "presentError:", (IMP)controllerPresentError, "c@:@");
    add(c, "presentError:modalForWindow:delegate:didPresentSelector:contextInfo:", (IMP)controllerPresentErrorSheet, "v@:@@@:^v");
}

// +[NSView focusView]: the view whose drawing is under way on this thread (AppKit locks focus on a view around its
// drawRect:), nil outside drawing. Reef's AppKit lacks it, so it answered nil and GarageBand's (Logic's) arrange,
// ruler and track header views drew nothing: their drawing code compares +focusView with the view, and when they
// differ it falls back to -lockFocusIfCanDraw, which Reef answers NO, and skips the whole draw.
// Reef draws a view in -_drawContentsInContext:local:beforeSubviews: (context, dirty rect, block run before the
// subviews), so that method keeps the per-thread focus stack.
static __thread __unsafe_unretained NSView *focusStack[64];
static __thread int focusDepth;
static IMP originalDrawContents;
static void drawContents(NSView *self, SEL _cmd, CGContextRef context, CGRect rect, id beforeSubviews) {
    int depth = focusDepth;
    if (depth < 64) focusStack[depth] = self;
    focusDepth = depth + 1;
    ((void (*)(id, SEL, CGContextRef, CGRect, id))originalDrawContents)(self, _cmd, context, rect, beforeSubviews);
    focusDepth = depth;
}
static NSView *viewFocusView(Class self, SEL _cmd) {
    int depth = focusDepth;
    return depth > 0 && depth <= 64 ? focusStack[depth - 1] : nil;
}
__attribute__((constructor)) static void addFocusView(void) {
    Method m = class_getInstanceMethod([NSView class], sel_registerName("_drawContentsInContext:local:beforeSubviews:"));
    if (!m || class_respondsToSelector(object_getClass([NSView class]), sel_registerName("focusView"))) return;
    originalDrawContents = method_setImplementation(m, (IMP)drawContents);
    class_addMethod(object_getClass([NSView class]), sel_registerName("focusView"), (IMP)viewFocusView, "@@:");
}
