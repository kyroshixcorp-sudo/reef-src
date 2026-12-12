// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

#include <CoreGraphics/CoreGraphics.h>

// Quartz Composer's shared colour spaces by index (0 generic RGB, 1 generic gray, ...): Reef has no Quartz Composer;
// every index answers the generic RGB space, kept for the process as QC's are.
CGColorSpaceRef QCGetIndexedColorSpace(int index)
{
    static CGColorSpaceRef rgb, gray;
    if (index == 1) {
        if (!gray) gray = CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
        return gray;
    }
    if (!rgb) rgb = CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB);
    return rgb;
}
