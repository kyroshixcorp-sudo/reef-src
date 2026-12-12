// SPDX-FileCopyrightText: 2026 Reion Wong <reionwong@gmail.com>
// SPDX-License-Identifier: BSD-3-Clause
//
// Reconstructed from the published binary.
// Real-time threads through RealtimeKit on the system bus, with libsystemd loaded when it is first needed.

#include "host.h"

#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstdlib>
#include <dlfcn.h>
#include <mutex>
#include <pthread.h>
#include <cstdio>
#include <ctime>
#include <sched.h>
#include <signal.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <unistd.h>

namespace cutefish::reef {

namespace {

struct BusError
{
    const char* name;
    const char* message;
    int needFree;
};

// The functions of libsystemd that are used.
struct Systemd
{
    int (*open)(void** bus);
    void* (*close)(void* bus);
    int (*call)(void* bus, const char* destination, const char* path, const char* interface, const char* member, BusError* error, void** reply,
                const char* types, ...);
    int (*read)(void* message, const char* types, ...);
    void* (*unref)(void* message);
    void (*freeError)(BusError* error);
};

} // namespace

static Systemd systemd;
static std::atomic<bool> unavailable;
static std::mutex mutex;

static const Systemd* loadSystemd()
{
    void* library = dlopen("libsystemd.so.0", RTLD_NOW);
    if (!library)
        return nullptr;
    systemd.open = reinterpret_cast<decltype(systemd.open)>(dlsym(library, "sd_bus_open_system"));
    systemd.close = reinterpret_cast<decltype(systemd.close)>(dlsym(library, "sd_bus_flush_close_unref"));
    systemd.call = reinterpret_cast<decltype(systemd.call)>(dlsym(library, "sd_bus_call_method"));
    systemd.read = reinterpret_cast<decltype(systemd.read)>(dlsym(library, "sd_bus_message_read"));
    systemd.unref = reinterpret_cast<decltype(systemd.unref)>(dlsym(library, "sd_bus_message_unref"));
    systemd.freeError = reinterpret_cast<decltype(systemd.freeError)>(dlsym(library, "sd_bus_error_free"));
    if (!systemd.open || !systemd.close || !systemd.call || !systemd.read || !systemd.unref || !systemd.freeError)
        return nullptr;
    return &systemd;
}

// A property of RealtimeKit.
static bool property(const Systemd* functions, void* bus, const char* name, const char* type, void* value)
{
    BusError error = {};
    void* reply = nullptr;
    bool found = false;
    if (functions->call(bus, "org.freedesktop.RealtimeKit1", "/org/freedesktop/RealtimeKit1", "org.freedesktop.DBus.Properties", "Get", &error, &reply,
                        "ss", "org.freedesktop.RealtimeKit1", name) >= 0)
        found = functions->read(reply, "v", type, value) >= 0;
    if (reply)
        functions->unref(reply);
    functions->freeError(&error);
    return found;
}

// XNU's scheduler fail-safe (osfmk/kern/priority.c, thread_quantum_expire): a real-time thread that computes beyond
// max_unsafe_rt_computation without blocking is demoted to the timeshare band (TH_SFLAG_FAILSAFE), and gets its policy back
// after sched_safe_rt_duration (twice as long). The program goes on. Linux instead kills the whole process when a real-time
// thread reaches RLIMIT_RTTIME without blocking, and RealtimeKit only accepts threads limited to RTTimeUSecMax (200 ms).
// A watchdog thread measures the processor time of every thread made real-time since it last blocked (as XNU's
// computation_metered): one that has run for 3/8 of the limit is set back to SCHED_OTHER before the kernel's limit, and made
// real-time again once it has calmed down. REEF_RT_DEBUG=1 prints the threads that are watched.
namespace {

struct Watched
{
    std::atomic<long> thread; // 0: free
    int64_t lastCpu;
    long lastWaits;    // voluntary context switches: the thread blocked
    int64_t busy;      // nanoseconds run without blocking
    int64_t demotedAt; // 0: real-time
};

} // namespace

static Watched watched[128];
static std::mutex table; // the watched threads (taken after `mutex`, never before)
static std::atomic<int64_t> busyLimit; // nanoseconds

static int64_t now(clockid_t clock)
{
    timespec time = {};
    if (clock_gettime(clock, &time) != 0)
        return -1;
    return int64_t(time.tv_sec) * 1000000000 + time.tv_nsec;
}

// The clock of a thread's processor time (MAKE_THREAD_CPUCLOCK(thread, CPUCLOCK_SCHED) of the kernel).
static clockid_t threadClock(long thread)
{
    return clockid_t((~unsigned(thread) << 3) | 4 | 2);
}

static bool isRealtime(long thread)
{
    const long policy = syscall(SYS_sched_getscheduler, thread);
    return policy >= 0 && ((policy & ~SCHED_RESET_ON_FORK) == SCHED_FIFO || (policy & ~SCHED_RESET_ON_FORK) == SCHED_RR);
}

// How often the thread has blocked (voluntary_ctxt_switches); -1 when unknown.
static long threadWaits(long thread)
{
    char path[64];
    snprintf(path, sizeof path, "/proc/self/task/%ld/status", thread);
    FILE* file = fopen(path, "re");
    if (!file)
        return -1;
    char line[128];
    long waits = -1;
    while (fgets(line, sizeof line, file))
        if (sscanf(line, "voluntary_ctxt_switches: %ld", &waits) == 1)
            break;
    fclose(file);
    return waits;
}

static int requestRealtime(uint64_t thread, bool watchdog);

static void* watchRealtimeThreads(void*)
{
    sigset_t all;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, nullptr);
    pthread_setname_np(pthread_self(), "reef-rt-watch");
    requestRealtime(uint64_t(gettid()), true);
    const bool debug = getenv("REEF_RT_DEBUG");
    if (debug)
        fprintf(stderr, "reef: real-time watchdog %ld running\n", long(gettid()));
    const int64_t period = 10000000; // 10 ms
    int64_t last = now(CLOCK_MONOTONIC);
    for (;;) {
        timespec pause = {0, long(period)};
        nanosleep(&pause, nullptr);
        const int64_t wall = now(CLOCK_MONOTONIC);
        const int64_t elapsed = wall - last;
        last = wall;
        const int64_t limit = busyLimit.load();
        long again[8];
        int agains = 0;
        std::unique_lock lock(table);
        for (Watched& entry : watched) {
            const long thread = entry.thread.load();
            if (thread == 0)
                continue;
            const int64_t cpu = now(threadClock(thread));
            if (cpu < 0) { // the thread is gone
                entry.thread = 0;
                continue;
            }
            int64_t ran = cpu - entry.lastCpu;
            entry.lastCpu = cpu;
            if (entry.demotedAt) {
                // Real-time again after twice the time it was allowed to run, as XNU's safe_release.
                if (wall - entry.demotedAt >= 2 * limit && ran < elapsed / 2) {
                    entry.demotedAt = 0;
                    entry.busy = 0;
                    if (agains < 8)
                        again[agains++] = thread;
                }
                continue;
            }
            // Linux counts RLIMIT_RTTIME from the last time the thread blocked, as XNU its metered computation; yielding
            // or being preempted does not reset it.
            const long waits = threadWaits(thread);
            if (waits < 0 || waits != entry.lastWaits)
                entry.busy = ran;
            else
                entry.busy += ran;
            entry.lastWaits = waits;
            if (debug && entry.busy > 30000000)
                fprintf(stderr, "reef: real-time thread %ld busy %lld ms (waits %ld, ran %lld us)\n", thread, (long long)(entry.busy / 1000000), waits,
                        (long long)(ran / 1000));
            if (entry.busy >= limit && isRealtime(thread)) {
                sched_param parameters = {};
                if (syscall(SYS_sched_setscheduler, thread, SCHED_OTHER | SCHED_RESET_ON_FORK, &parameters) == 0) {
                    entry.demotedAt = wall;
                    fprintf(stderr, "reef: real-time thread %ld ran %lld ms without blocking, demoted (fail-safe)\n", thread,
                            (long long)(entry.busy / 1000000));
                }
            }
        }
        lock.unlock();
        for (int i = 0; i < agains; i++)
            requestRealtime(uint64_t(again[i]), false);
    }
    return nullptr;
}

static void startWatchdog()
{
    static std::once_flag started;
    std::call_once(started, [] {
        pthread_t watchdog;
        pthread_attr_t attributes;
        pthread_attr_init(&attributes);
        pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
        pthread_attr_setstacksize(&attributes, 256 * 1024);
        pthread_create(&watchdog, &attributes, watchRealtimeThreads, nullptr);
        pthread_attr_destroy(&attributes);
    });
}

static void watchRealtimeThread(long thread, int64_t limitMicroseconds)
{
    busyLimit = limitMicroseconds * 1000 * 3 / 8; // before the soft limit (half), with the watchdog period to spare
    const int64_t cpu = now(threadClock(thread));
    if (cpu < 0) {
        fprintf(stderr, "reef: real-time thread %ld cannot be watched (%d)\n", thread, errno);
        return;
    }
    const long waits = threadWaits(thread);
    if (getenv("REEF_RT_DEBUG"))
        fprintf(stderr, "reef: watching real-time thread %ld\n", thread);
    std::lock_guard lock(table);
    Watched* free = nullptr;
    for (Watched& entry : watched) {
        if (entry.thread.load() == thread) {
            free = &entry;
            break;
        }
        if (!free && entry.thread.load() == 0)
            free = &entry;
    }
    if (!free)
        return;
    free->thread = thread;
    free->lastCpu = cpu;
    free->lastWaits = waits;
    free->busy = 0;
    free->demotedAt = 0;
}

// Last resort if the watchdog is late: SIGXCPU at the soft limit (half the hard one). The kernel sends it to the process,
// so it reaches the thread that ran too long only if that thread does not block it (the kernel then raises the soft limit
// by a second, so it comes once).
static void demoteRealtimeThread(int)
{
    const int saved = errno;
    if (isRealtime(0)) {
        sched_param parameters = {};
        // RealtimeKit sets SCHED_RESET_ON_FORK, and only a privileged thread may clear it.
        if (syscall(SYS_sched_setscheduler, 0, SCHED_OTHER | SCHED_RESET_ON_FORK, &parameters) == 0) {
            static const char message[] = "reef: a real-time thread ran too long, demoted (fail-safe)\n";
            (void)!write(2, message, sizeof message - 1);
        }
    }
    errno = saved;
}

// The watchdog runs at RealtimeKit's highest priority and the program's real-time threads one below, so a thread that does
// not block cannot keep the watchdog from running (it sleeps nearly all the time, so it never reaches the limit itself).
static int requestRealtime(uint64_t thread, bool watchdog)
{
    // Bring-up aid: REEF_REALTIME=0 answers as when RealtimeKit is missing (threads keep the normal policy).
    if (const char* value = getenv("REEF_REALTIME"); value && value[0] == '0')
        unavailable = true;
    if (unavailable)
        return -1;
    std::lock_guard lock(mutex);
    static const Systemd* const functions = loadSystemd();
    void* bus = nullptr;
    if (!functions || functions->open(&bus) < 0) {
        unavailable = true;
        return -1;
    }
    int priority = 0;
    int64_t limit = 0;
    if (!property(functions, bus, "MaxRealtimePriority", "i", &priority) || priority <= 0 ||
        !property(functions, bus, "RTTimeUSecMax", "x", &limit) || limit <= 0) {
        functions->close(bus);
        unavailable = true;
        return -1;
    }
    // RealtimeKit only accepts threads that cannot run longer than it allows.
    rlimit current = {};
    if (getrlimit(RLIMIT_RTTIME, &current) == 0 && (current.rlim_max == RLIM_INFINITY || rlim_t(limit) < current.rlim_max)) {
        current.rlim_max = rlim_t(limit);
        current.rlim_cur = rlim_t(limit) / 2;
        setrlimit(RLIMIT_RTTIME, &current);
        struct sigaction action = {};
        action.sa_handler = demoteRealtimeThread;
        action.sa_flags = SA_RESTART;
        sigaction(SIGXCPU, &action, nullptr);
    }
    if (!watchdog)
        startWatchdog();
    BusError error = {};
    void* reply = nullptr;
    const int result = functions->call(bus, "org.freedesktop.RealtimeKit1", "/org/freedesktop/RealtimeKit1", "org.freedesktop.RealtimeKit1",
                                       "MakeThreadRealtime", &error, &reply, "tu", thread, watchdog || priority == 1 ? priority : priority - 1);
    if (reply)
        functions->unref(reply);
    functions->freeError(&error);
    functions->close(bus);
    if (result < 0)
        return -1;
    if (!watchdog)
        watchRealtimeThread(long(thread), limit);
    return 0;
}

static int makeThreadRealtime(uint64_t thread)
{
    return requestRealtime(thread, false);
}

void addRealtimeServices(HostServices& services)
{
    services.makeThreadRealtime = makeThreadRealtime;
}

} // namespace cutefish::reef
