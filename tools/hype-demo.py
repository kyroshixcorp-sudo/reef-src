#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
"""Builds a small Tumult Hype 4 animation through Reef, driven by the AppKit wrapper's test aids, then exports the
document as HTML5 (OUT/hype-demo.html + hype-demo.hyperesources).

usage: hype-demo.py [--prefix DIR] [--app Hype4.app] [--out DIR] [--headless XDG_RUNTIME_DIR] [--speed 1.0] [--open]

--prefix   Reef root with the frameworks of this repository installed (bin/reef inside); default ~/.local/share/reef-hype/prefix
--headless run on a compositor of that runtime folder (wayland-1), for example a headless sway; default: the current display
--open     open the exported page in Firefox afterwards (own profile, so it never joins a running Firefox)
--keep     leave Hype open after the export (otherwise it is asked to quit)
The trial must be active (Hype > Start Free Trial) and the Welcome panel is closed by the script.
"""
import argparse
import os
import subprocess
import sys

parser = argparse.ArgumentParser()
parser.add_argument("--prefix", default=os.path.expanduser("~/.local/share/reef-hype/prefix"))
parser.add_argument("--app", default=os.path.expanduser("~/Applications/Hype4.app"))
parser.add_argument("--out", default=os.path.expanduser("~/hype-demo"))
parser.add_argument("--headless")
parser.add_argument("--speed", type=float, default=1.0, help="multiplies every delay (slower machines: 1.5)")
parser.add_argument("--open", action="store_true")
parser.add_argument("--keep", action="store_true", help="leave Hype running after the export")
args = parser.parse_args()

menus, keys, presses, wells, focus = [], [], [], [], []
t = 20.0   # seconds after launch: the untitled document is open by then


def at(delta):
    global t
    t += delta
    return round(t * args.speed, 2)


def menu(path, delta=1.0):
    menus.append(f"{at(delta)}:{path}")


def key(spec, delta=0.12):
    keys.append(f"{at(delta)}:{spec}")


def color(well, hex_color, delta=0.8):
    """Well 0 of the Element inspector is the fill colour, well 1 the border colour."""
    wells.append(f"{at(delta)}:{well}:{hex_color}")


def move(direction, steps):
    for _ in range(steps):
        key(f"shift+{direction}")   # 10 points per press


def animate(insert, seconds, moves, start_color, end_color):
    """Inserts an element at the start of the timeline in start_color; records its moves and its change to end_color
    at `seconds`."""
    menu("Animation>Jump to Start", 1.0)
    menu(f"Insert>{insert}", 1.0)
    color(0, start_color)
    color(1, start_color)
    menu("Animation>Record Animation", 1.0)
    for _ in range(seconds):
        menu("Animation>Forward 1s", 0.6)
    for direction, steps in moves:
        move(direction, steps)
    color(0, end_color)
    color(1, end_color)
    menu("Animation>Record Animation", 1.0)


presses = ["4:Don’t Reopen", "5:Never Sign Up", "5:Sign Up Later", "6:Continue Trial", "8:Close"]
menu("View>Element Inspector", 0.5)
animate("Rounded Rectangle", 2, [("Left", 22), ("Up", 10)], "#ff5e5b", "#ffd23f")
animate("Ellipse", 2, [("Right", 22), ("Up", 10)], "#00b8a9", "#3a86ff")
animate("Rectangle", 3, [("Down", 13)], "#7b2ff7", "#ff006e")
animate("Polygon", 3, [("Left", 20), ("Down", 12)], "#ffd23f", "#00b8a9")
animate("Ellipse", 3, [("Right", 20), ("Down", 12)], "#3a86ff", "#7b2ff7")
menu("Animation>Jump to Start", 1.0)
menu("View>Scene Inspector", 1.0)
color(0, "#14142b")   # the scene's background colour (set last: afterwards the arrow keys no longer move elements)

os.makedirs(args.out, exist_ok=True)
export = os.path.join(args.out, "hype-demo.html")
# File > Save As answers "The document could not be saved." under Reef (not solved yet): only the export is made.
menu("File>Export as HTML5>Folder…", 1.5)
end = at(15.0)

env = dict(os.environ)
env.update({
    "REEF_PRESS": ";".join(presses),
    "REEF_MENU": ";".join(menus),
    "REEF_KEYS": ";".join(keys),
    "REEF_COLORWELL": ";".join(wells),
    "REEF_FOCUS": ";".join(focus),
    "REEF_SAVE_PANEL": export,
})
if args.headless:
    env.pop("DISPLAY", None)
    env.update({"XDG_RUNTIME_DIR": args.headless, "WAYLAND_DISPLAY": "wayland-1"})
reef = os.path.join(args.prefix, "bin", "reef")
print(f"hype-demo: building the animation, about {int(end)} s", file=sys.stderr)
import signal
import time
if os.path.exists(export):
    os.remove(export)
app = subprocess.Popen([reef, "--stub-missing", args.app], env=env)
deadline = time.time() + end + 10
while time.time() < deadline and app.poll() is None and not os.path.exists(export):
    time.sleep(1)
time.sleep(5)   # the export's resources are written after the page
if not args.keep and app.poll() is None:
    app.send_signal(signal.SIGINT)
    try:
        app.wait(10)
    except subprocess.TimeoutExpired:
        app.kill()
ok = os.path.exists(export)
print(f"hype-demo: export {export} {'written' if ok else 'MISSING'}", file=sys.stderr)
if ok and args.open:
    profile = os.path.join(args.out, ".firefox-profile")
    os.makedirs(profile, exist_ok=True)
    with open(os.path.join(profile, "user.js"), "w") as f:
        for name, value in [("browser.aboutwelcome.enabled", "false"), ("browser.preonboarding.enabled", "false"),
                            ("termsofuse.bypassNotification", "true"), ("termsofuse.acceptedVersion", "999"),
                            ("datareporting.policy.dataSubmissionPolicyBypassNotification", "true"),
                            ("browser.startup.homepage_override.mstone", '"ignore"'), ("browser.shell.checkDefaultBrowser", "false")]:
            f.write(f'user_pref("{name}", {value});\n')
    subprocess.Popen(["firefox", "--no-remote", "--new-instance", "--profile", profile, "file://" + export], env=env)
sys.exit(0 if ok else 1)
