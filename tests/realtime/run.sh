#!/bin/sh
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
# A time-constraint thread that never blocks must be demoted, not kill the program (needs RealtimeKit on the system bus).
# usage: run.sh REEF   (REEF is an installed bin/reef: its ../lib/cutefish-reef has libSystem)
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$(dirname "$1")/../lib/cutefish-reef" && pwd)
work=$(mktemp -d)
clang --target=x86_64-apple-macos12 -O1 -fno-stack-protector -w -c "$here/spin.c" -o "$work/spin.o"
$(command -v ld64.lld || command -v ld64.lld-19 || command -v ld64.lld-18) -arch x86_64 -platform_version macos 12.0 12.0 \
  -syslibroot "$root" -o "$work/spin" "$work/spin.o" "$root/usr/lib/libSystem.B.dylib" 2>/dev/null
timeout 20 "$1" "$work/spin" > "$work/out" 2>&1 || true
cat "$work/out"
status=0
grep -q "still running" "$work/out" || { echo "FAIL: the program was killed"; status=1; }
rm -rf "$work"
exit $status
