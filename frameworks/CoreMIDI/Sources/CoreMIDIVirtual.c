// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// Virtual MIDI endpoints (MIDISourceCreateWithProtocol, MIDIDestinationCreateWithProtocol) as CoreMIDI keeps them:
// objects with properties, counted among the system's sources and destinations. Reef's CoreMIDI has neither the
// functions nor the objects. Behaviour observed on macOS 26 (EVIDENCE.md): a new endpoint has its name as
// kMIDIPropertyName and kMIDIPropertyDisplayName, a random unique ID, kMIDIPropertyProtocolID; every other property
// answers kMIDIUnknownProperty until it is set; it belongs to no entity; MIDIObjectFindByUniqueID finds it; it is
// listed by MIDIGetSource / MIDIGetDestination after the devices' endpoints; a port connects to a virtual source but
// not to a destination (kMIDIWrongEndpointType); a disposed endpoint answers paramErr. GarageBand reads the name of
// each endpoint and reports "Error in CoreMidi: 1" when it cannot.
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

typedef uint32_t MIDIObjectRef;
enum { kSource = 2, kDestination = 3 };
enum { paramErr = -50, kMIDIObjectNotFound = -10842, kMIDIUnknownProperty = -10835, kMIDIWrongEndpointType = -10832 };
extern unsigned long MIDIGetNumberOfDevices(void);
extern const CFStringRef kMIDIPropertyName, kMIDIPropertyDisplayName, kMIDIPropertyUniqueID, kMIDIPropertyProtocolID;

typedef struct Endpoint {
    MIDIObjectRef ref;
    int type;
    CFMutableDictionaryRef properties;   // kMIDIPropertyName, kMIDIPropertyUniqueID, ... and whatever is set later
    struct Endpoint *next;
} Endpoint;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static Endpoint *endpoints;               // in creation order
static MIDIObjectRef nextRef = 0x7f000000;   // far from the references of Reef's CoreMIDI

static void *original(const char *name) {
    static void *image;
    if (!image) {
        Dl_info info;
        if (dladdr((const void *)MIDIGetNumberOfDevices, &info)) image = info.dli_fbase;
    }
    return image ? dlsym(image, name) : NULL;
}

static int logging(void) {
    static int on = -1;
    if (on < 0) on = getenv("REEF_LOG_MIDI") != NULL;
    return on;
}

static Endpoint *find(MIDIObjectRef ref) {
    for (Endpoint *e = endpoints; e; e = e->next) if (e->ref == ref) return e;
    return NULL;
}

static int virtualRange(MIDIObjectRef ref) { return ref >= 0x7f000000; }

static Endpoint *findUniqueID(int32_t id) {
    for (Endpoint *e = endpoints; e; e = e->next) {
        CFNumberRef n = CFDictionaryGetValue(e->properties, kMIDIPropertyUniqueID);
        int32_t v;
        if (n && CFNumberGetValue(n, kCFNumberSInt32Type, &v) && v == id) return e;
    }
    return NULL;
}

static void setInteger(Endpoint *e, CFStringRef key, int32_t value) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &value);
    CFDictionarySetValue(e->properties, key, n);
    CFRelease(n);
}

static int32_t create(int type, CFStringRef name, int32_t protocol, MIDIObjectRef *out) {
    if (!out) return paramErr;
    Endpoint *e = calloc(1, sizeof *e);
    e->type = type;
    e->properties = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (name) {
        CFDictionarySetValue(e->properties, kMIDIPropertyName, name);
    }
    setInteger(e, kMIDIPropertyProtocolID, protocol);
    pthread_mutex_lock(&lock);
    int32_t id;
    do id = (int32_t)arc4random(); while (id == 0 || findUniqueID(id));
    setInteger(e, kMIDIPropertyUniqueID, id);
    e->ref = nextRef++;
    Endpoint **tail = &endpoints;
    while (*tail) tail = &(*tail)->next;
    *tail = e;
    pthread_mutex_unlock(&lock);
    *out = e->ref;
    if (logging()) fprintf(stderr, "midi: virtual %s %u unique ID %d\n", type == kSource ? "source" : "destination", e->ref, id);
    return 0;
}

int32_t MIDISourceCreateWithProtocol(MIDIObjectRef client, CFStringRef name, int32_t protocol, MIDIObjectRef *out) {
    return create(kSource, name, protocol, out);
}

int32_t MIDIDestinationCreateWithProtocol(MIDIObjectRef client, CFStringRef name, int32_t protocol, MIDIObjectRef *out, void *block) {
    return create(kDestination, name, protocol, out);
}

int32_t MIDIEndpointDispose(MIDIObjectRef endpoint) {
    pthread_mutex_lock(&lock);
    for (Endpoint **p = &endpoints; *p; p = &(*p)->next) {
        if ((*p)->ref != endpoint) continue;
        Endpoint *e = *p;
        *p = e->next;
        pthread_mutex_unlock(&lock);
        CFRelease(e->properties);
        free(e);
        return 0;
    }
    pthread_mutex_unlock(&lock);
    return kMIDIObjectNotFound;
}

int32_t MIDIEndpointGetEntity(MIDIObjectRef endpoint, MIDIObjectRef *entity) {
    if (entity) *entity = 0;
    return kMIDIObjectNotFound;
}

static unsigned long countOf(int type) {
    unsigned long n = 0;
    pthread_mutex_lock(&lock);
    for (Endpoint *e = endpoints; e; e = e->next) n += e->type == type;
    pthread_mutex_unlock(&lock);
    return n;
}

static MIDIObjectRef nth(int type, unsigned long index) {
    MIDIObjectRef r = 0;
    pthread_mutex_lock(&lock);
    for (Endpoint *e = endpoints; e; e = e->next)
        if (e->type == type && index-- == 0) { r = e->ref; break; }
    pthread_mutex_unlock(&lock);
    return r;
}

unsigned long MIDIGetNumberOfSources(void) {
    static unsigned long (*f)(void);
    if (!f) f = original("MIDIGetNumberOfSources");
    return (f ? f() : 0) + countOf(kSource);
}

unsigned long MIDIGetNumberOfDestinations(void) {
    static unsigned long (*f)(void);
    if (!f) f = original("MIDIGetNumberOfDestinations");
    return (f ? f() : 0) + countOf(kDestination);
}

MIDIObjectRef MIDIGetSource(unsigned long index) {
    static unsigned long (*count)(void);
    static MIDIObjectRef (*f)(unsigned long);
    if (!f) { f = original("MIDIGetSource"); count = original("MIDIGetNumberOfSources"); }
    unsigned long devices = count ? count() : 0;
    return index < devices ? f(index) : nth(kSource, index - devices);
}

MIDIObjectRef MIDIGetDestination(unsigned long index) {
    static unsigned long (*count)(void);
    static MIDIObjectRef (*f)(unsigned long);
    if (!f) { f = original("MIDIGetDestination"); count = original("MIDIGetNumberOfDestinations"); }
    unsigned long devices = count ? count() : 0;
    return index < devices ? f(index) : nth(kDestination, index - devices);
}

int32_t MIDIObjectFindByUniqueID(int32_t uniqueID, MIDIObjectRef *object, int32_t *type) {
    pthread_mutex_lock(&lock);
    Endpoint *e = findUniqueID(uniqueID);
    if (object) *object = e ? e->ref : 0;
    if (type) *type = e ? e->type : -1;
    pthread_mutex_unlock(&lock);
    return e ? 0 : kMIDIObjectNotFound;
}

// A property of a virtual endpoint: its value (retained) or NULL; *status says why there is none.
static CFTypeRef copyProperty(MIDIObjectRef object, CFStringRef property, int32_t *status) {
    CFTypeRef v = NULL;
    pthread_mutex_lock(&lock);
    Endpoint *e = find(object);
    if (!e) *status = paramErr;
    else {
        v = CFDictionaryGetValue(e->properties, property);
        if (!v && CFEqual(property, kMIDIPropertyDisplayName)) v = CFDictionaryGetValue(e->properties, kMIDIPropertyName);
        if (v) CFRetain(v);
        *status = v ? 0 : kMIDIUnknownProperty;
    }
    pthread_mutex_unlock(&lock);
    return v;
}

int32_t MIDIObjectGetStringProperty(MIDIObjectRef object, CFStringRef property, CFStringRef *value) {
    if (!object) return paramErr;   // as CoreMIDI; Reef's answers kMIDIObjectNotFound
    if (!virtualRange(object)) {
        static int32_t (*f)(MIDIObjectRef, CFStringRef, CFStringRef *);
        if (!f) f = original("MIDIObjectGetStringProperty");
        return f ? f(object, property, value) : kMIDIObjectNotFound;
    }
    int32_t status;
    CFTypeRef v = copyProperty(object, property, &status);
    if (v && CFGetTypeID(v) != CFStringGetTypeID()) { CFRelease(v); v = NULL; status = kMIDIUnknownProperty; }
    if (value) *value = v;
    else if (v) CFRelease(v);
    return status;
}

int32_t MIDIObjectGetIntegerProperty(MIDIObjectRef object, CFStringRef property, int32_t *value) {
    if (!object) return paramErr;
    if (!virtualRange(object)) {
        static int32_t (*f)(MIDIObjectRef, CFStringRef, int32_t *);
        if (!f) f = original("MIDIObjectGetIntegerProperty");
        return f ? f(object, property, value) : kMIDIObjectNotFound;
    }
    int32_t status;
    CFTypeRef v = copyProperty(object, property, &status);
    if (v) {
        if (CFGetTypeID(v) != CFNumberGetTypeID()) status = kMIDIUnknownProperty;
        else if (value) CFNumberGetValue(v, kCFNumberSInt32Type, value);
        CFRelease(v);
    }
    return status;
}

int32_t MIDIObjectSetIntegerProperty(MIDIObjectRef object, CFStringRef property, int32_t value) {
    if (!virtualRange(object)) return 0;   // Reef's CoreMIDI keeps no properties of its objects
    pthread_mutex_lock(&lock);
    Endpoint *e = find(object);
    if (e) setInteger(e, property, value);
    pthread_mutex_unlock(&lock);
    return e ? 0 : paramErr;
}

int32_t MIDIPortConnectSource(MIDIObjectRef port, MIDIObjectRef source, void *ref) {
    if (!virtualRange(source)) {
        static int32_t (*f)(MIDIObjectRef, MIDIObjectRef, void *);
        if (!f) f = original("MIDIPortConnectSource");
        return f ? f(port, source, ref) : kMIDIObjectNotFound;
    }
    pthread_mutex_lock(&lock);
    Endpoint *e = find(source);
    int32_t status = !e ? paramErr : e->type == kSource ? 0 : kMIDIWrongEndpointType;
    pthread_mutex_unlock(&lock);
    if (logging()) fprintf(stderr, "midi: MIDIPortConnectSource(%u, %u) -> %d\n", port, source, status);
    return status;
}

int32_t MIDIPortDisconnectSource(MIDIObjectRef port, MIDIObjectRef source) {
    if (!virtualRange(source)) {
        static int32_t (*f)(MIDIObjectRef, MIDIObjectRef);
        if (!f) f = original("MIDIPortDisconnectSource");
        return f ? f(port, source) : kMIDIObjectNotFound;
    }
    pthread_mutex_lock(&lock);
    int32_t status = find(source) ? 0 : paramErr;
    pthread_mutex_unlock(&lock);
    return status;
}
