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
  A started proc's first IO cycle comes one IO cycle after `AudioDeviceStart` returns, at least 25 ms after the call
  and 350 ms after the first start of each device (measured on the Mac: `CoreAudio/EVIDENCE.md`); GarageBand builds its
  IO buffers after starting the devices. The early crash in an autorelease pool pop (an object freed before the pop;
  seen 7 times on 2026-12-12, not reproduced since in about 260 launches) is not explained yet; a race in Reef's
  libobjc that frees objects that way is fixed by `macho/patches/libobjc.A.custom-rr.txt` (docs/MACHO.md), but
  GarageBand did not crash even with that race's window widened, so it is probably not that crash.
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
held for milliseconds), `REEF_KEYS_FIFO=path` (a named pipe read during the run, one command per line: `press:Title`,
`keys:SPEC` with REEF_KEYS's syntax and the seconds counted from the read, or a key typed at once; for scripts that act
when they see the app is ready, e.g. the GarageBand quick demo). Blocks queued in the same run loop batch run in turn:
a press whose click opens a modal alert holds the other blocks of its batch until the alert ends, so press the alert's
button from a later block (the pipe, or a later time). GarageBand still runs with `reef --stub-missing` (its Swift imports from SwiftUI, Charts, CoreML
and a few overlays are not written yet).

State on 2026-12-12 (HEAD package and wrappers): window, project chooser and the new project's Create New Track sheet
work (with `REEF_IGNORE_UNRECOGNIZED=1`; the Open Recent menu setup and a few NSSegmentedCell asset methods
are still answered with zero). `CoreMIDI` now keeps virtual endpoints with their properties
(`CoreMIDI/EVIDENCE.md`; without them GarageBand showed "Error in CoreMidi: 1"). Pressing Create for a MIDI track
crashed in `__dynamic_cast` (MADSP `CConvReverbShell::GetRealLength`, Space Designer setup): the loader dropped the addend
of chained-fixup binds, so MADSP's type_infos pointed at `__si_class_type_info`'s vtable + 0 instead of + 16 and every
virtual call on a type_info went two slots early (`search_below_dst` became `can_catch`). Fixed in `src/loader/linker.cpp`
(inline 8-bit bind addend and the addend of `DYLD_CHAINED_IMPORT_ADDEND`/`ADDEND64` imports, as dyld); Create now makes
the Classic Electric Piano track, and Musical Typing plays it (C D E F G measured on the null sink). Linux kills the
process when a real-time thread reaches RLIMIT_RTTIME (RealtimeKit's 200 ms); XNU demotes such a thread instead
(fail-safe). Two fixes made GarageBand survive Create: the Time Manager (`CoreServices`) runs its tasks on one timer thread
as CarbonCore does (it ran them on dispatch workers, and GarageBand's sequencer routine made each of them real-time, one
spinning in `dispatch_async`), and the loader's watchdog (`src/loader/realtime.cpp`) demotes a real-time thread after
75 ms without blocking and promotes it again later. The old SIGXCPU demotion never worked: RealtimeKit sets
`SCHED_RESET_ON_FORK` and `sched_setscheduler(SCHED_OTHER)` without it is EPERM (`tests/realtime/run.sh`). The bring-up
aid `REEF_REALTIME=0` (no real-time threads, as without RealtimeKit) is no longer needed; `REEF_RT_DEBUG=1` prints the
watched threads. Recording works: R starts it (metronome count, the LCD shows the record mark and the chords), Musical Typing notes are
recorded, Space stops, Return goes back and Space plays the notes back at their recorded times (measured on the null
sink). The arrange area (ruler, track name, lane, the region and its notes) draws: it is not Metal (only the playhead,
`CLgPlayheadView`, is an MTKView) but plain `drawRect:` of `CLgSectionView`, whose drawing code (Logic's UniLib) asks
`+[NSView focusView]` for the view being drawn and otherwise `-lockFocusIfCanDraw`; Reef had neither (nil, NO), so it
drew nothing. The AppKit wrapper now answers `+focusView` with the view in `-_drawContentsInContext:local:beforeSubviews:`
(per-thread stack), as AppKit locks focus on a view around `drawRect:`. Still seen once: an early over-release in a dispatch worker's autorelease pool.
Test state: reef uses the passwd home, not `$HOME`; remove `~/Music/GarageBand/Untitled*.band`, the savedState,
`NSRecentDocumentURLs` and `unsavedAutosavedURLs` (com.apple.garageband10.plist) between runs, or GarageBand reopens the
last project.

## Apple's own apps (hackathon 2026-12-12, branch `apps`)
State with these wrappers installed in a Reef root (private prefix; `reef --stub-missing`, `=zero` for the
Creator Studio apps):
- QuickTime Player: files named on the command line open (`AppKitOpenArguments.m`, as macOS AppKit); mp4/mov H.264 +
  AAC play with picture and sound. Clean `~/Library/Saved Application State/com.apple.QuickTimePlayerX.savedState`
  between killed runs or a "Reopen windows?" alert takes the keys.
- Photo Booth (branch `photobooth`): live preview of a V4L2 camera (`tools/virtual-camera.sh`: v4l2loopback
  /dev/video10 with SMPTE bars), File > Take Photo counts down and saves the JPEG to the library, the Effects grid
  shows and Sepia, Black and White, Plastic Camera, Color Pencil and the distortions with known kernels apply live and
  in the photo (`tools/photobooth-demo.sh`). What it needed:
  - `AppKitLaunchActivation.m`: activation after finishLaunching's queued work (Photo Booth chooses its camera in
    work queued by applicationDidFinishLaunching: and starts the session from applicationDidBecomeActive:).
  - AVFoundation: systemPreferredCamera KVO, published once after the camera is first asked for (Photo Booth sets its
    camera status only from that observation).
  - CoreImage: `imageWithCVPixelBuffer:` (420v, 2vuy, yuvs, BGRA), Metal contexts and `render:toMTLTexture:...`
    (CPU render + blit on the command buffer), CICrop, CIAffineTransform.
  - QuartzCore: private `-[CALayer size]`, `-[CAMetalLayer isDrawableAvailable]`; re-parenting a layer never sends it
    `-removeFromSuperlayer` (macOS does not; Reef did, which killed LoadingLayer's first-frame observer).
  - AppKit: private `-[NSBitmapImageRep _getCGImageRefCreateIfNecessary]` (else the JPEG had no image);
    AudioToolbox `MusicDeviceStartNote/StopNote` (countdown beeps); Vision face tracking classes (no faces found).
  - Evidence for each private method and behaviour: probes run on the Mac VM (macOS 26), see the commit messages.
  - CoreImage for the effects: Vision face tracking classes (no faces found), CIConstantColorGenerator, a real
    CICrop, CIColor class colours, `imageWithContentsOfURL:`, the variadic `-[CIFilter apply:]`, and Photo Booth's
    kernel-language kernels (fishEye, funHouse, CIMirrorEdge) run natively (`CoreImageKernels.m`).
  - Preview orientation: `-[CIContext render:toMTLTexture:...]` writes the top row of the rendered bounds to texture
    row 0 (Metal's origin is at the top left; Apple's MTKView samples render straight into drawable.texture and show
    the image upright). With that the preview and the Effects tiles are upright and mirrored like on a Mac (checked
    with a photo as camera source; an earlier Mac VM probe suggested the opposite, but the VM's Metal is paravirtual).
  - Effects (`CoreImagePixelFilters.m`, CPU): CIGaussianBlur, CIBloom, CIGloom, CIColorPosterize, CIVignette,
    CIDotScreen, CISourceOver/CIMultiplyCompositing, CIOverlayBlendMode, CIColorDodgeBlendMode, CIBlendWithMask,
    CITwirl/CIBump/CIPinch/CICircleSplashDistortion, CIKaleidoscope, CIAffineTile, CIMotionBlur, and in linear light
    as on macOS (measured on the Mac VM) CIColorControls, CIColorInvert, CITemperatureAndTint (matrix known only for
    the pair Thermal Camera passes). Effect chains read from Photo Booth's `PBEffect*::outputImage`. All colour and
    distortion effects of pages 2 and 3 render (table and screenshots in `docs/screenshots/photobooth/fx-*.png`);
    the face effects of page 1 find no face (Vision answers no faces) and show the plain picture. Color Pencil's
    motion blur works on one tile of the tiled pencil texture (a tiled plane stays periodic), not on the whole plane.
  - Black preview after choosing an effect (fixed 2026-12-13): the full-size preview sometimes showed black with the
    tile-size picture in its top-left corner. Not a lost callback: Photo Booth renders every frame of the grid's
    effects (preview-size images, at their extent, into each layer's drawable); the grid frame in flight when a tile
    is clicked drew the chosen effect's preview-size image into its now full-size drawable, and Reef's CPU effects
    ran at about 1 frame/s, so that frame stayed 1-3 s (on a Mac it lasts 1/30 s). A profile showed 17% of the time
    in CFStringCompare: the CPU filters compared the filter name for every pixel. Now the kind is decided once per
    image and the row loops run on the utility queue (`CoreImagePixelFilters.m`). Headless loop (each effect chosen 5
    times in a row, screenshot 3.5 s after the click): 6 black of 85 before, 0 of 90 after.
  - Face effects: `REEF_VISION_CENTRED_FACE=1` makes Vision report one face in the middle of every frame (a stub, no
    detection; off by default because a face that is not there does not look right on a landscape). With it all 8 run:
    Lovestruck hearts and Dizzy birds circle above the middle, the others are bumps/pinches at the invented eyes and
    mouth. It needed `-[CIImage imageByCompositingOverImage:]` (`CoreImageCompositing.m`), without which Lovestruck
    gave a nil image and Photo Booth stopped in `-[PBEffect cropToReference:]`.
    Survey 2026-12-12 (autumn photo camera): works: Sepia, Black and White, Plastic Camera, Comic Book, Color Pencil,
    Glow, Thermal Camera, X-Ray, Bulge (weak), Dent (weak), Twirl, Squeeze, Mirror, Light Tunnel, Fish Eye, Stretch,
    Normal; no visible effect (no face): Space Alien, Nose Twirl, Chipmunk, Lovestruck, Dizzy, Blockhead, Bug Out, Frog.
  - Effects grid: Photo Booth removes the grid and re-enables the Effects button only from the stop callback of an
    `_InvokerAnimation` (a CABasicAnimation without a key path used as a timer). Reef's Core Animation never ran such
    animations; `QuartzCore/Sources/QuartzCoreAnimationDelegate.m` calls their delegate after the duration. Now the
    Effects button opens the grid again (effects switch live) and no grid tile stays over the title bar. An animation
    replaced under its key or removed early tells its delegate finished:NO at once, as on macOS 26 (Mac VM probe).
    `REEF_CI_OFF=CIName,...` and `REEF_CI_LOG=1` help find which filter breaks an effect.
  - Demo: `tools/photobooth-demo.sh` (window frame preference 960x720 centred, Effects by title, Comic Book or
    `PB_EFFECT=bw|sepia|pencil|plastic`, Take Photo); `tools/virtual-camera.sh` shows `CAMERA_IMAGE` or colour bars.
  - Debug aids (AppKit wrapper): `REEF_DUMP_LAYER_TREE=secs`, `REEF_LOG_NOTIFICATION=name`,
    `REEF_DEBUG_WATCH_REMOVE=Class`, `REEF_LOG_EXCEPTIONS=1`; Photo Booth's own log: defaults `Log`, `Log Everything`.
    QuartzCore wrapper: `REEF_TRACE_METHODS="Class:selector,..."` logs calls (time, thread, receiver, first
    arguments) without stopping the process (the black-preview race never happened under gdb);
    `REEF_LOG_ANIMATIONS=1` logs animations, their runs and stops.
- Keynote, Pages, Numbers Creator Studio: welcome window; Keynote's Continue leads to "What's New in Keynote" (SwiftUI
  text renderer types added, `SwiftUI/Sources/SwiftUITextRenderer.swift`, exported through `ALIAS_RENAME`); its
  Continue then calls a NULL Swift closure from a dispatch block in TSApplication (not found yet; making missing weak
  functions stubs in the loader did not change it). About 100 more SwiftUI members the apps import are absent. Needed: StoreKit 2 members (`StoreKit/`, stand-in containers so members get StoreKit's names),
  the Dispatch serial queue overlay (`libswiftDispatch/`, `ReefDispatchExecutor/`), Accounts, colour content headroom,
  SwiftUI `Color(cgColor:)` and ~190 string constants (`*/Sources/KeynoteConstants.c`, from symvals).
- Missing *weak* imports are bound to NULL silently (no "stubbing" line): find them by comparing every image's
  `llvm-objdump --macho --dyld-info` binds with the root's exports.
- `mac-build.sh` applies `SLOT_ALIASES` to C-only wrappers too (re-export of a Reef symbol under Apple's name).

### Apps for artists (branch `artapps`)
Run with `tools/artapps-demo.sh ams|midi|dcm|colorsync|stickies|preview FILE` (`--stub-missing=zero`,
`REEF_IGNORE_UNRECOGNIZED=1`; screenshots in `docs/screenshots/artapps/`):
- Audio MIDI Setup: Audio Devices window lists the ALSA devices through Reef's CoreAudio (format, channels, master
  stream). Needed libc++abi's typed `operator new/delete(..., std::__type_descriptor_t)` and `malloc_type_*` in the
  libSystem wrapper (`libSystemTypedAlloc.c`; the weak-definition lookup finds them in any image) and the
  AudioVideoBridging / AVRouting classes (`AVBCentralManager` is the superclass of the app's VAVBManager). MIDI Studio
  (Window > Show MIDI Studio) opens with its toolbar only: the private CoreMIDI `MIDIConfig*`,
  `MIDIGetNumberOfExternalDevices`, `MIDISetupAddExternalDevice`... are missing.
- Digital Color Meter: window opens; the sample is black (`CGSCurrentInputPointerPosition` and screen capture missing).
- ColorSync Utility: window opens; toolbar shows "CFBundleName" (its utility plug-ins are not loaded), empty body.
- Stickies: note window with its text.
- Preview: QuickLook keys, AnnotationKit (new, classes only), ImageKit `IKImageView2` (draws the image fitted),
  ImageIO / PDFKit / CoreImage / QuartzCore constants, AppIntents `FileEntityIdentifier`; it then stops on an
  assertion: the view of its PVSegmentedToolbarItem is not the PVMultiActionSegmentedControl it set.
- Font Book: aborts on a missing SwiftUI opaque type (`Scene.onChange(of:initial:_:)`). Grapher: `gluPerspective`.
- Install the wrappers into the Reef root after `build.sh`: ImageKit also at
  `System/Library/Frameworks/ImageKit.framework` (Quartz.reef-orig re-exports that path, not the one under Quartz).

### Keynote, Pages, Numbers Creator Studio (branch `keynote`)
Keynote now gets past What's New to "Choose a Theme"; Pages and Numbers reach "Choose a Template" (screenshots in
`docs/screenshots/keynote/`). Create makes the document, then reading the theme fails: Keynote shows "“Untitled”
can't be opened right now" (an NSCocoaErrorDomain 256 with `TSUIOErrorType = 1`, then TSPersistence error 7); Pages
crashes in TSPersistence calling a bad function pointer (0x91) while reading its template. Theme thumbnails are blank.
What each step needed (all checked on the macOS 26.7 VM):
- The "NULL closure" after What's New was not a closure: Reef's crash report follows the rbp chain and named a
  dispatch thunk; the core's real return address was a call through the GOT slot of ImagePlayground's
  `ImagePlaygroundViewController` metadata accessor (whole framework absent, weak import bound to NULL). New
  `ImagePlayground/` (isAvailable false, as on a Mac without Apple Intelligence).
- `CoreText/Sources/CoreTextFontCollection.m`: an NSFontCollection is accepted where a CTFontCollectionRef is expected
  (toll-free bridged on macOS). `CoreTextMatchProgress.c`: the match progress handler gets dictionaries, never NULL.
- `AppKit/Sources/AppKitNibBundleFallback.m`: NSNib looks in the main bundle when the nib is not in the given one.
  `AppKitViewRemoval.m`: a view stays alive while it is removed from its superview. `AppKitDocumentFileAccess.m`:
  NSDocument `continueFileAccessUsingBlock:` / `_discontinueFileAccessUsingBlock:` run the block.
- `libSystem/Sources/libSystemSort.c`: mergesort, mergesort_b.
- `Combine/`: PrefixUntilOutput, `subscribe(_: Subject)`, CompactMap.map, and Timeout delivering the subscription,
  values and completion on its scheduler (else a main-actor closure in TSUtility ran off the main thread).
- `AppIntents/`: FileEntity, FileEntityIdentifier; the static witness table apps bind (`...AAWP`) is filled from the
  runtime's at load (`AppIntentsWitnessTables.c`).
- `Foundation/Sources/DispatchDataEmpty.c`: releasing `dispatch_data_empty` no longer frees it (libdispatch's I/O does
  it at the end of every read; reproduced with a plain `dispatch_io_read` program).
- Tips: whole frameworks can be absent too (ImagePlayground, ClassKit, PencilKit, SharedWithYou, _PhotosUI_SwiftUI,
  libarchive...): list `--dylibs-used` paths missing from the root. A Swift support module must not bind members the
  Reef original lacks (AnySubscriber internals were NULL): compare its binds with the original's exports. Offsets
  in `gdb info proc mappings` are file offsets in the fat file; subtract the slice's offset before disassembling.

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
  The popups have no grab, and `src/appkit-host` gives popups without a grab no flip or slide: KWin flipped the scene
  overlay above the scene editor (over the title bar), sway did not (docs/screenshots/kwin).
- Test aids added: arrow keys and Tab in `REEF_KEYS`; `REEF_COLORWELL="secs:N:#rrggbb"` (Nth visible colour well, binding
  and action); `REEF_FOCUS="secs:Class"`; `REEF_SAVE_PANEL="path|path"` (answers save/open panels in turn without
  showing them); `REEF_OPEN_URL_LOG=file` (logs URLs instead of opening them); `REEF_LOG_CHILD_WINDOWS=1`.
Notes: Hype reopens stderr on `~/Library/Logs/HypeLog.txt` (the folder must exist), so the aids' output is there. Under
a software compositor (sway with the pixman renderer) web views show tiled GPU buffers read as linear (rows repeated);
with a GPU renderer they draw right. Not working yet: File > Save ("The document could not be saved.", nothing is
written), editing text and Edit Element's Inner HTML (both hang), the toolbar items and the timecode text are not drawn.
