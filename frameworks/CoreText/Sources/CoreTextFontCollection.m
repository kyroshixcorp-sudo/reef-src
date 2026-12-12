// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// On macOS NSFontCollection is toll-free bridged with CTFontCollectionRef: +[NSFontCollection fontCollectionWithName:]
// answers an NSCTFontCollection whose CFGetTypeID is CTFontCollectionGetTypeID(), and apps pass it straight to the
// CTFontCollection functions (Keynote/Pages/Numbers' TSWPFontCache does CTFontCollectionCopyFontAttribute on the
// user collection; observed on the macOS 26.7 VM: 64 families). Reef's NSFontCollection is a plain object, so these
// functions turn one into a CTFontCollection of its matching descriptors before Reef's CoreText reads it.
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <dlfcn.h>
#include <objc/runtime.h>

@interface NSObject (ReefFontCollection)
- (NSArray *)matchingDescriptors;
@end

static void *original(const char *name) {
    static void *image;
    if (!image) image = dlopen("/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText.reef-orig", RTLD_LAZY);
    return image ? dlsym(image, name) : NULL;
}

// A CF object's first word is 0 or a class, so walking the class chain is safe for both kinds.
static BOOL isFontCollectionObject(const void *ref) {
    static Class fontCollection;
    if (!ref || ((uintptr_t)ref & 1)) return NO;
    if (!fontCollection) fontCollection = objc_getClass("NSFontCollection");
    if (!fontCollection) return NO;
    for (Class c = object_getClass((__bridge id)ref); c; c = class_getSuperclass(c))
        if (c == fontCollection) return YES;
    return NO;
}

// Returns a +1 collection to release, or NULL when ref already is a CTFontCollection.
static CTFontCollectionRef bridged(CTFontCollectionRef ref) {
    if (!isFontCollectionObject(ref)) return NULL;
    id object = (__bridge id)ref;
    NSArray *descriptors = [object respondsToSelector:@selector(matchingDescriptors)] ? [object matchingDescriptors] : nil;
    if (!descriptors.count) {
        CTFontCollectionRef (*all)(CFDictionaryRef) = original("CTFontCollectionCreateFromAvailableFonts");
        return all ? all(NULL) : NULL;
    }
    CTFontCollectionRef (*create)(CFArrayRef, CFDictionaryRef) = original("CTFontCollectionCreateWithFontDescriptors");
    return create ? create((__bridge CFArrayRef)descriptors, NULL) : NULL;
}

#define FORWARD(ret, name, params, args)                                  \
    ret name params {                                                     \
        static ret (*orig) params;                                        \
        if (!orig) orig = original(#name);                                \
        CTFontCollectionRef copy = bridged(collection);                   \
        if (copy) collection = copy;                                      \
        ret result = orig ? orig args : (ret)0;                           \
        if (copy) CFRelease(copy);                                        \
        return result;                                                    \
    }

FORWARD(CFArrayRef, CTFontCollectionCopyFontAttribute,
        (CTFontCollectionRef collection, CFStringRef attributeName, CTFontCollectionCopyOptions options),
        (collection, attributeName, options))
FORWARD(CFArrayRef, CTFontCollectionCopyFontAttributes,
        (CTFontCollectionRef collection, CFSetRef attributeNames, CTFontCollectionCopyOptions options),
        (collection, attributeNames, options))
FORWARD(CFArrayRef, CTFontCollectionCreateMatchingFontDescriptors, (CTFontCollectionRef collection), (collection))
FORWARD(CFArrayRef, CTFontCollectionCreateMatchingFontDescriptorsWithOptions,
        (CTFontCollectionRef collection, CFDictionaryRef options), (collection, options))
FORWARD(CFArrayRef, CTFontCollectionCreateMatchingFontDescriptorsSortedWithCallback,
        (CTFontCollectionRef collection, CTFontCollectionSortDescriptorsCallback sortCallback, void *refCon),
        (collection, sortCallback, refCon))
FORWARD(CFArrayRef, CTFontCollectionCreateMatchingFontDescriptorsForFamily,
        (CTFontCollectionRef collection, CFStringRef familyName, CFDictionaryRef options),
        (collection, familyName, options))
FORWARD(CFArrayRef, CTFontCollectionCopyQueryDescriptors, (CTFontCollectionRef collection), (collection))
FORWARD(CFArrayRef, CTFontCollectionCopyExclusionDescriptors, (CTFontCollectionRef collection), (collection))
FORWARD(CTFontCollectionRef, CTFontCollectionCreateCopyWithFontDescriptors,
        (CTFontCollectionRef collection, CFArrayRef queryDescriptors, CFDictionaryRef options),
        (collection, queryDescriptors, options))
FORWARD(CTMutableFontCollectionRef, CTFontCollectionCreateMutableCopy, (CTFontCollectionRef collection), (collection))
