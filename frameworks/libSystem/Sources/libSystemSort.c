// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// mergesort / mergesort_b (BSD libc, <stdlib.h>): Reef's libSystem lacks them; Keynote's template chooser
// sorts with mergesort. mergesort is stable and needs size >= sizeof(void *) / 2 (EINVAL otherwise), as in macOS.
#include <stdlib.h>
#include <string.h>
#include <errno.h>

typedef int (^ReefCompareBlock)(const void *, const void *);

static void merge(char *base, char *tmp, size_t n, size_t size, void *ctx,
                  int (*cmp)(void *, const void *, const void *)) {
    if (n < 2) return;
    size_t half = n / 2;
    merge(base, tmp, half, size, ctx, cmp);
    merge(base + half * size, tmp, n - half, size, ctx, cmp);
    if (cmp(ctx, base + (half - 1) * size, base + half * size) <= 0) return;
    memcpy(tmp, base, n * size);
    char *a = tmp, *ae = tmp + half * size, *b = ae, *be = tmp + n * size, *out = base;
    while (a < ae && b < be) {
        if (cmp(ctx, b, a) < 0) { memcpy(out, b, size); b += size; }
        else { memcpy(out, a, size); a += size; }
        out += size;
    }
    if (a < ae) memcpy(out, a, ae - a);
    if (b < be) memcpy(out, b, be - b);
}

static int sortWith(void *base, size_t n, size_t size, void *ctx, int (*cmp)(void *, const void *, const void *)) {
    if (size < sizeof(void *) / 2) { errno = EINVAL; return -1; }
    if (n < 2) return 0;
    void *tmp = malloc(n * size);
    if (!tmp) return -1;
    merge(base, tmp, n, size, ctx, cmp);
    free(tmp);
    return 0;
}

static int callFunction(void *ctx, const void *a, const void *b) {
    return ((int (*)(const void *, const void *))ctx)(a, b);
}
static int callBlock(void *ctx, const void *a, const void *b) { return ((ReefCompareBlock)ctx)(a, b); }

int mergesort(void *base, size_t n, size_t size, int (*compar)(const void *, const void *)) {
    return sortWith(base, n, size, (void *)compar, callFunction);
}
int mergesort_b(void *base, size_t n, size_t size, ReefCompareBlock compar) {
    return sortWith(base, n, size, (void *)compar, callBlock);
}
