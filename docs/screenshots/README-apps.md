# Apple's own apps on Reef (hackathon 2026-12-12): screenshots

Taken on a private headless sway (gles2 renderer), with `reef --stub-missing` and the wrappers of branch `apps`
installed into a private Reef root. `fail-` marks a failure that was fixed (or is still open) later.

## QuickTime Player (10.5, macOS 26)
- fail-qt-01-no-window-at-launch.png: started without a file: no window (the launch Open panel is not drawn by Reef)
- qt-02-movie-window-loading.png: started with `test.mp4` on the command line: the movie window opens and stays
  "Loading..." (the installed media wrappers were older than the sources)
- qt-03-mp4-playing.png: H.264/AAC mp4 playing (rebuilt AVFoundation, AVKit, PhotosFormats...), 440 Hz tone heard
  on the PulseAudio null sink
- qt-04-mov-playing.png: the same clip as a QuickTime .mov

## Photo Booth (macOS 26)
- pb-01-main-window-no-camera.png: main window with the shutter, photo/video switch and Effects button (no camera on
  the test machine: black preview, Effects disabled). Needed ImageKit, OpenCL, IOPlatformPluginFamily,
  DisplayServices, login, CPAnalytics and imports of AppKit, CoreGraphics, CoreVideo, VideoToolbox, Quartz, libSystem.

## Keynote Creator Studio (macOS 26)
- kn-01-welcome-to-keynote.png: first start, "Creator Studio / Welcome to Keynote" with the analytics notice and
  Continue (with `reef --stub-missing=zero`). Needed StoreKit 2 members, the Dispatch serial queue overlay, Accounts,
  content headroom colours and about 190 string constants.

## Pages and Numbers Creator Studio (macOS 26)
- pages-01-welcome-to-pages.png, numbers-01-welcome-to-numbers.png: their welcome windows, with the same fixes as
  Keynote; Numbers also needed SwiftUI's Color(cgColor:).
- kn-02-whats-new.png: after Continue, "What's New in Keynote" (needed SwiftUI's text renderer types).
