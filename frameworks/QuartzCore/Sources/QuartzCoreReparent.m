// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Moving a layer that already has a superlayer (addSublayer:, insertSublayer:..., replaceSublayer:with:,
// setSublayers:, setMask:) takes it out of the old superlayer without sending it -removeFromSuperlayer: observed on
// macOS 26 in the Mac VM with a CALayer subclass overriding -removeFromSuperlayer, which is never called by any of
// these. Reef's CALayer sent the message, so a subclass that cleans up in -removeFromSuperlayer did it while staying
// on screen: Photo Booth's LoadingLayer stops observing the first-frame notification there and its black cover was
// never faded out over the live preview. Reef's -[CALayer _insertSublayer:atIndex:place:] sends the message whenever
// the layer's superlayer is not the receiver (also when it has none). Here the layer is detached with CALayer's own
// implementation first, and while Reef's insertion runs a layer whose class overrides -removeFromSuperlayer is seen
// as a plain CALayer, so that only CALayer's implementation runs, as on macOS.

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static IMP reefBaseRemove;

static void ReefDetach(CALayer *layer)
{
    if (layer && layer.superlayer) ((void (*)(id, SEL))reefBaseRemove)(layer, @selector(removeFromSuperlayer));
}


__attribute__((constructor)) static void ReefReparentWithoutRemoveMessage(void)
{
    Class cls = [CALayer class];
    reefBaseRemove = class_getMethodImplementation(cls, @selector(removeFromSuperlayer));
    {
        typedef void (*Insert)(id, SEL, CALayer *, unsigned long, int);
        SEL sel = NSSelectorFromString(@"_insertSublayer:atIndex:place:");
        Method m = class_getInstanceMethod(cls, sel);
        if (m) {
            Insert original = (Insert)method_getImplementation(m);
            method_setImplementation(m, imp_implementationWithBlock(^(CALayer *self, CALayer *layer, unsigned long index, int place) {
                Class real = layer ? object_getClass(layer) : Nil;
                BOOL masked = real && real != cls && class_getMethodImplementation(real, @selector(removeFromSuperlayer)) != reefBaseRemove;
                if (masked) object_setClass(layer, cls);
                original(self, sel, layer, index, place);
                if (masked) object_setClass(layer, real);
            }));
        }
    }
    typedef void (*Add)(id, SEL, CALayer *);
    typedef void (*InsertAt)(id, SEL, CALayer *, unsigned);
    typedef void (*InsertRel)(id, SEL, CALayer *, CALayer *);
    typedef void (*Set)(id, SEL, id);
    {
        SEL sel = @selector(addSublayer:);
        Method m = class_getInstanceMethod(cls, sel);
        Add original = (Add)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(CALayer *self, CALayer *layer) {
            ReefDetach(layer);
            original(self, sel, layer);
        }));
    }
    {
        SEL sel = @selector(insertSublayer:atIndex:);
        Method m = class_getInstanceMethod(cls, sel);
        InsertAt original = (InsertAt)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(CALayer *self, CALayer *layer, unsigned index) {
            // Reordering inside the same superlayer counts the layer's old place, so the index is kept as given.
            ReefDetach(layer);
            original(self, sel, layer, index);
        }));
    }
    for (int i = 0; i < 2; i++) {
        SEL sel = i ? @selector(insertSublayer:below:) : @selector(insertSublayer:above:);
        Method m = class_getInstanceMethod(cls, sel);
        InsertRel original = (InsertRel)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(CALayer *self, CALayer *layer, CALayer *sibling) {
            if (layer != sibling) ReefDetach(layer);
            original(self, sel, layer, sibling);
        }));
    }
    {
        SEL sel = @selector(replaceSublayer:with:);
        Method m = class_getInstanceMethod(cls, sel);
        InsertRel original = (InsertRel)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(CALayer *self, CALayer *old, CALayer *layer) {
            if (layer != old) ReefDetach(layer);
            original(self, sel, old, layer);
        }));
    }
    {
        SEL sel = @selector(setSublayers:);
        Method m = class_getInstanceMethod(cls, sel);
        Set original = (Set)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(CALayer *self, NSArray<CALayer *> *layers) {
            for (CALayer *layer in self.sublayers.copy)
                if (![layers containsObject:layer]) ((void (*)(id, SEL))reefBaseRemove)(layer, @selector(removeFromSuperlayer));
            for (CALayer *layer in layers)
                if (layer.superlayer != self) ReefDetach(layer);
            original(self, sel, layers);
        }));
    }
}
