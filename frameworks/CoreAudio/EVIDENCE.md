# CoreAudio wrapper: evidence

## When a started device's IO procs are first called
`tests/coreaudio/halstart.c` on the Mac VM (macOS 26.7.2, default devices of the VM, 512 frames at 48 kHz), five
start/stop rounds each, times from the AudioDeviceStart call:

| device | Start returned after (ms) | first IOProc call (ms) | calls before Start returned |
|---|---|---|---|
| output | 545, 42, 13, 14, 18 | 352, 49, 21, 26, 25 | 16 (first round), then 0 |
| input | 102, 52, 90, 92, 86 | 87, 59, 98, 100, 93 | 2 (first round), then 0 |

AudioDeviceStart is synchronous; once the engine is warm the first IOProc call comes 7-10 ms (about one IO cycle) after
it returns. The wrapper: the first cycle of a proc comes at least one IO cycle after AudioDeviceStart returns and at
least 25 ms after the call (350 ms for the first start of each device in the process). GarageBand needs it: MAAudioEngine starts its
devices in `MD::Init` and builds its IO buffers afterwards (`BuildIODriverStruct`, the input proc reads the buffer at
+0x21c70 of its engine); with the old fixed 20 ms from the call, a busy machine (GarageBand at nice 19 among 6 busy
loops) crashed 4 of 16 launches with SIGSEGV at 0x8 in the input proc.
With 25 ms for the second device (GarageBand starts output 40, then input 41, then builds both buffers) the input proc
still crashed 1 of 8 launches on the busy machine: the first start of every device waits 350 ms.
