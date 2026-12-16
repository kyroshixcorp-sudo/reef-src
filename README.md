# KYROSHIX-REEF

Shims and scripts for running macOS applications on Cutefish OS via Reef.

## Main fix

The patch in `cutefish-toolkit` (branch `fix/iconloader-theme-race`) adds a
mutex to `IconLoader::m_themes`, fixing a data race in `IconLoader::theme()`
that corrupted the heap when `themeIconPath()` was called concurrently from
multiple threads (e.g. Chromium's `ThreadPoolForeground`).

This was the root cause of the Vivaldi crash at startup:

