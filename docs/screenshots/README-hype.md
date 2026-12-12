# Tumult Hype 4 on reef: screenshots (headless sway, grim)

- `hype/01-welcome.png`: first start, "Welcome to Hype" (installed reef only)
- `hype/02-reopen-alert.png`: "reopen windows?" alert, with the framework wrappers
- `hype/03-unlock-window.png`: Unlock Tumult Hype (a WebView page)
- `hype/fail-04-unlock-webview-garbled.png`: the same page later: a tiled GPU buffer read as linear
- `hype/05-start-trial-alert.png`: Free Viewer, File > New: "Start Free Trial" alert
- `hype/06-trial-activated.png`: "Your trial has activated."
- `hype/07-documents-and-welcome-panel.png`: two untitled documents and the Welcome panel (tiled by sway)
- `hype/fail-08-scene-webview-garbled.png`: document window, scene editor garbled
- `hype/09-scene-garble-fixed-render-device.png`: web process without a GPU device: no garble
- `hype/fail-10-scene-black-overlaps-timeline.png`: floating window; the scene draws black and over the timeline
- `hype/fail-11-overlay-popup-placed-scene-black.png`: overlay child window placed over the scene; scene still black
- `hype/12-scene-editor-dom-bridge.png`: scene editor with the DOM bridge: grey surroundings, white 600x400 scene, rulers
- `hype/13-shapes-inserted.png`: Insert > Ellipse and Insert > Rectangle: elements, handles, timeline rows
- `hype/14-animation-recorded.png`: Record Animation, playhead to 2 s, ellipse moved with arrow keys: keyframes and motion path
- `hype/15-preview-in-firefox-headless.png`: Preview in Browser: the page served by Hype's preview server, rendered by Firefox (headless)
- `hype/16-element-inspector-fill-color.png`: Element inspector, fill colour set through the colour well (REEF_COLORWELL)
- `hype/17-exported-animation-firefox.png`: the animation of tools/hype-demo.py, exported as HTML5, playing in Firefox
- `hype/18-final-animation-start.png`, `hype/19-final-animation-end.png`: tools/hype-demo.py's export in Firefox, near the start and at the end
- `hype/20-final-animation.webm`, `hype/20-final-animation.gif`: the 20 s animation of tools/hype-demo.py (title, four
  shapes with easing, colour and opacity changes, a bouncing ball) exported by Hype under Reef, playing in Firefox
- `hype/21-final-animation-frame.png`: one frame of it
- `hype/hype-demo-timelapse-first-version.mp4`: timelapse of a headless run of the first, shorter version of the script
  (Hype's window being driven, then the export in Firefox)
- `kwin/hype-kwin-before.png`, `kwin/hype-kwin-after.png`: Hype on KDE Plasma 6 / KWin before and after commit c2b2128
  (the overlay popup flipped above its anchor, then in place); `kwin/hype-sway-after.png`: the same build on headless sway.
- `kwin/pb-kwin-stray-tile.png`: Photo Booth on KWin after choosing an effect on the second Effects page: a camera tile of
  the grid stays at the window's top left over the title (not fixed).
