// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// Device IO: Reef's CoreAudio keeps IO procs but never starts a device (AudioDeviceStart answers
// kAudioHardwareNotRunningError). Here the IO procs of the started devices run from an output AudioQueue of Reef's
// AudioToolbox (which plays through the AppKit host's audio output): every queue buffer, the procs of input devices
// get silence, the procs of output devices fill the buffer, in the device's format (32-bit float, interleaved, the
// nominal rate and the channels of its stream configuration). The buffer frame size can be set.
#include <CoreAudio/CoreAudio.h>
#include <dlfcn.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

typedef struct OpaqueAudioQueue *AudioQueueRef;
typedef struct AudioQueueBuffer {
    const UInt32 mAudioDataBytesCapacity;
    void *const mAudioData;
    UInt32 mAudioDataByteSize;
    void *mUserData;
    const UInt32 mPacketDescriptionCapacity;
    void *const mPacketDescriptions;
    UInt32 mPacketDescriptionCount;
} AudioQueueBuffer, *AudioQueueBufferRef;
typedef void (*AudioQueueOutputCallback)(void *, AudioQueueRef, AudioQueueBufferRef);

struct proc {
    AudioObjectID device;
    AudioDeviceIOProc function;
    void *data;
    int started;
    UInt64 firstCycle;   // host time of the proc's first IO cycle
    int input;   // the device has input streams and no output streams
    struct proc *next;
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct proc *procs;
static AudioQueueRef queue;
static UInt32 frameSize = 512;
static UInt32 queueChannels = 2;
static Float64 queueRate = 48000;
static Float64 sampleTime;
static float *inputSilence;
static size_t inputSilenceSize;

extern UInt32 ReefDeviceChannels(AudioObjectID device, AudioObjectPropertyScope scope);
extern Float64 ReefDeviceRate(AudioObjectID device);

static void *toolbox(const char *name) {
    static void *image;
    if (!image) image = dlopen("/System/Library/Frameworks/AudioToolbox.framework/Versions/A/AudioToolbox", RTLD_LAZY);
    return image ? dlsym(image, name) : NULL;
}

UInt32 ReefDeviceFrameSize(void) { return frameSize; }
void ReefSetDeviceFrameSize(UInt32 frames) { if (frames >= 16 && frames <= 8192) frameSize = frames; }

int ReefDeviceIsRunning(AudioObjectID device) {
    int running = 0;
    pthread_mutex_lock(&lock);
    for (struct proc *p = procs; p; p = p->next) running |= p->device == device && p->started;
    pthread_mutex_unlock(&lock);
    return running;
}

// A started device does its first IO cycle a little later, as on Apple's HAL (the device and its IO thread start up
// first): GarageBand starts its devices (MD::Init) and only then builds the buffers its IO procs use
// (BuildIODriverStruct); a proc called too early ran before them (SIGSEGV at 0x8 in its input proc).
// Measured on the Mac VM (tests/coreaudio/halstart.c, CoreAudio/EVIDENCE.md): AudioDeviceStart is synchronous and the first
// IOProc call comes 7-10 ms (about one IO cycle) after it returns, 20-100 ms after the call, 350 ms after the call
// for the first start of the process (the HAL engine starts cold). Here: the first cycle of a proc comes at least
// one IO cycle after AudioDeviceStart returns, and at least 25 ms after the
// call (350 ms for the first start of each device in the process: the input device's first start took 87 ms, but
// GarageBand starts output and input one after the other and builds both buffers afterwards). Under a heavy load
// GarageBand's main thread was preempted for longer than the old 20 ms between the two.
static UInt64 ioPeriod(void) {
    return (UInt64)((Float64)frameSize / queueRate * 1e9);   // mach ticks are nanoseconds on Reef
}
static UInt64 startLatency(int cold) {
    return cold ? 350000000 : 25000000;
}

// One IO cycle of every started proc on a slice of frames, with time stamps from the sample time (the host time
// advances with the samples at the nominal rate, so the device clock is exact).
static UInt64 baseHostTime;
static void cycle(float *output, UInt32 frames) {
    AudioTimeStamp now = {0};
    now.mSampleTime = sampleTime;
    now.mHostTime = baseHostTime + (UInt64)(sampleTime / queueRate * 1e9);   // mach ticks are nanoseconds on Reef
    now.mRateScalar = 1;
    now.mFlags = kAudioTimeStampSampleTimeValid | kAudioTimeStampHostTimeValid | kAudioTimeStampRateScalarValid;
    AudioTimeStamp inputTime = now, outputTime = now;
    outputTime.mSampleTime += frames;
    outputTime.mHostTime += (UInt64)(frames / queueRate * 1e9);
    const UInt64 wall = mach_absolute_time();
    pthread_mutex_lock(&lock);
    for (int pass = 0; pass < 2; pass++) {
        for (struct proc *p = procs; p; p = p->next) {
            if (!p->started || wall < p->firstCycle || p->input != (pass == 0)) continue;
            if (p->input) {
                UInt32 channels = ReefDeviceChannels(p->device, kAudioObjectPropertyScopeInput);
                size_t size = (size_t)frames * 4 * (channels ? channels : 1);
                if (size > inputSilenceSize) { free(inputSilence); inputSilence = calloc(1, size); inputSilenceSize = size; }
                else memset(inputSilence, 0, size);
                AudioBufferList in = {1, {{channels ? channels : 1, (UInt32)size, inputSilence}}};
                p->function(p->device, &now, &in, &inputTime, NULL, &outputTime, p->data);
            } else {
                AudioBufferList list = {1, {{queueChannels, frames * 4 * queueChannels, output}}};
                p->function(p->device, &now, NULL, &inputTime, &list, &outputTime, p->data);
            }
        }
    }
    pthread_mutex_unlock(&lock);
    sampleTime += frames;
}

// A queue buffer holds several IO cycles of the device's buffer frame size: Reef's queue asks for buffers on a
// coarse timer, small buffers would starve it.
static void render(void *user, AudioQueueRef q, AudioQueueBufferRef buffer) {
    const UInt32 capacity = buffer->mAudioDataBytesCapacity / (4 * queueChannels);
    memset(buffer->mAudioData, 0, buffer->mAudioDataBytesCapacity);
    if (!baseHostTime) baseHostTime = mach_absolute_time();
    UInt32 done = 0;
    while (done < capacity) {
        UInt32 n = frameSize < capacity - done ? frameSize : capacity - done;
        cycle((float *)buffer->mAudioData + (size_t)done * queueChannels, n);
        done += n;
    }
    static unsigned long renders;
    if (getenv("REEF_LOG_HAL") && (renders++ % 500) == 0) {
        int n = 0;
        pthread_mutex_lock(&lock);
        for (struct proc *p = procs; p; p = p->next) n += p->started;
        pthread_mutex_unlock(&lock);
        fprintf(stderr, "hal: render %lu (%u frames in cycles of %u, %d procs running)\n", renders, capacity, frameSize, n);
    }
    buffer->mAudioDataByteSize = capacity * 4 * queueChannels;
    OSStatus (*enqueue)(AudioQueueRef, AudioQueueBufferRef, UInt32, const void *) = toolbox("AudioQueueEnqueueBuffer");
    if (enqueue) enqueue(q, buffer, 0, NULL);
}

static OSStatus startQueue(AudioObjectID output) {
    if (queue) return noErr;
    OSStatus (*newOutput)(const AudioStreamBasicDescription *, AudioQueueOutputCallback, void *, CFRunLoopRef, CFStringRef, UInt32, AudioQueueRef *) =
        toolbox("AudioQueueNewOutput");
    OSStatus (*allocate)(AudioQueueRef, UInt32, AudioQueueBufferRef *) = toolbox("AudioQueueAllocateBuffer");
    OSStatus (*start)(AudioQueueRef, const AudioTimeStamp *) = toolbox("AudioQueueStart");
    if (!newOutput || !allocate || !start) return kAudioHardwareNotRunningError;
    UInt32 channels = output ? ReefDeviceChannels(output, kAudioObjectPropertyScopeOutput) : 2;
    queueChannels = channels ? channels : 2;
    queueRate = output ? ReefDeviceRate(output) : 48000;
    AudioStreamBasicDescription format = {queueRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                          4 * queueChannels, 1, 4 * queueChannels, queueChannels, 32, 0};
    AudioQueueRef q = NULL;
    OSStatus r = newOutput(&format, render, NULL, NULL, NULL, 0, &q);
    if (r) return r;
    UInt32 frames = frameSize;
    while (frames < 1024) frames += frameSize;   // whole IO cycles, at least 1024 frames
    for (int i = 0; i < 3; i++) {
        AudioQueueBufferRef b = NULL;
        if (allocate(q, frames * 4 * queueChannels, &b) == noErr) render(NULL, q, b);
    }
    queue = q;
    return start(q, NULL);
}

static int hasOutput(AudioObjectID device) { return ReefDeviceChannels(device, kAudioObjectPropertyScopeOutput) > 0; }

OSStatus AudioDeviceCreateIOProcID(AudioObjectID device, AudioDeviceIOProc function, void *data, AudioDeviceIOProcID *id) {
    if (!function || !id) return kAudioHardwareIllegalOperationError;
    struct proc *p = calloc(1, sizeof *p);
    p->device = device;
    p->function = function;
    p->data = data;
    p->input = !hasOutput(device);
    pthread_mutex_lock(&lock);
    p->next = procs;
    procs = p;
    pthread_mutex_unlock(&lock);
    *id = (AudioDeviceIOProcID)p;
    return noErr;
}

OSStatus AudioDeviceDestroyIOProcID(AudioObjectID device, AudioDeviceIOProcID id) {
    pthread_mutex_lock(&lock);
    for (struct proc **p = &procs; *p; p = &(*p)->next) {
        if (*p == (struct proc *)id) {
            struct proc *gone = *p;
            *p = gone->next;
            free(gone);
            break;
        }
    }
    pthread_mutex_unlock(&lock);
    return noErr;
}

OSStatus AudioDeviceStart(AudioObjectID device, AudioDeviceIOProcID id) {
    static AudioObjectID warm[16];   // devices the process started before (their HAL engine is warm)
    AudioObjectID output = 0;
    const UInt64 called = mach_absolute_time();
    pthread_mutex_lock(&lock);
    int cold = 1;
    for (int i = 0; i < 16 && cold; i++) {
        if (warm[i] == device) cold = 0;
        else if (!warm[i]) { warm[i] = device; break; }
    }
    const UInt64 first = called + startLatency(cold);
    for (struct proc *p = procs; p; p = p->next) {
        if (p->device == device && (!id || p == (struct proc *)id) && !p->started) {
            p->started = 1;
            p->firstCycle = first;
        }
        if (p->started && !p->input) output = p->device;
    }
    pthread_mutex_unlock(&lock);
    if (!output) {
        AudioObjectPropertyAddress a = {kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
        UInt32 size = sizeof output;
        AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &size, &output);
    }
    OSStatus r = startQueue(output);
    // the first IO cycle comes at least one IO cycle after the return
    const UInt64 returned = mach_absolute_time() + ioPeriod();
    pthread_mutex_lock(&lock);
    for (struct proc *p = procs; p; p = p->next)
        if (p->started && p->firstCycle == first && first < returned)   // the procs started by this call
            p->firstCycle = returned;
    pthread_mutex_unlock(&lock);
    if (getenv("REEF_LOG_HAL")) fprintf(stderr, "hal: start %u -> %d\n", device, (int)r);
    return r;
}

OSStatus AudioDeviceStop(AudioObjectID device, AudioDeviceIOProcID id) {
    pthread_mutex_lock(&lock);
    for (struct proc *p = procs; p; p = p->next)
        if (p->device == device && (!id || p == (struct proc *)id)) p->started = 0;
    pthread_mutex_unlock(&lock);
    return noErr;
}
