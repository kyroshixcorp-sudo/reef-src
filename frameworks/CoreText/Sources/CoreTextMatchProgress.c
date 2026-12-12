// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// CTFontDescriptorMatchFontDescriptorsWithProgressHandler with the parameters macOS gives the handler (observed on
// the macOS 26.7 VM): DidBegin with an empty dictionary, DidMatch per descriptor with CTFontDescriptorMatchingResult
// (an array of matches) and CTFontDescriptorMatchingSourceDescriptor, DidFinish with all the matches. Reef's
// original gave DidBegin a NULL dictionary, and Keynote's handler reads it (CFDictionaryGetValue) at once.
// Matching here is local and quick, so the handler runs on the calling thread before the function returns.
#include <CoreText/CoreText.h>

static CFDictionaryRef parameters(CFArrayRef result, CTFontDescriptorRef source) {
    const void *keys[2], *values[2];
    CFIndex n = 0;
    if (result) { keys[n] = CFSTR("CTFontDescriptorMatchingResult"); values[n++] = result; }
    if (source) { keys[n] = CFSTR("CTFontDescriptorMatchingSourceDescriptor"); values[n++] = source; }
    return CFDictionaryCreate(kCFAllocatorDefault, keys, values, n, &kCFTypeDictionaryKeyCallBacks,
                              &kCFTypeDictionaryValueCallBacks);
}

static bool report(CTFontDescriptorProgressHandler handler, CTFontDescriptorMatchingState state, CFArrayRef result,
                   CTFontDescriptorRef source) {
    CFDictionaryRef p = parameters(result, source);
    bool go = handler(state, p);
    CFRelease(p);
    return go;
}

bool CTFontDescriptorMatchFontDescriptorsWithProgressHandler(CFArrayRef descriptors, CFSetRef mandatoryAttributes,
                                                             CTFontDescriptorProgressHandler progressBlock) {
    if (!progressBlock) return false;
    CFMutableArrayRef all = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    bool go = report(progressBlock, kCTFontDescriptorMatchingDidBegin, NULL, NULL);
    CFIndex count = descriptors ? CFArrayGetCount(descriptors) : 0;
    for (CFIndex i = 0; go && i < count; i++) {
        CTFontDescriptorRef source = CFArrayGetValueAtIndex(descriptors, i);
        CTFontDescriptorRef match = CTFontDescriptorCreateMatchingFontDescriptor(source, mandatoryAttributes);
        if (!match) continue;
        CFArrayAppendValue(all, match);
        CFArrayRef one = CFArrayCreate(kCFAllocatorDefault, (const void **)&match, 1, &kCFTypeArrayCallBacks);
        go = report(progressBlock, kCTFontDescriptorMatchingDidMatch, one, source);
        CFRelease(one);
        CFRelease(match);
    }
    if (go) report(progressBlock, kCTFontDescriptorMatchingDidFinish, all, NULL);
    CFRelease(all);
    return true;
}
