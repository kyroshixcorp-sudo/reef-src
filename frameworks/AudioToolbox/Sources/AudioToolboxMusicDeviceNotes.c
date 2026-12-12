// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// MusicDeviceStartNote / MusicDeviceStopNote (MusicDevice.h, macOS 10.0): the extended note API of music device
// audio units. Photo Booth plays its countdown beeps with them. Apple's synth (DLSMusicDevice) treats the group as
// the MIDI channel, the note parameters' pitch and velocity as the MIDI note and velocity, and answers the note number
// as the note instance; here the notes go to the unit as MIDI note-on / note-off events.

#include <AudioToolbox/AudioToolbox.h>
#include <math.h>

OSStatus MusicDeviceStartNote(MusicDeviceComponent unit, MusicDeviceInstrumentID instrument, MusicDeviceGroupID group,
                              NoteInstanceID *outNote, UInt32 offsetSampleFrame, const MusicDeviceNoteParams *params)
{
    (void)instrument;
    if (!unit || !params) return kAudio_ParamError;
    UInt32 note = (UInt32)lrintf(params->mPitch) & 0x7f;
    UInt32 velocity = (UInt32)lrintf(params->mVelocity) & 0x7f;
    OSStatus status = MusicDeviceMIDIEvent(unit, 0x90 | (group & 0x0f), note, velocity, offsetSampleFrame);
    if (outNote) *outNote = note;
    return status;
}

OSStatus MusicDeviceStopNote(MusicDeviceComponent unit, MusicDeviceGroupID group, NoteInstanceID note,
                             UInt32 offsetSampleFrame)
{
    if (!unit) return kAudio_ParamError;
    return MusicDeviceMIDIEvent(unit, 0x80 | (group & 0x0f), note & 0x7f, 0, offsetSampleFrame);
}
