#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
"""Reef Launcher: drop a Mac .app on the window and it runs through `reef`.

usage: reef-launcher.py [APP.app ...]       (apps given on the command line are launched at once)
environment:
  REEF_LAUNCHER_REEF   the reef program to run (default: reef); for tests
  REEF_LAUNCHER_STATE  folder for the list of recent apps (default: ~/.config/reef-launcher)
Needs GTK 4 and libadwaita (python3-gi, gir1.2-adw-1)."""
import json, os, plistlib, signal, sys

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Adw, Gdk, GdkPixbuf, Gio, GLib, Gtk

REEF = os.environ.get("REEF_LAUNCHER_REEF", "reef")
STATE = os.environ.get("REEF_LAUNCHER_STATE", os.path.expanduser("~/.config/reef-launcher"))
RECENT_FILE = os.path.join(STATE, "recent.json")

CSS = b"""
window.launcher { background: linear-gradient(160deg, #0b0f1f 0%, #151232 45%, #2a1346 100%); color: #eef0ff; }
.title { font-size: 26px; font-weight: 800; letter-spacing: 1px; }
.subtitle { color: rgba(238,240,255,0.55); font-size: 13px; }
.drop {
  border: 2px dashed rgba(160,170,255,0.45); border-radius: 28px;
  background: rgba(255,255,255,0.04); transition: all 220ms ease;
  padding: 26px; min-height: 250px;
}
.drop.hot {
  border: 2px solid #8f7bff; background: rgba(143,123,255,0.16);
  box-shadow: 0 0 46px rgba(143,123,255,0.55), inset 0 0 36px rgba(143,123,255,0.22);
}
.drop.busy { border: 2px solid rgba(110,231,183,0.7); background: rgba(110,231,183,0.08);
  box-shadow: 0 0 36px rgba(110,231,183,0.30); }
.drop.bad { border: 2px solid rgba(255,107,129,0.8); background: rgba(255,107,129,0.08);
  box-shadow: 0 0 36px rgba(255,107,129,0.30); }
.big { font-size: 20px; font-weight: 700; }
.hint { color: rgba(238,240,255,0.6); font-size: 13px; }
.log { font-family: monospace; font-size: 11px; color: rgba(238,240,255,0.5); }
.tile { background: rgba(255,255,255,0.06); border-radius: 18px; padding: 10px 8px; transition: all 160ms ease;
  border: 1px solid rgba(255,255,255,0.06); min-width: 84px; }
.tile:hover { background: rgba(143,123,255,0.22); border-color: rgba(143,123,255,0.6); }
.tilename { font-size: 11px; }
.section { color: rgba(238,240,255,0.45); font-size: 11px; font-weight: 700; letter-spacing: 2px; }
button.stop { background: rgba(255,107,129,0.22); color: #ffd6dd; border-radius: 12px; padding: 4px 14px; border: none; }
button.stop:hover { background: rgba(255,107,129,0.45); }
button.close { background: transparent; color: rgba(238,240,255,0.55); border: none; border-radius: 10px; min-width: 28px; min-height: 28px; padding: 0; }
button.close:hover { background: rgba(255,255,255,0.12); color: white; }
switch:checked { background: #8f7bff; }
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


def app_info(path):
    """Name, version and icon of a .app bundle (None if the folder is not one)."""
    plist = os.path.join(path, "Contents", "Info.plist")
    if not path.rstrip("/").endswith(".app") or not os.path.isfile(plist):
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
                pix = GdkPixbuf.Pixbuf.new_from_file_at_size(p, 256, 256)
                break
            except Exception:
                pass
    return {"name": name, "version": d.get("CFBundleShortVersionString", ""), "path": path.rstrip("/"), "pixbuf": pix}


class Launcher(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Reef Launcher", default_width=520, default_height=700)
        self.add_css_class("launcher")
        self.set_resizable(False)
        self.procs = {}       # path -> Gio.Subprocess
        self.current = None

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14, margin_top=18, margin_bottom=22,
                       margin_start=28, margin_end=28)
        self.set_content(root)

        top = Gtk.Box(spacing=8)
        head = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, hexpand=True)
        t = Gtk.Label(label="REEF LAUNCHER", xalign=0); t.add_css_class("title")
        s = Gtk.Label(label="Drop a Mac app. It runs on Linux.", xalign=0); s.add_css_class("subtitle")
        head.append(t); head.append(s)
        close = Gtk.Button(label="✕", valign=Gtk.Align.START); close.add_css_class("close")
        close.connect("clicked", lambda *_: self.close())
        top.append(head); top.append(close)
        root.append(Gtk.WindowHandle(child=top))      # the title area moves the window

        self.drop = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, valign=Gtk.Align.FILL, vexpand=True)
        self.drop.add_css_class("drop")
        self.picture = Gtk.Image(pixel_size=128, valign=Gtk.Align.END, vexpand=True)
        self.picture.set_from_icon_name("document-open-symbolic")
        self.big = Gtk.Label(label="Drop an .app here"); self.big.add_css_class("big")
        self.hint = Gtk.Label(label="or click to choose one", wrap=True, justify=Gtk.Justification.CENTER)
        self.hint.add_css_class("hint")
        self.logline = Gtk.Label(label="", ellipsize=3, max_width_chars=48)
        self.logline.add_css_class("log")
        self.stop = Gtk.Button(label="Stop", halign=Gtk.Align.CENTER, visible=False); self.stop.add_css_class("stop")
        self.stop.connect("clicked", self.on_stop)
        for w in (self.picture, self.big, self.hint, self.logline, self.stop):
            self.drop.append(w)
        root.append(self.drop)

        target = Gtk.DropTarget.new(Gdk.FileList, Gdk.DragAction.COPY)
        target.connect("enter", lambda *_: (self.drop.add_css_class("hot"), Gdk.DragAction.COPY)[1])
        target.connect("leave", lambda *_: self.drop.remove_css_class("hot"))
        target.connect("drop", self.on_drop)
        self.drop.add_controller(target)
        click = Gtk.GestureClick(); click.connect("pressed", self.on_click)
        self.drop.add_controller(click)

        row = Gtk.Box(spacing=10)
        lab = Gtk.Label(label="COMPATIBILITY MODE", xalign=0, hexpand=True); lab.add_css_class("section")
        self.compat = Gtk.Switch(active=True, valign=Gtk.Align.CENTER)
        self.compat.set_tooltip_text("Unknown Mac calls answer zero instead of stopping the app (REEF_IGNORE_UNRECOGNIZED=1)")
        row.append(lab); row.append(self.compat)
        root.append(row)

        rl = Gtk.Label(label="RECENT", xalign=0); rl.add_css_class("section")
        root.append(rl)
        self.recent_box = Gtk.Box(spacing=10, homogeneous=False)
        scroll = Gtk.ScrolledWindow(vscrollbar_policy=Gtk.PolicyType.NEVER, min_content_height=104)
        scroll.set_child(self.recent_box)
        root.append(scroll)
        self.refresh_recent()

    # --- recent tiles
    def refresh_recent(self):
        child = self.recent_box.get_first_child()
        while child:
            nxt = child.get_next_sibling(); self.recent_box.remove(child); child = nxt
        paths = load_recent()
        if not paths:
            h = Gtk.Label(label="Nothing yet.", xalign=0); h.add_css_class("hint"); self.recent_box.append(h)
        for p in paths:
            info = app_info(p)
            if not info:
                continue
            b = Gtk.Button(); b.add_css_class("tile"); b.add_css_class("flat")
            v = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            img = Gtk.Image(pixel_size=48)
            if info["pixbuf"]:
                img.set_from_paintable(Gdk.Texture.new_for_pixbuf(info["pixbuf"]))
            lab = Gtk.Label(label=info["name"], ellipsize=3, max_width_chars=10); lab.add_css_class("tilename")
            v.append(img); v.append(lab); b.set_child(v)
            b.connect("clicked", lambda _b, path=p: self.launch(path))
            self.recent_box.append(b)

    # --- input
    def on_drop(self, _target, files, *_):
        self.drop.remove_css_class("hot")
        paths = [f.get_path() for f in files.get_files() if f.get_path()]
        if not paths:
            return False
        self.launch(paths[0])
        return True

    def on_click(self, *_):
        dlg = Gtk.FileDialog(title="Choose a Mac app (.app)")
        dlg.select_folder(self, None, self.on_chosen)

    def on_chosen(self, dlg, res):
        try:
            f = dlg.select_folder_finish(res)
        except GLib.Error:
            return
        self.launch(f.get_path())

    # --- launching
    def show_state(self, css, big, hint="", pix=None):
        for c in ("hot", "busy", "bad"):
            self.drop.remove_css_class(c)
        if css:
            self.drop.add_css_class(css)
        self.big.set_text(big); self.hint.set_text(hint)
        if pix:
            self.picture.set_from_paintable(Gdk.Texture.new_for_pixbuf(pix))
        self.stop.set_visible(css == "busy")

    def launch(self, path):
        info = app_info(path)
        if not info:
            self.show_state("bad", "That is not a Mac app", os.path.basename(path.rstrip("/")) + " has no Contents/Info.plist")
            return
        if info["path"] in self.procs:
            self.show_state("busy", info["name"] + " is already running", "", info["pixbuf"])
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
            self.show_state("bad", "Cannot start reef", e.message)
            return
        self.procs[info["path"]] = proc
        self.current = info
        ver = (" " + info["version"]) if info["version"] else ""
        self.show_state("busy", "Starting " + info["name"] + ver + "…", "The first window can take up to a minute.", info["pixbuf"])
        self.logline.set_text("")
        recent = [info["path"]] + [p for p in load_recent() if p != info["path"]]
        save_recent(recent); self.refresh_recent()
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
                    and "referenced from" not in line:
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
            self.show_state("bad", info["name"] + " crashed", "Signal %d. Drop it again to retry." % proc.get_term_sig(), info["pixbuf"])
        elif proc.get_exit_status() != 0:
            self.show_state("bad", info["name"] + " stopped", "Exit status %d. Drop it again to retry." % proc.get_exit_status(), info["pixbuf"])
        else:
            self.show_state("", "Drop an .app here", info["name"] + " closed. Drop another one.")
            self.picture.set_from_icon_name("document-open-symbolic")
            self.logline.set_text("")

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
