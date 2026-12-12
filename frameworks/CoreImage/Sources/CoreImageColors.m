// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// The CIColor class colours of macOS 10.12 that Reef's Core Image lacks (it has black, white and clear): gray is
// (0.5, 0.5, 0.5), the others are the full primaries and secondaries, all opaque, in sRGB as on macOS. Photo Booth's
// Plastic Camera effect tints with +[CIColor grayColor].

#import <CoreImage/CoreImage.h>

@implementation CIColor (ReefClassColors)
+ (CIColor *)grayColor { return [CIColor colorWithRed:0.5 green:0.5 blue:0.5 alpha:1]; }
+ (CIColor *)redColor { return [CIColor colorWithRed:1 green:0 blue:0 alpha:1]; }
+ (CIColor *)greenColor { return [CIColor colorWithRed:0 green:1 blue:0 alpha:1]; }
+ (CIColor *)blueColor { return [CIColor colorWithRed:0 green:0 blue:1 alpha:1]; }
+ (CIColor *)cyanColor { return [CIColor colorWithRed:0 green:1 blue:1 alpha:1]; }
+ (CIColor *)magentaColor { return [CIColor colorWithRed:1 green:0 blue:1 alpha:1]; }
+ (CIColor *)yellowColor { return [CIColor colorWithRed:1 green:1 blue:0 alpha:1]; }
@end
