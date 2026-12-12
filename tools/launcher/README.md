# Reef Launcher

A small GTK 4 window: drop a Mac `.app` on it (or click it to choose one) and it runs through `reef --stub-missing`.
It shows the app icon, name and version, an orbit while it starts with the elapsed time, the last output line, a Stop button, a switch for unknown Mac calls
(`REEF_IGNORE_UNRECOGNIZED=1`) and the recently used apps.

    python3 tools/launcher/reef-launcher.py [APP.app ...]

Needs `python3-gi` and `gir1.2-adw-1`. Environment for tests: `REEF_LAUNCHER_REEF` (program to run instead of `reef`),
`REEF_LAUNCHER_STATE` (folder of the recent list, default `~/.config/reef-launcher`).
