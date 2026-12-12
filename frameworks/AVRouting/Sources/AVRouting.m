// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// AVRouting: output-device discovery (AirPlay and friends). Reef discovers no route device; the classes exist with
// their macOS 26 superclass (NSObject, Mac VM probe) so apps that subclass or message them keep working.
#import <Foundation/Foundation.h>

@interface AVOutputContext : NSObject
@end
@implementation AVOutputContext
@end

@interface AVOutputDevice : NSObject
@end
@implementation AVOutputDevice
@end

@interface AVOutputDeviceDiscoverySession : NSObject
@end
@implementation AVOutputDeviceDiscoverySession
@end
