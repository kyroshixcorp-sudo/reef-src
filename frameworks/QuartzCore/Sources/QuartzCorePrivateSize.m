// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Private Core Animation methods Photo Booth calls on its layers (observed on macOS 26 in the Mac VM:
// -[CALayer(CALayerPrivate) size] answers the bounds' size; -[CAMetalLayer(CAMetalLayerPrivate) isDrawableAvailable]
// answers YES while the layer can hand out a drawable). Photo Booth sizes its preview drawables with -size; with no
// answer the drawable size was zero.

#import <QuartzCore/QuartzCore.h>

@implementation CALayer (ReefPrivateSize)
- (CGSize)size
{
    return self.bounds.size;
}
@end

@implementation CAMetalLayer (ReefDrawableAvailable)
// Reef's nextDrawable waits for a free drawable itself, so one is always available to ask for.
- (BOOL)isDrawableAvailable
{
    return YES;
}
@end
