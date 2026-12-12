// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// The serial executor of a dispatch serial queue (macOS 14's Dispatch overlay makes DispatchSerialQueue a
// SerialExecutor: an actor can run its jobs on a queue). Reef's Dispatch overlay predates it. The executor's identity
// is the queue itself; its witness table is that of this class, whose methods take the queue as self: jobs are
// submitted to the queue and run there on that executor, as Apple's overlay does.

import Dispatch

final class ReefDispatchQueueExecutor: SerialExecutor {
    func enqueue(_ job: UnownedJob) {
        let queue = unsafeBitCast(self, to: DispatchQueue.self)
        let executor = UnownedSerialExecutor(ordinary: self)
        queue.async { job.runSynchronously(on: executor) }
    }

    // Code that runs on the queue outside a job (a block submitted to the queue) is isolated to it as well: as
    // Apple's DispatchSerialQueue, the check is that the current thread runs the queue.
    func checkIsolated() {
        dispatchPrecondition(condition: .onQueue(unsafeBitCast(self, to: DispatchQueue.self)))
    }

    func asUnownedSerialExecutor() -> UnownedSerialExecutor {
        UnownedSerialExecutor(ordinary: self)
    }
}

// DispatchSerialQueue.asUnownedSerialExecutor() for a queue (called with the queue by the overlay's trampoline).
@_silgen_name("reef_dispatch_serial_executor")
public func reefDispatchSerialExecutor(_ queue: AnyObject) -> UnownedSerialExecutor {
    UnownedSerialExecutor(ordinary: unsafeBitCast(queue, to: ReefDispatchQueueExecutor.self))
}
