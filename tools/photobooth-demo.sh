#!/bin/sh
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
# Photo Booth demo on Reef: virtual camera, Effects grid, Black and White, Take Photo.
# usage: photobooth-demo.sh "/path/Photo Booth.app" [reef]   (a Wayland session in WAYLAND_DISPLAY; sudo for the camera)
# The photo lands in ~/Pictures/Photo Booth Library/Pictures. Window clicks are in window base coordinates
# (720x540 window: the right page arrow, then the top middle tile of the second Effects page).
APP=${1:?Photo Booth.app}; REEF=${2:-reef}
"$(dirname "$0")/virtual-camera.sh" start
REEF_IGNORE_UNRECOGNIZED=1 REEF_MENU="12:View>Show Effects;26:File>Take Photo" REEF_WCLICK="16:431,31;21:360,460" \
    exec "$REEF" --stub-missing "$APP/Contents/MacOS/Photo Booth"
