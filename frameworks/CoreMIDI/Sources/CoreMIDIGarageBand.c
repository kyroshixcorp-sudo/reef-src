// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>

// Property names of MIDI objects (CoreMIDI sets them at run time on Apple's side)
__attribute__((weak)) const CFStringRef kMIDIPropertyConnectionUniqueID = CFSTR("connUniqueID");
__attribute__((weak)) const CFStringRef kMIDIPropertyDriverOwner = CFSTR("driver");
__attribute__((weak)) const CFStringRef kMIDIPropertyIsBroadcast = CFSTR("isBroadcast");
__attribute__((weak)) const CFStringRef kMIDIPropertyProtocolID = CFSTR("protocol");
__attribute__((weak)) const CFStringRef kMIDIPropertyReceiveChannels = CFSTR("receiveChannels");
__attribute__((weak)) const CFStringRef kMIDIPropertySupportsGeneralMIDI = CFSTR("supportsGeneralMIDI");
__attribute__((weak)) const CFStringRef kMIDIPropertyTransmitChannels = CFSTR("transmitChannels");

// The device tree: Reef's CoreMIDI has no MIDI devices. Virtual endpoints are in CoreMIDIVirtual.c.
#include <stdatomic.h>
typedef uint32_t MIDIObjectRef;

int32_t MIDIReceived(MIDIObjectRef source, const void *packets) { return 0; }
int32_t MIDIReceivedEventList(MIDIObjectRef source, const void *events) { return 0; }
int32_t MIDIRestart(void) { if (getenv("REEF_LOG_MIDI")) fprintf(stderr, "midi: MIDIRestart\n"); return 0; }
unsigned long MIDIDeviceGetNumberOfEntities(MIDIObjectRef device) { return 0; }
MIDIObjectRef MIDIDeviceGetEntity(MIDIObjectRef device, unsigned long index) { return 0; }
unsigned long MIDIEntityGetNumberOfSources(MIDIObjectRef entity) { return 0; }
unsigned long MIDIEntityGetNumberOfDestinations(MIDIObjectRef entity) { return 0; }
MIDIObjectRef MIDIEntityGetSource(MIDIObjectRef entity, unsigned long index) { return 0; }
MIDIObjectRef MIDIEntityGetDestination(MIDIObjectRef entity, unsigned long index) { return 0; }
int32_t MIDIEntityGetDevice(MIDIObjectRef entity, MIDIObjectRef *device) { if (device) *device = 0; return -10842; }   // kMIDIObjectNotFound
int32_t MIDIObjectGetDataProperty(MIDIObjectRef object, CFStringRef property, CFDataRef *data) { return -10835; }   // kMIDIUnknownProperty
