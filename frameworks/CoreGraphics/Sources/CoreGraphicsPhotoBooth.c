// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CoreGraphics and private CGS (WindowServer connection) functions Photo Booth imports. Reef has one display and no
// WindowServer: the answers are those of a session with one display and no window tags or captures.

#include <CoreGraphics/CoreGraphics.h>

// The colour space of the device a context draws to: a bitmap's own space, else sRGB.
CGColorSpaceRef CGContextCopyDeviceColorSpace(CGContextRef context)
{
    CGColorSpaceRef space = context ? CGBitmapContextGetColorSpace(context) : NULL;
    return space ? CGColorSpaceRetain(space) : CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
}

// The screen flash of the visual bell: Reef's displays have none.
void CGDisplayVisualBell(void) {}

typedef int CGSConnectionID;
typedef int CGError_;

// A further connection to the (absent) WindowServer: the process has one, number 1.
CGError_ CGSNewConnection(void *attributes, CGSConnectionID *connection)
{
    if (connection)
        *connection = 1;
    return 0;
}

CGError_ CGSGetOnlineDisplayList(uint32_t max, CGDirectDisplayID *displays, uint32_t *count)
{
    return CGGetOnlineDisplayList(max, displays, count);
}
// Frame rate and update statistics of the WindowServer: none.
CGError_ CGSGetPerformanceData(CGSConnectionID cid, float *frameRate, float *updateRate, float *a, float *b)
{
    if (frameRate) *frameRate = 0;
    if (updateRate) *updateRate = 0;
    if (a) *a = 0;
    if (b) *b = 0;
    return 0;
}
CGError_ CGSGetWindowTags(CGSConnectionID cid, uint32_t wid, uint32_t *tags, int count)
{
    for (int i = 0; tags && i < count; i++)
        tags[i] = 0;
    return 0;
}
CGError_ CGSSetWindowTags(CGSConnectionID cid, uint32_t wid, const uint32_t *tags, int count) { return 0; }
// A hardware capture of windows: no WindowServer to capture from.
CFArrayRef CGSHWCaptureWindowList(CGSConnectionID cid, uint32_t *windows, int count, uint32_t options) { return NULL; }
double CGSSecondsSinceLastInputEvent(int eventType) { return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType); }
