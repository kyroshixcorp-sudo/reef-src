# CoreMIDI: evidence

## Virtual endpoints (macOS 26.7.2, 2026-12-12)
`tests/virtual.c` built and run on the Mac VM; output in `tests/virtual.expected` (references and unique IDs masked).
- A virtual source or destination made with `MIDISourceCreateWithProtocol` / `MIDIDestinationCreateWithProtocol` answers
  `kMIDIPropertyName` and `kMIDIPropertyDisplayName` with the name it was made with, `kMIDIPropertyUniqueID` with a random
  nonzero 32-bit value, `kMIDIPropertyProtocolID` with the protocol; model, manufacturer, driver owner, general MIDI,
  channels, broadcast, private, offline: `kMIDIUnknownProperty` (-10835) until set.
- `MIDIObjectSetIntegerProperty` stores any key (also a new unique ID); `MIDIObjectFindByUniqueID` finds the endpoint
  (type 2 for a source). `MIDIEndpointGetEntity`: -10842 (no entity).
- They count in `MIDIGetNumberOfSources` / `MIDIGetNumberOfDestinations`.
- `MIDIPortConnectSource` to the client's own virtual source: 0; to a virtual destination: -10832 (kMIDIWrongEndpointType).
- Properties of object 0 or of a disposed endpoint: -50 (paramErr).

## GarageBand 10.4.15
After a project is chosen GarageBand reads the properties of every source and destination (`MIDIObjectGetStringProperty`
name, model, manufacturer, display name, driver; integer unique ID, general MIDI, channels, broadcast, protocol). When the
name cannot be read it stores error 1 in a global, and the next idle pass shows "Error in CoreMidi:\n%ld" (localized key in
Localizable.strings). Found by disassembly of the x86_64 slice: the string's only reference loads that global; the stores
of 1 follow a failed `kMIDIPropertyName` read of an endpoint. With virtual endpoints that answer as above, the alert is gone.
It connects its input port to its own virtual destination; that fails with -10832 on macOS as well.
