// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// DisplayServices (private): display brightness. Signatures as recorded in pearOS-bsd/DisplayServices (README):
// int DisplayServicesGetBrightness(CGDirectDisplayID, float *) (0..1, 0 on success), int DisplayServicesSetBrightness(
// CGDirectDisplayID, float). On Reef the brightness is read from the host's backlight (/sys/class/backlight) when
// there is one; it is not changed (an app must not dim the host's screen), so CanChangeBrightness answers false.

#include <CoreGraphics/CoreGraphics.h>
#include <dirent.h>
#include <stdio.h>
#include <string.h>

static int ReadNumber(const char *path, long *value)
{
    FILE *f = fopen(path, "r");
    if (!f)
        return 0;
    int ok = fscanf(f, "%ld", value) == 1;
    fclose(f);
    return ok;
}

int DisplayServicesGetBrightness(CGDirectDisplayID display, float *brightness)
{
    if (!brightness)
        return -1;
    *brightness = 1;
    DIR *dir = opendir("/sys/class/backlight");
    if (!dir)
        return 0;
    struct dirent *entry;
    while ((entry = readdir(dir))) {
        if (entry->d_name[0] == '.')
            continue;
        char path[512];
        long now = 0, max = 0;
        snprintf(path, sizeof path, "/sys/class/backlight/%s/brightness", entry->d_name);
        int a = ReadNumber(path, &now);
        snprintf(path, sizeof path, "/sys/class/backlight/%s/max_brightness", entry->d_name);
        if (a && ReadNumber(path, &max) && max > 0) {
            *brightness = (float)now / (float)max;
            break;
        }
    }
    closedir(dir);
    return 0;
}

int DisplayServicesSetBrightness(CGDirectDisplayID display, float brightness) { return -1; }

bool DisplayServicesCanChangeBrightness(CGDirectDisplayID display) { return false; }
