// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

void *malloc(unsigned long size);


// Typed allocation (macOS 15's malloc_type_*): the type descriptor only steers Apple's allocator; the memory is
// plain malloc memory.
typedef unsigned long long malloc_type_id_t;
void *malloc_type_malloc(unsigned long size, malloc_type_id_t type) { return malloc(size); }

// <libkern/OSThermalNotification.h>: the notify(3) name of the thermal pressure level.
const char *const kOSThermalNotificationPressureLevelName = "com.apple.system.thermalpressurelevel";
