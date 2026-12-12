// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Quick Look's window effects (the hierarchy of macOS 26: QLWarpingWindowEffect < QLAnimationWindowEffect <
// QLWindowEffect < NSObject; methods read with the Objective-C runtime). Photo Booth subclasses the warping effect for
// its "genie" of a taken picture into the tray. Reef draws no warp: the effect keeps its blocks and progress value.

#import <Foundation/Foundation.h>

@interface QLWindowEffect : NSObject
@end
@implementation QLWindowEffect
@end

@interface QLAnimationWindowEffect : QLWindowEffect
@end
@implementation QLAnimationWindowEffect
@end

@interface QLWarpingWindowEffect : QLAnimationWindowEffect
@property (nonatomic) float value;
@property (nonatomic, copy) id pointBlock;
@property (nonatomic, copy) id setupBlock;
@end
@implementation QLWarpingWindowEffect
- (id)prepare { return self; }
- (float)animation:(id)animation valueForProgress:(float)progress { return progress; }
@end
