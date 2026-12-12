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

// XNU demotes a real-time thread that runs far beyond its computation (the scheduler's fail-safe) and lets the program go
// on; Linux kills the whole process when a real-time thread reaches RLIMIT_RTTIME without blocking. The soft limit is half
// of the hard one, and SIGXCPU at the soft limit turns the thread back into a normal one before the kill.
static void demoteRealtimeThread(int)
{
    // The kernel sends SIGXCPU of RLIMIT_RTTIME to the process, and delivers it to the thread that ran too long (it is the
    // current one and does not block it). Only system calls: this runs in a signal handler.
    const int saved = errno;
    const long policy = syscall(SYS_sched_getscheduler, 0);
    if (policy >= 0 && ((policy & ~SCHED_RESET_ON_FORK) == SCHED_FIFO || (policy & ~SCHED_RESET_ON_FORK) == SCHED_RR)) {
        sched_param parameters = {};
        syscall(SYS_sched_setscheduler, 0, SCHED_OTHER, &parameters);
        static const char message[] = "reef: a real-time thread ran too long, demoted (fail-safe)\n";
        (void)!write(2, message, sizeof message - 1);
    }
    errno = saved;
}

static int makeThreadRealtime(uint64_t thread)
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
    BusError error = {};
    void* reply = nullptr;
    const int result = functions->call(bus, "org.freedesktop.RealtimeKit1", "/org/freedesktop/RealtimeKit1", "org.freedesktop.RealtimeKit1",
                                       "MakeThreadRealtime", &error, &reply, "tu", thread, priority);
    if (reply)
        functions->unref(reply);
    functions->freeError(&error);
    functions->close(bus);
    return result < 0 ? -1 : 0;
}

void addRealtimeServices(HostServices& services)
{
    services.makeThreadRealtime = makeThreadRealtime;
}

} // namespace cutefish::reef
