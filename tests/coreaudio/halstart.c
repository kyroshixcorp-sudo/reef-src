// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// Build on the Mac: clang -O1 -o halstart halstart.c -framework CoreAudio; ./halstart (output) or ./halstart in (input).
// Measures the time from AudioDeviceStart to the first IOProc call on the default output device.
#include <CoreAudio/CoreAudio.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <unistd.h>
static volatile uint64_t first, startCall, startRet;
static volatile int calls;
static OSStatus proc(AudioObjectID d, const AudioTimeStamp *n, const AudioBufferList *i, const AudioTimeStamp *it,
                     AudioBufferList *o, const AudioTimeStamp *ot, void *u) {
    if (!calls++) first = mach_absolute_time();
    return 0;
}
int main(int argc, char **argv) {
    AudioObjectID dev = 0; UInt32 size = sizeof dev;
    AudioObjectPropertyAddress a = {argc > 1 ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
                                    kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    OSStatus r = AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &size, &dev);
    printf("device %u (%d)\n", dev, (int)r);
    UInt32 frames = 0; size = sizeof frames;
    AudioObjectPropertyAddress b = {kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioObjectGetPropertyData(dev, &b, 0, NULL, &size, &frames);
    AudioDeviceIOProcID id;
    r = AudioDeviceCreateIOProcID(dev, proc, NULL, &id);
    mach_timebase_info_data_t tb; mach_timebase_info(&tb);
    for (int k = 0; k < 5; k++) {
        calls = 0; first = 0;
        startCall = mach_absolute_time();
        r = AudioDeviceStart(dev, id);
        startRet = mach_absolute_time();
        int callsAtReturn = calls;
        usleep(500000);
        printf("start %d: returned after %.2f ms, calls at return %d, first IOProc %.2f ms after the call, frames %u\n", (int)r,
               (startRet - startCall) * tb.numer / tb.denom / 1e6, callsAtReturn,
               first ? (first - startCall) * tb.numer / tb.denom / 1e6 : -1.0, frames);
        AudioDeviceStop(dev, id);
        usleep(300000);
    }
    return 0;
}
