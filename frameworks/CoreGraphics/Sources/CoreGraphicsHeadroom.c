// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// HDR content headroom of colours (macOS 15). Observed on the Mac VM: a colour made without headroom answers 1.0;
// CGColorCreateWithContentHeadroom(2, extended sRGB, ...) answers 2.0 with the space's components; a NULL space gives
// NULL. Reef's colours have no headroom field: the headroom of colours made here is kept beside them (the colour is
// retained by the table, so its address is not reused while it is there).

#include <CoreGraphics/CoreGraphics.h>
#include <pthread.h>

static CFMutableDictionaryRef headrooms;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

CGColorRef CGColorCreateWithContentHeadroom(float headroom, CGColorSpaceRef space, CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha)
{
    if (!space)
        return NULL;
    const CGFloat components[4] = {red, green, blue, alpha};
    CGColorRef color = CGColorCreate(space, components);
    if (color && headroom != 1) {
        pthread_mutex_lock(&lock);
        if (!headrooms)
            headrooms = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFNumberRef value = CFNumberCreate(NULL, kCFNumberFloatType, &headroom);
        CFDictionarySetValue(headrooms, color, value);
        CFRelease(value);
        pthread_mutex_unlock(&lock);
    }
    return color;
}

float CGColorGetContentHeadroom(CGColorRef color)
{
    float headroom = 1;
    pthread_mutex_lock(&lock);
    CFNumberRef value = headrooms && color ? CFDictionaryGetValue(headrooms, color) : NULL;
    if (value)
        CFNumberGetValue(value, kCFNumberFloatType, &headroom);
    pthread_mutex_unlock(&lock);
    return headroom;
}
