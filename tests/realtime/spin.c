// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// A time-constraint thread that computes for 1.5 s without blocking: XNU demotes it (scheduler fail-safe) and the
// program goes on; Reef must not let Linux kill the process at RLIMIT_RTTIME.
#include "../mach/darwin.h"

typedef struct { unsigned period, computation, constraint, preemptible; } TimeConstraint;
unsigned mach_thread_self(void);
int thread_policy_set(unsigned thread, int flavor, void* policy, unsigned count);
unsigned long long mach_absolute_time(void);

static volatile unsigned long long spins;

static void* run(void* argument)
{
    // 2.9 ms of 5.8 ms, as an audio IO thread asks for (THREAD_TIME_CONSTRAINT_POLICY = 2, count 4).
    TimeConstraint policy = {2900000, 1450000, 2900000, 1};
    int result = thread_policy_set(mach_thread_self(), 2, &policy, 4);
    unsigned long long start = mach_absolute_time();
    while (mach_absolute_time() - start < 1500000000ull)
        spins++;
    printf("time-constraint policy %d, computed 1.5 s without blocking\n", result);
    return argument;
}

int main(void)
{
    pthread_t thread;
    pthread_create(&thread, 0, run, 0);
    void* value;
    pthread_join(thread, &value);
    printf("still running\n");
    return 0;
}
