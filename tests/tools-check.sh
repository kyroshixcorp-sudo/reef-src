#!/bin/sh
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
# Checks of the demo tools (no Mac, no display needed): shell syntax, Python syntax, the launcher's bundle reader,
# and a guard against Apple files in the tree.
set -e
cd "$(dirname "$0")/.."
fail=0
for f in tools/*.sh frameworks/*.sh; do [ -f "$f" ] && { sh -n "$f" || { echo "shell syntax: $f"; fail=1; }; }; done
for f in tools/launcher/*.py tools/hype-demo.py tools/*.py; do [ -f "$f" ] && { python3 -m py_compile "$f" || { echo "python syntax: $f"; fail=1; }; }; done
# the launcher reads Info.plist of a bundle made on the spot (no Apple file needed)
tmp=$(mktemp -d); mkdir -p "$tmp/Demo.app/Contents"
python3 - "$tmp/Demo.app/Contents/Info.plist" <<'PY'
import plistlib, sys
plistlib.dump({"CFBundleName": "Demo", "CFBundleShortVersionString": "1.2"}, open(sys.argv[1], "wb"))
PY
python3 - "$tmp/Demo.app" <<'PY' || fail=1
import importlib.util, sys
try:
    import gi
    gi.require_version("Gtk", "4.0"); gi.require_version("Adw", "1")
except Exception as e:
    print("GTK 4 / libadwaita not available: bundle reader test skipped"); sys.exit(0)
spec = importlib.util.spec_from_file_location("launcher", "tools/launcher/reef-launcher.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
info = m.app_info(sys.argv[1])
assert info and info["name"] == "Demo" and info["version"] == "1.2", info
assert m.app_info("/tmp") is None
print("launcher bundle reader ok")
PY
rm -rf "$tmp"
# Apple files never in the tree (upstream/ and macho/ hold other people's open source and our rebuilt code)
bad=$(git ls-files | grep -v '^upstream/' | grep -E '\.app/Contents/|\.icns$|Assets\.car$|\.dylib$' || true)
[ -n "$bad" ] && { echo "Apple-looking files in the tree:"; echo "$bad"; fail=1; }
[ $fail = 0 ] && echo "tools check ok"
exit $fail
