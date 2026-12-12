// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

#include <CoreFoundation/CoreFoundation.h>

// A pixel transfer session is a VTSession: its properties are set the way of every session (Reef's original has
// VTSessionSetProperty, not the pixel transfer spelling Photo Booth imports).
extern OSStatus VTSessionSetProperty(CFTypeRef session, CFStringRef key, CFTypeRef value);
OSStatus VTPixelTransferSessionSetProperty(CFTypeRef session, CFStringRef key, CFTypeRef value)
{
    return VTSessionSetProperty(session, key, value);
}
