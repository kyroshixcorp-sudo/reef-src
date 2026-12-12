// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// The platform plugin's properties (thermal and power policies of Mac models). Photo Booth asks one at start
// (IOPPFGetProperty(key) -> CFTypeRef or NULL, read from its call: one argument, the result tested for NULL).
// Reef's machines have no platform plugin: no property.

#include <CoreFoundation/CoreFoundation.h>

CFTypeRef IOPPFGetProperty(CFStringRef key) { return NULL; }
