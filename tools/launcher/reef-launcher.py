#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
"""Reef Launcher: drop a Mac .app on the window and it runs through `reef`.

usage: reef-launcher.py [APP.app ...]       (apps given on the command line are launched at once)
environment:
  REEF_LAUNCHER_REEF   the reef program to run (default: reef); for tests
  REEF_LAUNCHER_STATE  folder for the list of recent apps (default: ~/.config/reef-launcher)
Needs GTK 4, libadwaita and pycairo (python3-gi, gir1.2-adw-1, python3-gi-cairo)."""
import json, math, os, plistlib, signal, struct, sys, time

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
gi.require_version("GdkPixbuf", "2.0")
gi.require_foreign("cairo")
import cairo
from gi.repository import Adw, Gdk, GdkPixbuf, Gio, GLib, Gtk

REEF = os.environ.get("REEF_LAUNCHER_REEF", "reef")
STATE = os.environ.get("REEF_LAUNCHER_STATE", os.path.expanduser("~/.config/reef-launcher"))
RECENT_FILE = os.path.join(STATE, "recent.json")

ACCENT = (0.35, 0.62, 1.0)
DANGER = (1.0, 0.42, 0.42)
OK = (0.42, 0.86, 0.62)

CSS = b"""
window.launcher {
  background-color: #0d0d0f;
  background-image: radial-gradient(ellipse 120% 55% at 50% -8%, rgba(120,150,255,0.16), rgba(0,0,0,0) 70%);
  color: #f4f4f6;
  font-family: "Inter", "SF Pro Text", "Noto Sans", sans-serif;
}
.wordmark { font-size: 12px; font-weight: 600; letter-spacing: 3px; color: rgba(255,255,255,0.42); }
.name { font-size: 19px; font-weight: 600; letter-spacing: -0.2px; }
.sub { font-size: 12.5px; color: rgba(255,255,255,0.50); }
.sub.err { color: rgba(255,130,130,0.85); }
.log { font-family: "JetBrains Mono", "Noto Sans Mono", monospace; font-size: 10.5px; color: rgba(255,255,255,0.28); }
.rule { background: rgba(255,255,255,0.07); min-height: 1px; }
.caption { font-size: 11px; font-weight: 600; letter-spacing: 1.6px; color: rgba(255,255,255,0.36); }
.field { font-size: 12.5px; color: rgba(255,255,255,0.72); }
button.icon { background: transparent; border: none; box-shadow: none; color: rgba(255,255,255,0.35); border-radius: 8px;
  min-width: 26px; min-height: 26px; padding: 0; transition: all 140ms ease; }
button.icon:hover { background: rgba(255,255,255,0.08); color: rgba(255,255,255,0.85); }
button.pill { background: rgba(255,255,255,0.08); border: 1px solid rgba(255,255,255,0.08); color: rgba(255,255,255,0.88);
  border-radius: 999px; padding: 5px 18px; font-size: 12px; font-weight: 500; box-shadow: none; transition: all 140ms ease; }
button.pill:hover { background: rgba(255,255,255,0.15); }
button.tile { background: transparent; border: none; box-shadow: none; border-radius: 14px; padding: 8px 8px 6px 8px;
  transition: all 160ms ease; min-width: 64px; }
button.tile:hover { background: rgba(255,255,255,0.07); }
.tilename { font-size: 10.5px; color: rgba(255,255,255,0.55); }
switch { background: rgba(255,255,255,0.14); border: none; box-shadow: none; min-height: 22px; }
switch:checked { background: #5a9eff; }
switch slider { background: #fff; box-shadow: 0 1px 3px rgba(0,0,0,0.4); }
tooltip { background: #202024; color: #eee; border-radius: 8px; }
"""


def load_recent():
    try:
        with open(RECENT_FILE) as f:
            return [p for p in json.load(f) if os.path.isdir(p)]
    except Exception:
        return []


def save_recent(paths):
    os.makedirs(STATE, exist_ok=True)
    with open(RECENT_FILE, "w") as f:
        json.dump(paths[:8], f)


def icns_pixbuf(path):
    """The biggest PNG inside an .icns file (gdk-pixbuf's own ICNS loader cannot read the PNG based ones)."""
    with open(path, "rb") as f:
        data = f.read()
    best, size, i = None, 0, 8
    while i + 8 <= len(data):
        n = struct.unpack(">I", data[i + 4:i + 8])[0]
        if n < 8:
            break
        chunk = data[i + 8:i + n]
        if chunk[:4] == b"\x89PNG" and len(chunk) > size:
            best, size = chunk, len(chunk)
        i += n
    if best is None:
        return GdkPixbuf.Pixbuf.new_from_file_at_size(path, 512, 512)
    loader = GdkPixbuf.PixbufLoader()
    loader.write(best); loader.close()
    return loader.get_pixbuf()


def app_info(path):
    """Name, version and icon of a .app bundle (None if the folder is not one)."""
    path = path.rstrip("/")
    plist = os.path.join(path, "Contents", "Info.plist")
    if not path.endswith(".app") or not os.path.isfile(plist):
        return None
    try:
        with open(plist, "rb") as f:
            d = plistlib.load(f)
    except Exception:
        d = {}
    name = d.get("CFBundleDisplayName") or d.get("CFBundleName") or os.path.basename(path)[:-4]
    icon = d.get("CFBundleIconFile") or ""
    if icon and not icon.endswith(".icns"):
        icon += ".icns"
    pix = None
    for candidate in (icon, "AppIcon.icns"):
        p = os.path.join(path, "Contents", "Resources", candidate)
        if candidate and os.path.isfile(p):
            try:
                pix = icns_pixbuf(p)
                break
            except Exception:
                pass
    return {"name": name, "version": d.get("CFBundleShortVersionString", ""), "path": path, "pixbuf": pix}


def rounded(cr, x, y, w, h, r):
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def ease(cur, target, dt, speed=9.0):
    return cur + (target - cur) * min(1.0, dt * speed)


class Stage(Gtk.DrawingArea):
    """The drop area: a quiet placeholder that wakes up when a file comes over, then the app's icon with an orbit
    while it starts."""

    def __init__(self):
        super().__init__(content_width=300, content_height=250, hexpand=True)
        self.set_draw_func(self.draw)
        self.hot = 0.0; self.hot_to = 0.0
        self.mode = "idle"            # idle | busy | bad
        self.mode_t = 0.0             # 0..1 blend of the mode ring
        self.pix = None
        self.pix_t = 0.0              # icon fade in
        self.angle = 0.0
        self.last = None
        self.add_tick_callback(self.tick)

    def tick(self, _w, clock):
        now = clock.get_frame_time() / 1e6
        dt = 0.016 if self.last is None else min(0.1, now - self.last)
        self.last = now
        self.hot = ease(self.hot, self.hot_to, dt)
        self.mode_t = ease(self.mode_t, 0.0 if self.mode == "idle" else 1.0, dt, 6)
        self.pix_t = ease(self.pix_t, 1.0 if self.pix is not None else 0.0, dt, 7)
        if self.mode == "busy":
            self.angle = (self.angle + dt * 2.3) % (2 * math.pi)
        self.queue_draw()
        return GLib.SOURCE_CONTINUE

    def draw(self, _a, cr, w, h):
        cx, cy = w / 2, h / 2 - 2
        size = 124 * (1 + 0.05 * self.hot)
        x, y = cx - size / 2, cy - size / 2
        radius = size * 0.225
        col = {"busy": ACCENT, "bad": DANGER}.get(self.mode, ACCENT)

        # soft light behind the icon
        glow = 0.10 + 0.30 * self.hot + (0.16 if self.mode == "busy" else 0) * self.mode_t
        pat = cairo.RadialGradient(cx, cy, size * 0.30, cx, cy, min(w, h) * 0.5)
        pat.add_color_stop_rgba(0, *col, glow); pat.add_color_stop_rgba(1, *col, 0)
        cr.set_source(pat); cr.paint()

        # placeholder squircle (fades out when an icon is there)
        ph = 1.0 - self.pix_t
        if ph > 0.01:
            rounded(cr, x, y, size, size, radius)
            cr.set_source_rgba(1, 1, 1, (0.035 + 0.05 * self.hot) * ph); cr.fill_preserve()
            cr.set_source_rgba(*(col if self.hot > 0.05 else (1, 1, 1)), (0.10 + 0.55 * self.hot) * ph)
            cr.set_line_width(1.0); cr.stroke()
            # a thin plus
            s = size * 0.17
            cr.set_source_rgba(1, 1, 1, (0.30 + 0.5 * self.hot) * ph)
            cr.set_line_width(1.6); cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.move_to(cx - s, cy); cr.line_to(cx + s, cy); cr.move_to(cx, cy - s); cr.line_to(cx, cy + s); cr.stroke()

        # the icon, with a layered shadow
        if self.pix is not None and self.pix_t > 0.01:
            a = self.pix_t
            for i in range(14, 0, -1):
                rounded(cr, x - i * 0.6, y + 8 - i * 0.2, size + i * 1.2, size + i * 0.6, radius + i * 0.6)
                cr.set_source_rgba(0, 0, 0, 0.022 * a); cr.fill()
            cr.save()
            sc = size / self.pix.get_width()
            cr.translate(x, y); cr.scale(sc, sc)
            Gdk.cairo_set_source_pixbuf(cr, self.pix, 0, 0)
            cr.paint_with_alpha(a)
            cr.restore()

        # the ring: an orbit while it starts, a closed ring on a failure
        if self.mode != "idle" or self.mode_t > 0.02:
            rr = size * 0.5 + 15
            m = self.mode_t
            cr.set_line_width(2.0); cr.set_line_cap(cairo.LINE_CAP_ROUND)
            if self.mode == "busy":
                steps = 44
                for i in range(steps):
                    t = i / steps
                    a0 = self.angle - t * 2.1
                    cr.set_source_rgba(*ACCENT, (1 - t) ** 1.6 * 0.95 * m)
                    cr.arc(cx, cy, rr, a0 - 0.05, a0 + 0.02); cr.stroke()
            else:
                cr.set_source_rgba(*DANGER, 0.55 * m)
                cr.arc(cx, cy, rr, 0, 2 * math.pi); cr.stroke()


class Launcher(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Reef", default_width=440, default_height=620)
        self.add_css_class("launcher")
        self.set_resizable(False)
        self.procs = {}
        self.current = None
        self.started = 0.0
        self.timer = 0

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.set_content(root)

        bar = Gtk.CenterBox(margin_top=10, margin_start=10, margin_end=10)
        word = Gtk.Label(label="REEF"); word.add_css_class("wordmark")
        close = Gtk.Button(icon_name="window-close-symbolic"); close.add_css_class("icon")
        close.connect("clicked", lambda *_: self.close())
        bar.set_center_widget(word); bar.set_end_widget(close)
        bar.set_start_widget(Gtk.Box(width_request=26))
        root.append(Gtk.WindowHandle(child=bar))

        self.stage = Stage()
        self.stage.set_margin_top(18)
        root.append(self.stage)

        text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5, halign=Gtk.Align.CENTER, margin_top=4)
        self.name = Gtk.Label(label="Drop an app to open it"); self.name.add_css_class("name")
        self.sub = Gtk.Label(label="Mac applications, running on Linux.", wrap=True, justify=Gtk.Justification.CENTER,
                             max_width_chars=40)
        self.sub.add_css_class("sub")
        self.logline = Gtk.Label(label=" ", ellipsize=3, max_width_chars=52, margin_top=4)
        self.logline.add_css_class("log")
        self.stop = Gtk.Button(label="Stop", halign=Gtk.Align.CENTER, margin_top=10, opacity=0, sensitive=False)
        self.stop.add_css_class("pill")
        self.stop.connect("clicked", self.on_stop)
        for w in (self.name, self.sub, self.logline, self.stop):
            text.append(w)
        root.append(text)

        target = Gtk.DropTarget.new(Gdk.FileList, Gdk.DragAction.COPY)
        target.connect("enter", lambda *_: (self.set_hot(True), Gdk.DragAction.COPY)[1])
        target.connect("leave", lambda *_: self.set_hot(False))
        target.connect("drop", self.on_drop)
        root.add_controller(target)
        click = Gtk.GestureClick(); click.connect("pressed", self.on_click)
        self.stage.add_controller(click)
        self.stage.set_cursor(Gdk.Cursor.new_from_name("pointer"))

        root.append(Gtk.Box(vexpand=True, height_request=10))

        rule = Gtk.Box(); rule.add_css_class("rule"); rule.set_margin_start(26); rule.set_margin_end(26)
        root.append(rule)

        rl = Gtk.Label(label="RECENT", xalign=0, margin_start=28, margin_top=16); rl.add_css_class("caption")
        root.append(rl)
        self.recent_box = Gtk.Box(spacing=2, margin_start=20, margin_end=20, margin_top=6)
        scroll = Gtk.ScrolledWindow(vscrollbar_policy=Gtk.PolicyType.NEVER, min_content_height=92)
        scroll.set_child(self.recent_box)
        root.append(scroll)

        foot = Gtk.Box(spacing=10, margin_start=28, margin_end=28, margin_top=4, margin_bottom=20)
        lab = Gtk.Label(label="Tolerate unknown Mac calls", xalign=0, hexpand=True); lab.add_css_class("field")
        self.compat = Gtk.Switch(active=True, valign=Gtk.Align.CENTER)
        self.compat.set_tooltip_text("Unknown calls answer zero instead of stopping the app (REEF_IGNORE_UNRECOGNIZED=1)")
        foot.append(lab); foot.append(self.compat)
        root.append(foot)
        self.refresh_recent()

    def set_hot(self, on):
        self.stage.hot_to = 1.0 if on else 0.0
        if self.stage.mode == "idle":
            self.name.set_text("Release to open" if on else "Drop an app to open it")

    def refresh_recent(self):
        child = self.recent_box.get_first_child()
        while child:
            nxt = child.get_next_sibling(); self.recent_box.remove(child); child = nxt
        shown = 0
        for p in load_recent():
            info = app_info(p)
            if not info:
                continue
            b = Gtk.Button(); b.add_css_class("tile")
            v = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5)
            img = Gtk.Image(pixel_size=44)
            if info["pixbuf"]:
                img.set_from_paintable(Gdk.Texture.new_for_pixbuf(info["pixbuf"]))
            lab = Gtk.Label(label=info["name"], ellipsize=3, max_width_chars=11); lab.add_css_class("tilename")
            v.append(img); v.append(lab); b.set_child(v)
            b.connect("clicked", lambda _b, path=p: self.launch(path))
            self.recent_box.append(b); shown += 1
        if not shown:
            h = Gtk.Label(label="Apps you open appear here.", xalign=0, margin_start=8, margin_top=18)
            h.add_css_class("sub"); self.recent_box.append(h)

    def on_drop(self, _t, files, *_):
        self.set_hot(False)
        paths = [f.get_path() for f in files.get_files() if f.get_path()]
        if not paths:
            return False
        self.launch(paths[0])
        return True

    def on_click(self, *_):
        dlg = Gtk.FileDialog(title="Choose a Mac app")
        dlg.select_folder(self, None, self.on_chosen)

    def on_chosen(self, dlg, res):
        try:
            f = dlg.select_folder_finish(res)
        except GLib.Error:
            return
        self.launch(f.get_path())

    def show_state(self, mode, name, sub="", pix=None, err=False):
        self.stage.mode = mode
        self.stage.pix = pix
        self.name.set_text(name); self.sub.set_text(sub)
        (self.sub.add_css_class if err else self.sub.remove_css_class)("err")
        self.stop.set_opacity(1 if mode == "busy" else 0); self.stop.set_sensitive(mode == "busy")
        if mode != "busy" and self.timer:
            GLib.source_remove(self.timer); self.timer = 0

    def tick_clock(self):
        if not self.current:
            return GLib.SOURCE_REMOVE
        s = int(time.time() - self.started)
        self.sub.set_text("Opening… %d:%02d" % (s // 60, s % 60) if s < 90 else "Still working… %d:%02d" % (s // 60, s % 60))
        return GLib.SOURCE_CONTINUE

    def launch(self, path):
        info = app_info(path)
        if not info:
            self.show_state("bad", "That is not a Mac app", os.path.basename(path.rstrip("/")) + " has no Contents/Info.plist.", None, True)
            return
        if info["path"] in self.procs:
            self.current = info
            self.show_state("busy", info["name"] + " is already open", "", info["pixbuf"])
            return
        env = os.environ.copy()
        if self.compat.get_active():
            env["REEF_IGNORE_UNRECOGNIZED"] = "1"
        launcher = Gio.SubprocessLauncher.new(Gio.SubprocessFlags.STDERR_MERGE | Gio.SubprocessFlags.STDOUT_PIPE)
        for k, v in env.items():
            launcher.setenv(k, v, True)
        try:
            proc = launcher.spawnv([REEF, "--stub-missing", info["path"]])
        except GLib.Error as e:
            self.show_state("bad", "Reef could not start", e.message, info["pixbuf"], True)
            return
        self.procs[info["path"]] = proc
        self.current = info
        self.started = time.time()
        ver = ("  " + info["version"]) if info["version"] else ""
        self.show_state("busy", info["name"] + ver, "Opening… 0:00", info["pixbuf"])
        self.logline.set_text(" ")
        if not self.timer:
            self.timer = GLib.timeout_add_seconds(1, self.tick_clock)
        save_recent([info["path"]] + [p for p in load_recent() if p != info["path"]])
        self.refresh_recent()
        stream = Gio.DataInputStream.new(proc.get_stdout_pipe())
        self.read_line(stream, info)
        proc.wait_async(None, self.on_exit, info)

    def read_line(self, stream, info):
        def done(s, res):
            try:
                line, _ = s.read_line_finish_utf8(res)
            except GLib.Error:
                return
            if line is None:
                return
            if self.current and self.current["path"] == info["path"] and not line.startswith("reef: stubbing") \
                    and "referenced from" not in line and line.strip():
                self.logline.set_text(line.strip()[:200])
            self.read_line(s, info)
        stream.read_line_async(GLib.PRIORITY_DEFAULT, None, done)

    def on_exit(self, proc, res, info):
        try:
            proc.wait_finish(res)
        except GLib.Error:
            pass
        self.procs.pop(info["path"], None)
        if self.current and self.current["path"] != info["path"]:
            return
        if proc.get_if_signaled():
            self.show_state("bad", info["name"] + " quit unexpectedly", "Signal %d. Drop it again to retry." % proc.get_term_sig(), info["pixbuf"], True)
        elif proc.get_exit_status() != 0:
            self.show_state("bad", info["name"] + " stopped", "Exit status %d. Drop it again to retry." % proc.get_exit_status(), info["pixbuf"], True)
        else:
            self.show_state("idle", "Drop an app to open it", info["name"] + " was closed.")
            self.logline.set_text(" ")

    def on_stop(self, *_):
        if self.current and self.current["path"] in self.procs:
            self.procs[self.current["path"]].send_signal(signal.SIGTERM)


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id="xyz.pearos.ReefLauncher", flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)
        self.win = None

    def do_startup(self):
        Adw.Application.do_startup(self)
        Adw.StyleManager.get_default().set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        prov = Gtk.CssProvider(); prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    def do_command_line(self, cmd):
        if not self.win:
            self.win = Launcher(self)
        self.win.present()
        for a in cmd.get_arguments()[1:]:
            self.win.launch(os.path.abspath(a))
        return 0


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
