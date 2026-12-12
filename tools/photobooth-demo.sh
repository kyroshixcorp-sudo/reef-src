#!/bin/sh
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
# Photo Booth demo on Reef: virtual camera, Effects grid, effects one after another (PB_EFFECTS, default Comic Book),
# Take Photo.
# usage: photobooth-demo.sh "/path/Photo Booth.app" [reef]   (a Wayland session in WAYLAND_DISPLAY; sudo for the camera)
#   PB_PREFIX=~/.local/share/reef-pb2/prefix uses that prefix's bin/reef instead of the reef argument.
#   PB_EFFECTS="comic thermal xray" chooses each in turn, about 7 s apart (the Effects button opens the grid again);
#   names: sepia bw plastic comic pencil glow thermal xray. PB_EFFECT (one name) still works.
# The photos land in ~/Pictures/Photo Booth Library/Pictures.
# Window size: Photo Booth restores its window from the "NSWindow Frame Main Window" preference (AppKit frame
# autosave, the same string `defaults write com.apple.PhotoBooth` would set on macOS). The demo sets it to 960x720
# centred on the screen, so the window has the same size on every compositor and the clicks below hit their targets.
# Clicks are in window base coordinates of that 960x720 window (origin at the bottom left of the frame): the right
# page arrow of the Effects grid (551,31), then a tile of the second page: columns x 160, 480, 800, rows y 591
# (Sepia, Black and White, Plastic Camera), 379 (Comic Book, Normal, Color Pencil), 167 (Glow, Thermal Camera, X-Ray).
# The grid opens again on the page of the effect in use, so later effects need no page change.
# The Effects toggle button is pressed by its title, so it does not depend on the size. Take Photo also repaints the
# window, which removes the Effects tile left over the title bar by the page change (known bug).
APP=${1:?Photo Booth.app}; REEF=${2:-reef}
[ -n "$PB_PREFIX" ] && REEF=$PB_PREFIX/bin/reef
W=${PB_WIDTH:-960}; H=${PB_HEIGHT:-720}
tile() {
    case "$1" in
    sepia) echo 160,591 ;; bw) echo 480,591 ;; plastic) echo 800,591 ;; pencil) echo 800,379 ;;
    glow) echo 160,167 ;; thermal) echo 480,167 ;; xray) echo 800,167 ;; *) echo 160,379 ;;
    esac
}
# Effects at 10 s, page arrow at 13 s, the first tile at 16 s; each further effect: Effects again 7 s later, its tile
# 3 s after that. Take Photo 5 s after the last tile.
PRESS="10:Effects"; CLICKS="13:551,31"; T=16; FIRST=1
for e in ${PB_EFFECTS:-${PB_EFFECT:-comic}}; do
    if [ -z "$FIRST" ]; then T=$((T + 7)); PRESS="$PRESS;$T:Effects"; T=$((T + 3)); fi
    CLICKS="$CLICKS;$T:$(tile "$e")"; FIRST=
done
"$(dirname "$0")/virtual-camera.sh" start
# Screen size: the first output's current mode (KWin: kscreen-doctor; else 1920x1080).
SCREEN=$(kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -o '[0-9]*x[0-9]*@[0-9.]*\*' | head -1 | cut -d@ -f1)
SW=${SCREEN%x*}; SH=${SCREEN#*x}; [ -n "$SW" ] && [ -n "$SH" ] || { SW=1920; SH=1080; }
python3 - "$HOME/Library/Preferences/com.apple.PhotoBooth.plist" "$W" "$H" "$SW" "$SH" <<'E'
import os, plistlib, sys
path, w, h, sw, sh = sys.argv[1], *map(int, sys.argv[2:])
d = {}
if os.path.exists(path):
    with open(path, 'rb') as f: d = plistlib.load(f)
d['NSWindow Frame Main Window'] = '%d %d %d %d 0 0 %d %d ' % ((sw - w) // 2, (sh - h) // 2, w, h, sw, sh)
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, 'wb') as f: plistlib.dump(d, f, fmt=plistlib.FMT_BINARY)
E
REEF_IGNORE_UNRECOGNIZED=1 \
REEF_PRESS="$PRESS" \
REEF_WCLICK="$CLICKS" \
REEF_MENU="$((T + 5)):File>Take Photo" \
    exec "$REEF" --stub-missing "$APP/Contents/MacOS/Photo Booth"
