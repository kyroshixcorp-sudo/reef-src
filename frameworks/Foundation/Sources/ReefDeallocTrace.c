// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// Debug aid (off by default): REEF_DEALLOC_TRACE=1 keeps, for the last deallocations through -[NSObject dealloc],
// the object, its class name, the thread and the return addresses of the dealloc (frame pointer chain) in a table
// that a core file shows (it starts with the 16 bytes "REEFDEALLOCTRACE"; tools/dealloc-trace.py reads it).
// For over-releases found late (a pool pop releasing an object that is already freed): the table says what the
// object was and who released it last.

#include <objc/runtime.h>
#include <objc/message.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

#define TRACE_FRAMES 10
#define TRACE_SLOTS (1u << 20)

struct traceEntry {
    uintptr_t object;
    uint64_t sequence;
    uint64_t thread;
    char className[40];
    uintptr_t frames[TRACE_FRAMES];
};

struct traceTable {
    char magic[16];
    uint64_t slots;
    uint64_t entrySize;
    uint64_t sequence;
    uint64_t reserved;
    struct traceEntry entries[];
};

static struct traceTable *table;
static IMP originalDealloc;

static void tracedDealloc(id self, SEL _cmd) {
    uintptr_t object = (uintptr_t)self;
    uint64_t sequence = __atomic_add_fetch(&table->sequence, 1, __ATOMIC_RELAXED);
    uint64_t hash = (object >> 4) * 0x9E3779B97F4A7C15ull;
    struct traceEntry *entry = &table->entries[(hash >> 40) & (TRACE_SLOTS - 1)];
    entry->object = 0;
    entry->sequence = sequence;
    uint64_t thread = 0;
    pthread_threadid_np(NULL, &thread);
    entry->thread = thread;
    const char *name = object_getClassName(self);
    strncpy(entry->className, name ? name : "?", sizeof entry->className - 1);
    entry->className[sizeof entry->className - 1] = 0;
    uintptr_t *frame = __builtin_frame_address(0);
    for (int i = 0; i < TRACE_FRAMES; i++) {
        if (!frame || ((uintptr_t)frame & 7)) {
            entry->frames[i] = 0;
            frame = NULL;
            continue;
        }
        entry->frames[i] = frame[1];
        uintptr_t *next = (uintptr_t *)frame[0];
        frame = (next > frame && (uintptr_t)next - (uintptr_t)frame < (1u << 20)) ? next : NULL;
    }
    __atomic_store_n(&entry->object, object, __ATOMIC_RELEASE);
    ((void (*)(id, SEL))originalDealloc)(self, _cmd);
}

__attribute__((constructor)) static void startDeallocTrace(void) {
    const char *value = getenv("REEF_DEALLOC_TRACE");
    if (!value || !*value || *value == '0')
        return;
    size_t size = sizeof(struct traceTable) + (size_t)TRACE_SLOTS * sizeof(struct traceEntry);
    void *memory = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (memory == MAP_FAILED)
        return;
    table = memory;
    memcpy(table->magic, "REEFDEALLOCTRACE", 16);
    table->slots = TRACE_SLOTS;
    table->entrySize = sizeof(struct traceEntry);
    Class object = objc_getClass("NSObject");
    Method dealloc = object ? class_getInstanceMethod(object, sel_registerName("dealloc")) : NULL;
    if (dealloc)
        originalDealloc = method_setImplementation(dealloc, (IMP)tracedDealloc);
}
