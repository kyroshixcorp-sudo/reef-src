// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// AudioVideoBridging (IEEE 802.1 AVB on Ethernet). Reef has no AVB-capable interface, so the classes exist with
// their macOS 26 superclasses (Mac VM probe: AVBEthernetInterface : AVBInterface, the others : NSObject) and find
// no interface. Audio MIDI Setup subclasses AVBCentralManager; without these classes its subclass has no root class.
#import <Foundation/Foundation.h>

@interface AVBCentralManager : NSObject
@end
@implementation AVBCentralManager
@end

@interface AVBConfigurationURL : NSObject
@end
@implementation AVBConfigurationURL
@end

@interface AVBInterface : NSObject
+ (NSArray *)supportedInterfaces;
@end
@implementation AVBInterface
+ (NSArray *)supportedInterfaces { return @[]; }
@end

@interface AVBEthernetInterface : AVBInterface
@end
@implementation AVBEthernetInterface
@end

@interface AVBNub : NSObject
@end
@implementation AVBNub
@end

@interface AVBVirtualAudioConfiguration : NSObject
@end
@implementation AVBVirtualAudioConfiguration
@end
