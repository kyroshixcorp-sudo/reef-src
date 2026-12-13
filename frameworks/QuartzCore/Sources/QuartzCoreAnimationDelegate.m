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
//
// An animation that ends early ends at once, as on macOS (probe on macOS 26 in the Mac VM: an animation replaced by
// another one added under the same key, or removed with -removeAnimationForKey:/-removeAllAnimations, has its
// delegate told -animationDidStop:finished: NO in the same run loop turn, right after the new animation's
// -animationDidStart:; never later at the end of its own duration). Photo Booth's zoom out (-switchFromEffect:)
// and zoom in (-switchToEffect:) share the key "effectTransition": their stop callbacks set the effect's renderer to
// preview size (zoom out) and back to full size (zoom in), so a stop delivered late, after the next animation's,
// would leave the full-size preview drawn at tile size.

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// One running animation of the kind above.
@interface ReefPlainRun : NSObject
@property (nonatomic, weak) CALayer *layer;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) CAAnimation *added, *running;
@property (nonatomic, strong) id<CAAnimationDelegate> delegate;
@property (nonatomic) BOOL removedOnCompletion, stopped;
@end
@implementation ReefPlainRun
@end

static NSMutableArray<ReefPlainRun *> *ReefRuns(void)
{
    static NSMutableArray *runs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ runs = [NSMutableArray new]; });
    return runs;
}

static BOOL ReefLogAnimations(void)
{
    static int on = -1;
    if (on < 0) on = getenv("REEF_LOG_ANIMATIONS") && *getenv("REEF_LOG_ANIMATIONS");
    return on;
}

// Marks the run stopped and sends the delegate its stop on the main queue (after anything already queued there,
// such as the start of the animation that replaced it).
static void ReefStopRun(ReefPlainRun *run, BOOL finished)
{
    @synchronized (ReefRuns()) {
        if (run.stopped) return;
        run.stopped = YES;
        [ReefRuns() removeObjectIdenticalTo:run];
    }
    if (ReefLogAnimations())
        fprintf(stderr, "animation stop %s key %s finished %d\n", object_getClassName(run.running), run.key.UTF8String ?: "-", finished);
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([run.delegate respondsToSelector:@selector(animationDidStop:finished:)])
            [run.delegate animationDidStop:run.running finished:finished];
    });
}

// Runs of the layer (under the key; every key when key is nil) that are still going.
static NSArray<ReefPlainRun *> *ReefLiveRuns(CALayer *layer, NSString *key, BOOL anyKey)
{
    NSMutableArray *found = [NSMutableArray new];
    @synchronized (ReefRuns()) {
        for (ReefPlainRun *run in ReefRuns())
            if (!run.stopped && run.layer == layer && (anyKey || (key && [run.key isEqualToString:key]))) [found addObject:run];
    }
    return found;
}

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
        if (ReefLogAnimations())
            fprintf(stderr, "animation %s (%s) key %s on %s delegate %s duration %g\n", object_getClassName(animation), class_getName(class_getSuperclass(object_getClass(animation))), key.UTF8String ?: "-",
                    object_getClassName(self), animation.delegate ? object_getClassName(animation.delegate) : "-", animation.duration);
        // Whatever replaces a running animation under its key ends it.
        NSArray *replaced = (animation && key) ? ReefLiveRuns(self, key, NO) : @[];
        if (!animation || !ReefIsPlainAnimation(animation) || !animation.delegate) {
            original(self, sel, animation, key);
            for (ReefPlainRun *run in replaced) ReefStopRun(run, NO);
            return;
        }
        // The layer keeps a copy, as on macOS; the delegate is the one of the animation that was added.
        CFTimeInterval duration = animation.duration > 0 ? animation.duration : [CATransaction animationDuration];
        if (duration <= 0) duration = 0.25;
        duration = duration * (animation.repeatCount > 1 ? animation.repeatCount : 1) / (animation.speed > 0 ? animation.speed : 1);
        if (ReefLogAnimations())
            fprintf(stderr, "animation run %s key %s for %g s (transaction duration %g) on thread %s\n", object_getClassName(animation), key.UTF8String ?: "-",
                    duration, [CATransaction animationDuration], [NSThread isMainThread] ? "main" : "other");
        ReefPlainRun *run = [ReefPlainRun new];
        run.layer = self;
        run.key = key;
        run.delegate = animation.delegate;
        run.removedOnCompletion = animation.removedOnCompletion;
        original(self, sel, animation, key);
        // Reef's CALayer keeps no property animation without a key path (it returns early), so this is often nil.
        run.added = key ? [self animationForKey:key] : nil;
        run.running = run.added ?: animation;
        @synchronized (ReefRuns()) { [ReefRuns() addObject:run]; }
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([run.delegate respondsToSelector:@selector(animationDidStart:)]) [run.delegate animationDidStart:run.running];
        });
        // macOS order: the new animation starts, then the one it replaced stops.
        for (ReefPlainRun *old in replaced) ReefStopRun(old, NO);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (run.stopped) return;
            CALayer *layer = run.layer;
            if (run.removedOnCompletion && run.key && layer && run.added && [layer animationForKey:run.key] == run.added) {
                run.stopped = YES;   // the removal below is the end of this run, not an early stop
                @synchronized (ReefRuns()) { [ReefRuns() removeObjectIdenticalTo:run]; }
                [layer removeAnimationForKey:run.key];
                run.stopped = NO;
            }
            ReefStopRun(run, YES);
        });
    }));

    SEL removeSel = @selector(removeAnimationForKey:);
    Method rm = class_getInstanceMethod(cls, removeSel);
    typedef void (*Remove)(id, SEL, NSString *);
    Remove originalRemove = (Remove)method_getImplementation(rm);
    method_setImplementation(rm, imp_implementationWithBlock(^(CALayer *self, NSString *key) {
        NSArray *ended = key ? ReefLiveRuns(self, key, NO) : @[];
        originalRemove(self, removeSel, key);
        for (ReefPlainRun *run in ended) ReefStopRun(run, NO);
    }));

    SEL removeAllSel = @selector(removeAllAnimations);
    Method ram = class_getInstanceMethod(cls, removeAllSel);
    typedef void (*RemoveAll)(id, SEL);
    RemoveAll originalRemoveAll = (RemoveAll)method_getImplementation(ram);
    method_setImplementation(ram, imp_implementationWithBlock(^(CALayer *self) {
        NSArray *ended = ReefLiveRuns(self, nil, YES);
        originalRemoveAll(self, removeAllSel);
        for (ReefPlainRun *run in ended) ReefStopRun(run, NO);
    }));
}
