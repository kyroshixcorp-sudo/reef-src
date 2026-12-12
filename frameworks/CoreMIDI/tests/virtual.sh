#!/bin/sh
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
# usage: virtual.sh REEF PROBE   (PROBE = virtual.c built on the Mac): its output on Reef against the output recorded on macOS 26
here=$(cd "$(dirname "$0")" && pwd)
"$1" "$2" 2>&1 | sed 's/ref [0-9]*/ref N/; s/uniqueID -> 0 -\?[0-9]*/uniqueID -> 0 ID/' | diff "$here/virtual.expected" - && echo "CoreMIDI virtual endpoints: same as macOS"
