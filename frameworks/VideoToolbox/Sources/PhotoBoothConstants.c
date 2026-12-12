// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// String constants of VideoToolbox that PhotoBooth imports, with the values of Apple's framework (tools/apple-values).

#include <CoreFoundation/CoreFoundation.h>

__attribute__((weak)) const CFStringRef kVTDownsamplingMode_Decimate = CFSTR("Decimate");
__attribute__((weak)) const CFStringRef kVTPixelTransferPropertyKey_DestinationPixelAspectRatio = CFSTR("DestinationPixelAspectRatio");
__attribute__((weak)) const CFStringRef kVTPixelTransferPropertyKey_DownsamplingMode = CFSTR("DownsamplingMode");
