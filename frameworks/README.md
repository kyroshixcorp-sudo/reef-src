# Frameworks for Reef

Our own implementations of Apple frameworks (or of the symbols Reef's frameworks lack), so that
real Mac apps start on Reef. Everything is built on the Mac VM (compiler and SDK stay there; no Apple
file is copied into this repository) and installed into a Reef root.

Layout of a framework `Name/`:
- `Sources/*.swift|*.c|*.m` the code (`Sources/include/module.modulemap` makes a Clang module shared with later builds)
- `build.cfg` shell variables: `KIND` (`swift`, `c` or `wrapper`), `DEST` (`Frameworks` or `PrivateFrameworks`),
  `VERSION` (default `A`), `DEPS` (our frameworks to link), and for wrappers `MODULE`, `APPLE_MODULE`, `REDIRECT`,
  `REDIRECT_TO`, `SLOT_ALIASES`, `INSTALL_NAME`, `ROOT_FILE`.
- `apple-symbols.txt` (wrappers) the mangled names the app imports and Reef lacks (from `reef --list-missing`).

## Build
`./build.sh Name...` (dependencies first) uploads this tree to `~/fwbuild` on the Mac VM
(`ssh -p 2229`, key `~/fbsd-vm/id_ed25519`, always batch mode), runs `mac-build.sh` there
(`-target x86_64-apple-macos14.0`, library evolution, Apple's install name) and fetches `out/lib/Name.dylib`.

## Install and test
`./install.sh ROOT Name...` copies into a Reef root (`<folder of bin/reef>/../lib/cutefish-reef`).
For the test container: `./rb.sh install Name...`, `./rb.sh missing` (`reef --list-missing` on Calculator),
`./rb.sh run [secs]`. `reef --stub-missing=zero` lists every symbol our code needs that Reef lacks.

## Wrapper technique (symbols that belong to a framework Reef already has)
The code lives in a support module of ours (`FoundationSupport`, `SwiftUISupport`, ...). The wrapper dylib has
Apple's install name and re-exports Reef's original, which stays beside it as `<name>.reef-orig`
(`rb.sh install` keeps it). `alias.py` demangles Apple's names and our symbols, drops `(extension in X):`,
renames the support module to Apple's and emits `-alias _ours _apples` for each match (misses are printed).
The aliases cover functions, types, descriptors and opaque result descriptors. References to the framework itself
(and `REDIRECT`ed libraries such as SwiftUICore, which Reef folds into SwiftUI) are rewritten to the original.
Rules: the generic signature (requirements) of our declaration must be Apple's, or the calling convention differs;
a protocol requirement Reef's protocol lacks cannot be added (see `SLOT_ALIASES`).

## Media playback (AVFoundation, AVKit)
Reef's AVFoundation has the classes but no engine. The AVFoundation wrapper adds one over the host's FFmpeg libraries
(looked up at run time, never linked or shipped): assets load their tracks, items decode ahead on their own threads,
sound goes to the AppKit host's audio output, AVPlayerLayer gets the pictures. The AVKit wrapper's AVPlayerView shows
them with floating controls. Evidence: AVFoundation/EVIDENCE.md. Debug output: `REEF_AV_LOG=1`.

## GarageBand (10.4.15) and the audio stack
GarageBand runs on Reef up to playing its own instruments (window, project chooser, a new project with a software
instrument track, Musical Typing sounding through PulseAudio). What it needed beyond missing symbols:
- `libSystem` + `libobjc`: categories on Swift class stubs (`__objc_catlist2`) wait for `_objc_realizeClassFromSwift`, as in
  Apple's libobjc; the default malloc zone has a page of its own (apps patch and re-protect it); `dlsym` answers no symbol
  for addresses outside every image (stubs of `reef --stub-missing`).
- `CoreAudio`: device IO. Reef's `AudioDeviceStart` is a stub; the IO procs of started devices run from an output
  AudioQueue of Reef's AudioToolbox (buffers of >= 1024 frames in IO cycles of the device frame size, host time from the
  sample time), stream formats and buffer sizes answered. `REEF_LOG_HAL=1` traces the property calls and the IO.
- `CoreServices`: the Time Manager (`TMTask` has Timer.h's 2-byte packing; GarageBand's sequencer timer re-primes itself),
  Carbon memory, Spotlight queries without an index. `CoreMIDI`: virtual endpoints; `REEF_LOG_MIDI=1`.
- `Accelerate`: the vDSP, vForce, vImage, BLAS and LAPACK (`$NEWLAPACK$ILP64`) functions it imports.
- `AppKit`/`Foundation`: cell numbers through NSCell's own object value, private toolkit methods, KVO old style
  dependent keys, `NSMutableArray removeObject:` keeping its argument alive, keyed unarchiver versions.
- `tools/apple-values`: `symvals` (Mac) tells what an exported symbol is and its value; `constants.py` writes the string
  constants as weak definitions (several agents can define the same constant in one framework).

Bring-up aids (environment, off by default): `REEF_IGNORE_UNRECOGNIZED=1` (unrecognized messages answer zero and are
printed once; out-of-range attribute ranges are skipped); test aids of the AppKit wrapper: `REEF_PRESS="secs:Title;..."`
(press a button by title, retried for 60 s), `REEF_PRESS_LIST=secs` (windows, buttons, targets, actions, toolbar items),
`REEF_SEND="secs:Window title:selector"` (action to the window's controller), `REEF_KEYS="secs:cmd+k;secs:a/400"` (keys,
held for milliseconds). GarageBand still runs with `reef --stub-missing` (its Swift imports from SwiftUI, Charts, CoreML
and a few overlays are not written yet).

## Tumult Hype 4 (4.1.x)
Hype runs on Reef up to making an animation and showing it in a browser: start, trial activation, the document window
with its scene editor, inserting shapes, recording animations on the timeline, colours, Preview in Browser and File >
Export as HTML5 > Folder (`tools/hype-demo.py` builds a 20 s animation that way). What it needed:
- `libSystem`: `bind` of the IPv6 wildcard beside an IPv4 wildcard on the same port, as BSD allows (its preview server).
- `CFNetwork`: `CFHTTPMessageCopyRequestURL` of a received request relative to `http://Host/` (CocoaHTTPServer routes on
  the relative string). Evidence: CFNetwork/EVIDENCE.md.
- `WebKit`: the legacy WebView's Objective-C DOM (`DOMDocument`, nodes, elements, styles, ranges, events) as proxies of
  page objects driven through synchronous script evaluation, and `WebFrameView` with its scroll and document views
  following the page; a web view that does not draw its background gets the colour of the view behind it (Reef's page
  is opaque). `REEF_LOG_DOM=1` traces the DOM calls; `REEF_EVAL="secs:script"` evaluates a script in every web view.
- `AppKit`: borderless child windows become popups of their parent at their place (Reef made them toplevels the
  compositor placed anywhere); `NSWorkspace openURLs:withApplicationAtURL:options:configuration:error:`.
- Test aids added: arrow keys and Tab in `REEF_KEYS`; `REEF_COLORWELL="secs:N:#rrggbb"` (Nth visible colour well, binding
  and action); `REEF_FOCUS="secs:Class"`; `REEF_SAVE_PANEL="path|path"` (answers save/open panels in turn without
  showing them); `REEF_OPEN_URL_LOG=file` (logs URLs instead of opening them); `REEF_LOG_CHILD_WINDOWS=1`.
Notes: Hype reopens stderr on `~/Library/Logs/HypeLog.txt` (the folder must exist), so the aids' output is there. Under
a software compositor (sway with the pixman renderer) web views show tiled GPU buffers read as linear (rows repeated);
with a GPU renderer they draw right. Not working yet: File > Save ("The document could not be saved.", nothing is
written), editing text and Edit Element's Inner HTML (both hang), the toolbar items and the timecode text are not drawn.
