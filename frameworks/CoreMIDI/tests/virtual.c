// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// Virtual endpoints: build on the Mac (clang -fblocks -framework CoreMIDI -framework CoreFoundation virtual.c), run there and
// on Reef, compare with virtual.expected (references and unique IDs differ per run: tests/virtual.sh masks them).
#include <CoreMIDI/CoreMIDI.h>
#include <stdio.h>
static void str(MIDIObjectRef o, CFStringRef p, const char *n) {
    CFStringRef v = NULL; OSStatus r = MIDIObjectGetStringProperty(o, p, &v); char b[128] = "";
    if (!r && v) CFStringGetCString(v, b, sizeof b, kCFStringEncodingUTF8);
    printf("  %s -> %d '%s'\n", n, (int)r, b);
}
static void num(MIDIObjectRef o, CFStringRef p, const char *n) {
    SInt32 v = 0; OSStatus r = MIDIObjectGetIntegerProperty(o, p, &v); printf("  %s -> %d %d\n", n, (int)r, (int)v);
}
static void dump(MIDIObjectRef o, const char *what) {
    printf("%s ref %u\n", what, (unsigned)o);
    str(o, kMIDIPropertyName, "name"); str(o, kMIDIPropertyDisplayName, "displayName"); str(o, kMIDIPropertyModel, "model");
    str(o, kMIDIPropertyManufacturer, "manufacturer"); str(o, kMIDIPropertyDriverOwner, "driver");
    num(o, kMIDIPropertyUniqueID, "uniqueID"); num(o, kMIDIPropertySupportsGeneralMIDI, "supportsGeneralMIDI");
    num(o, kMIDIPropertyReceiveChannels, "receiveChannels"); num(o, kMIDIPropertyTransmitChannels, "transmitChannels");
    num(o, kMIDIPropertyIsBroadcast, "isBroadcast"); num(o, kMIDIPropertyPrivate, "private"); num(o, kMIDIPropertyOffline, "offline");
    num(o, kMIDIPropertyProtocolID, "protocol");
    MIDIEntityRef e = 0; printf("  EndpointGetEntity -> %d %u\n", (int)MIDIEndpointGetEntity(o, &e), (unsigned)e);
}
int main(void) {
    MIDIClientRef c; MIDIClientCreate(CFSTR("probe"), NULL, NULL, &c);
    MIDIEndpointRef src, dst; MIDIPortRef in;
    printf("src create -> %d\n", (int)MIDISourceCreateWithProtocol(c, CFSTR("Probe Out"), kMIDIProtocol_1_0, &src));
    printf("dst create -> %d\n", (int)MIDIDestinationCreateWithProtocol(c, CFSTR("Probe In"), kMIDIProtocol_1_0, &dst, ^(const MIDIEventList *l, void *r) {}));
    dump(src, "source"); dump(dst, "destination");
    SInt32 id = 0; MIDIObjectGetIntegerProperty(src, kMIDIPropertyUniqueID, &id);
    MIDIObjectRef f = 0; MIDIObjectType t = 0; OSStatus r = MIDIObjectFindByUniqueID(id, &f, &t);
    printf("find src by id -> %d same=%d type=%d\n", (int)r, f == src, (int)t);
    printf("set uniqueID 12345 -> %d\n", (int)MIDIObjectSetIntegerProperty(src, kMIDIPropertyUniqueID, 12345)); num(src, kMIDIPropertyUniqueID, "uniqueID after");
    printf("set custom int -> %d\n", (int)MIDIObjectSetIntegerProperty(src, CFSTR("custom"), 7)); num(src, CFSTR("custom"), "custom");
    MIDIInputPortCreateWithProtocol(c, CFSTR("in"), kMIDIProtocol_1_0, &in, ^(const MIDIEventList *l, void *r) {});
    printf("connect port to own source -> %d\n", (int)MIDIPortConnectSource(in, src, NULL));
    printf("connect port to own destination -> %d\n", (int)MIDIPortConnectSource(in, dst, NULL));
    printf("sources %lu destinations %lu\n", MIDIGetNumberOfSources(), MIDIGetNumberOfDestinations());
    printf("get string of 0 -> %d\n", (int)MIDIObjectGetStringProperty(0, kMIDIPropertyName, &(CFStringRef){0}));
    printf("dispose src -> %d\n", (int)MIDIEndpointDispose(src)); str(src, kMIDIPropertyName, "name after dispose");
    return 0;
}
