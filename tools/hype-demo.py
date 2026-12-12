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


def key(spec, delta=0.08):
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


sliders = []
now = 0   # the playhead, in whole seconds


def opacity(value, delta=0.6):
    """Slider 1 of the window with the Element inspector is the element's opacity (slider 0 is the timeline zoom)."""
    sliders.append(f"{at(delta)}:1:{value}")


def start():
    global now
    menu("Animation>Jump to Start", 0.8)
    now = 0


def seek(second):
    global now
    while now < second:
        menu("Animation>Forward 1s", 0.45)
        now += 1


def record():
    menu("Animation>Record Animation", 0.8)


def moves(*pairs):
    for direction, steps in pairs:
        move(direction, steps)


presses = ["4:Don’t Reopen", "5:Never Sign Up", "5:Sign Up Later", "6:Continue Trial", "8:Close"]
menu("View>Element Inspector", 0.5)

# 1. The title flies in from above the scene and fades in (0-2 s).
start()
menu("Insert>Image…", 1.0)
moves(("Up", 25))                  # above the scene
record()
opacity(0)
seek(2)
moves(("Down", 12))
opacity(1)
record()

# 2. Four shapes come in from the sides into a row (arriving at 3-6 s), rise and change colour (9-12 s), dim and come
#    back with their last colours (14-17 s).
shapes = [
    ("Rounded Rectangle", [("Left", 40)], [("Right", 19), ("Down", 8)], "#ff5e5b", "#ffd23f", "#ff006e", 3),
    ("Ellipse", [("Down", 30)], [("Up", 22), ("Left", 8)], "#00b8a9", "#3a86ff", "#00f5d4", 4),
    ("Polygon", [("Down", 30)], [("Up", 22), ("Right", 8)], "#ffd23f", "#ff5e5b", "#fee440", 5),
    ("Rectangle", [("Right", 40)], [("Left", 19), ("Down", 8)], "#7b2ff7", "#ff006e", "#9b5de5", 6),
]
for i, (kind, away, arrive, first, second, third, arrival) in enumerate(shapes):
    start()
    menu(f"Insert>{kind}", 1.0)
    color(0, first)
    color(1, first)
    moves(*away)
    record()
    seek(arrival)
    moves(*arrive)
    seek(9 + i)
    moves(("Up", 9 if i % 2 == 0 else 4))
    color(0, second)
    color(1, second)
    seek(14 + i)
    opacity(0.35)
    seek(17)
    moves(("Down", 9 if i % 2 == 0 else 4))
    opacity(1)
    color(0, third)
    color(1, third)
    record()

# 3. A small ball bounces from side to side the whole time (2 s a way), changing colour on every turn.
start()
menu("Insert>Ellipse", 1.0)
color(0, "#f15bb5")
color(1, "#f15bb5")
moves(("Down", 15), ("Left", 15))
record()
palette = ["#00bbf9", "#fee440", "#00f5d4", "#f15bb5"]
for turn in range(10):
    seek(2 * (turn + 1))
    moves(("Right" if turn % 2 == 0 else "Left", 30))
    color(0, palette[turn % 4], 0.3)
    color(1, palette[turn % 4], 0.3)
record()
start()
menu("View>Scene Inspector", 1.0)
color(0, "#14142b")   # the scene's background colour (set last: afterwards the arrow keys no longer move elements)

os.makedirs(args.out, exist_ok=True)
export = os.path.join(args.out, "hype-demo.html")
# The title is an image (typing into a text element hangs under Reef yet): white text on a transparent background.
title = os.path.join(args.out, "title.png")
if not os.path.exists(title):
    from PIL import Image, ImageDraw, ImageFont
    font = subprocess.run(["fc-match", "-f", "%{file}", "Noto Sans:bold"], capture_output=True, text=True).stdout
    image = Image.new("RGBA", (520, 90), (0, 0, 0, 0))
    ImageDraw.Draw(image).text((260, 45), "Hype on Linux", font=ImageFont.truetype(font, 54), fill="white", anchor="mm")
    image.save(title)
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
    "REEF_SAVE_PANEL": f"{title}|{export}",
    "REEF_SLIDER": ";".join(sliders),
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
