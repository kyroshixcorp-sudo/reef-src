// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// AppKit pieces Photo Booth (macOS 26) imports: the private glass bezel styles of its Swift overlay (values read from
// macOS 26's AppKit: _glass 16, _clearGlass 30) and NSGlassView, which Photo Booth subclasses (on macOS 26 a subclass of
// NSGlassEffectView; here a plain view with the effect view's properties, drawn as a translucent rounded panel).

#import <AppKit/AppKit.h>

long ReefBezelStyleGlass(void) __asm__("_$sSo12NSBezelStyleV6AppKitE6_glassABvgZ");
long ReefBezelStyleGlass(void) { return 16; }
long ReefBezelStyleClearGlass(void) __asm__("_$sSo12NSBezelStyleV6AppKitE11_clearGlassABvgZ");
long ReefBezelStyleClearGlass(void) { return 30; }

@interface NSGlassView : NSView
@property (nonatomic, strong) NSView *contentView;
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic, copy) NSColor *tintColor;
@property (nonatomic) NSInteger style;
@end

@implementation NSGlassView
- (void)setContentView:(NSView *)view
{
    if (_contentView == view)
        return;
    [_contentView removeFromSuperview];
    _contentView = view;
    if (view) {
        view.frame = self.bounds;
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [self addSubview:view];
    }
}
- (void)setCornerRadius:(CGFloat)r { _cornerRadius = r; [self setNeedsDisplay:YES]; }
- (void)setTintColor:(NSColor *)c { _tintColor = [c copy]; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)dirty
{
    NSColor *fill = _tintColor ?: [NSColor colorWithWhite:(_style == 1 ? 1 : 0.5) alpha:0.25];
    [fill setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:_cornerRadius yRadius:_cornerRadius] fill];
}
@end
