// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// login.framework (private): whether the screen shield (lock screen / screen saver window) is up. Reef's session
// shows apps only while it is unlocked.

#include <stdbool.h>

bool SACShieldWindowShowing(void) { return false; }
