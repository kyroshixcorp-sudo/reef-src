// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// An animation that animates no property (CAAnimation itself, or a property animation without a key path; not a
// group or a transition) changes nothing on screen, but on macOS it still runs on the layer for its duration: Core Animation sends its delegate
// -animationDidStart: when it begins and -animationDidStop:finished: YES when the duration is over, then removes it
// (removedOnCompletion). Apps use such animations as timers that fire at the end of a transaction's animations.
// Reef's Core Animation never started them, so their delegates were never called. Photo Booth's _InvokerAnimation is
// one: VideoLayer -switchToEffect:animate: adds it to the effects mosaic and only its stop callback
// (-_effectZoomInStopped:userInfo:) removes the mosaic, tells the chosen effect it zoomed in and posts
// PBVideoLayerZoomdInCompletedNotification, which re-enables the Effects button. Without it the grid's tiles stayed
// in the layer tree behind the effect (a tile showed through at the window's top left) and the Effects button stayed
// disabled, so the grid could not be opened again.
// Here such an animation is started by the wrapper: the start callback on the next run loop turn, the stop callback
// after its duration (the transaction's animation duration when it has none, 0.25 s by default, as on macOS).

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static BOOL ReefIsPlainAnimation(CAAnimation *animation)
{
    if ([animation isKindOfClass:[CAAnimationGroup class]] || [animation isKindOfClass:[CATransition class]]) return NO;
    return ![animation isKindOfClass:[CAPropertyAnimation class]] || !((CAPropertyAnimation *)animation).keyPath;
}

__attribute__((constructor)) static void ReefRunPlainAnimations(void)
{
    Class cls = [CALayer class];
    SEL sel = @selector(addAnimation:forKey:);
    Method m = class_getInstanceMethod(cls, sel);
    typedef void (*Add)(id, SEL, CAAnimation *, NSString *);
    Add original = (Add)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(CALayer *self, CAAnimation *animation, NSString *key) {
        if (getenv("REEF_LOG_ANIMATIONS"))
            fprintf(stderr, "animation %s (%s) key %s on %s delegate %s duration %g\n", object_getClassName(animation), class_getName(class_getSuperclass(object_getClass(animation))), key.UTF8String ?: "-",
                    object_getClassName(self), animation.delegate ? object_getClassName(animation.delegate) : "-", animation.duration);
        if (!animation || !ReefIsPlainAnimation(animation) || !animation.delegate) {
            original(self, sel, animation, key);
            return;
        }
        // The layer keeps a copy, as on macOS; the delegate is the one of the animation that was added.
        id<CAAnimationDelegate> delegate = animation.delegate;
        CFTimeInterval duration = animation.duration > 0 ? animation.duration : [CATransaction animationDuration];
        if (duration <= 0) duration = 0.25;
        duration = duration * (animation.repeatCount > 1 ? animation.repeatCount : 1) / (animation.speed > 0 ? animation.speed : 1);
        BOOL removed = animation.removedOnCompletion;
        original(self, sel, animation, key);
        CALayer *layer = self;
        CAAnimation *added = key ? [self animationForKey:key] : nil;
        CAAnimation *running = added ?: animation;
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([delegate respondsToSelector:@selector(animationDidStart:)]) [delegate animationDidStart:running];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            // Replaced or removed meanwhile: macOS reports that removal itself, not a finish.
            BOOL stillThere = !key || [layer animationForKey:key] == added;
            if (removed && key && stillThere) [layer removeAnimationForKey:key];
            if ([delegate respondsToSelector:@selector(animationDidStop:finished:)]) [delegate animationDidStop:running finished:stillThere];
        });
    }));
}
