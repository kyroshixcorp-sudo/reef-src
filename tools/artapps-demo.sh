#!/bin/sh
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
# Run one of Apple's small apps for artists on Reef (wrappers of branch artapps installed in a Reef root).
# usage: artapps-demo.sh ams|midi|dcm|colorsync|stickies|preview [FILE]
# REEF: the reef to use (default the private copy ~/.local/share/reef-art/prefix/bin/reef);
# APPS: the folder with the .app bundles taken from the Mac.
REEF=${REEF:-$HOME/.local/share/reef-art/prefix/bin/reef}
APPS=${APPS:-$HOME/Desktop/cutefish-reef/apps-apple}
export REEF_IGNORE_UNRECOGNIZED=1
run() { exec "$REEF" --stub-missing=zero "$APPS/$1.app/Contents/MacOS/$1"; }
case "$1" in
ams) run "Audio MIDI Setup" ;;
midi) REEF_MENU="4:Window>Show MIDI Studio" run "Audio MIDI Setup" ;;
dcm) run "Digital Color Meter" ;;
colorsync) run "ColorSync Utility" ;;
stickies) run Stickies ;;
preview) exec "$REEF" --stub-missing=zero "$APPS/Preview.app/Contents/MacOS/Preview" "$2" ;;
*) echo "usage: $0 ams|midi|dcm|colorsync|stickies|preview [FILE]"; exit 2 ;;
esac
