// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Combine members Reef's Combine lacks and Keynote/Pages/Numbers Creator Studio import (TSUtility: weakly, so a
// missing one was a NULL symbolic reference and an abort). Exported under Combine's mangled names (apple-symbols.txt,
// alias.py); ReefPrefixUntilOutput is Publishers.PrefixUntilOutput (a different name here only because the SDK's
// Combine module, imported for Publisher and friends, declares it too). Behaviour as documented for Combine:
// prefix(untilOutputFrom:) republishes the upstream until the other publisher emits, then finishes;
// subscribe(_: Subject) forwards values and completion to the subject and answers a cancellable for the subscription.

import Combine
import Foundation

extension Publishers {
    public struct ReefPrefixUntilOutput<Upstream: Publisher, Other: Publisher>: Publisher {
        public typealias Output = Upstream.Output
        public typealias Failure = Upstream.Failure
        public let upstream: Upstream
        public let other: Other

        public init(upstream: Upstream, other: Other) {
            self.upstream = upstream
            self.other = other
        }

        public func receive<S: Subscriber>(subscriber: S) where S.Failure == Failure, S.Input == Output {
            // As Combine: the other publisher is subscribed first; if it emits before the upstream is subscribed,
            // the stream finishes without ever subscribing to (or requesting from) the upstream.
            let inner = ReefPrefixUntilOutputInner(subscriber)
            other.subscribe(ReefPrefixUntilOutputTrigger<Other.Output, Other.Failure>(inner))
            if inner.isFinished {
                subscriber.receive(subscription: Subscriptions.empty)
                subscriber.receive(completion: .finished)
                return
            }
            upstream.subscribe(inner)
        }
    }
}

// Reef's Combine has no AnySubscriber internals, so the subscribers here are classes of their own.
protocol ReefPrefixUntilOutputStopping: AnyObject {
    func otherSubscribed(_ s: Subscription)
    func otherEmitted()
}

final class ReefPrefixUntilOutputTrigger<Input, Failure: Error>: Subscriber {
    let target: ReefPrefixUntilOutputStopping
    init(_ target: ReefPrefixUntilOutputStopping) { self.target = target }
    func receive(subscription: Subscription) { target.otherSubscribed(subscription) }
    func receive(_ input: Input) -> Subscribers.Demand { target.otherEmitted(); return .none }
    func receive(completion: Subscribers.Completion<Failure>) {}
}

final class ReefPrefixUntilOutputInner<Downstream: Subscriber>: Subscriber, Subscription, ReefPrefixUntilOutputStopping {
    typealias Input = Downstream.Input
    typealias Failure = Downstream.Failure
    private let lock = NSLock()
    private var downstream: Downstream?
    private var upstream: Subscription?
    private var other: Subscription?
    private(set) var isFinished = false
    private var subscribedDownstream = false

    init(_ downstream: Downstream) { self.downstream = downstream }

    func otherSubscribed(_ s: Subscription) {
        lock.lock(); other = s; lock.unlock()
        s.request(.max(1))
    }
    func otherEmitted() {
        lock.lock()
        guard !isFinished else { lock.unlock(); return }
        isFinished = true
        let up = upstream, down = subscribedDownstream ? downstream : nil
        upstream = nil; other = nil; downstream = nil
        lock.unlock()
        up?.cancel()
        down?.receive(completion: .finished)
    }
    func receive(subscription s: Subscription) {
        lock.lock()
        if isFinished { lock.unlock(); s.cancel(); return }
        upstream = s; subscribedDownstream = true
        let down = downstream
        lock.unlock()
        down?.receive(subscription: self)
    }
    func receive(_ value: Input) -> Subscribers.Demand {
        lock.lock(); let down = isFinished ? nil : downstream; lock.unlock()
        return down?.receive(value) ?? .none
    }
    func receive(completion: Subscribers.Completion<Failure>) {
        lock.lock()
        guard !isFinished else { lock.unlock(); return }
        isFinished = true
        let down = downstream, o = other
        downstream = nil; upstream = nil; other = nil
        lock.unlock()
        o?.cancel()
        down?.receive(completion: completion)
    }
    func request(_ demand: Subscribers.Demand) {
        lock.lock(); let up = upstream; lock.unlock()
        up?.request(demand)
    }
    func cancel() {
        lock.lock()
        isFinished = true
        let up = upstream, o = other
        upstream = nil; other = nil; downstream = nil
        lock.unlock()
        up?.cancel(); o?.cancel()
    }
}

extension Publisher {
    public func prefix<P: Publisher>(untilOutputFrom publisher: P) -> Publishers.ReefPrefixUntilOutput<Self, P> {
        Publishers.ReefPrefixUntilOutput(upstream: self, other: publisher)
    }

    public func subscribe<S: Subject>(_ subject: S) -> AnyCancellable where Failure == S.Failure, Output == S.Output {
        let sink = Subscribers.Sink<Output, Failure>(
            receiveCompletion: { subject.send(completion: $0) },
            receiveValue: { subject.send($0) })
        subscribe(sink)
        return AnyCancellable(sink)
    }
}

extension Publishers.CompactMap {
    public func map<T>(_ transform: @escaping (Output) -> T) -> Publishers.CompactMap<Upstream, T> {
        let first = self.transform
        return Publishers.CompactMap<Upstream, T>(upstream: upstream) { first($0).map(transform) }
    }
}

// Publishers.Timeout as Combine does it: the subscription, the values and the completion reach the downstream on the
// scheduler. Observed on the macOS 26.7 VM: with timeout(_:scheduler: DispatchQueue.main) before first().values, the
// upstream's first value is produced on the main thread, because the downstream gets the subscription (and makes its
// first request) there. Keynote relies on it (TSUtility's subscription status: a main-actor compactMap closure).
// Reef's own Timeout delivered everything on the requesting thread.
extension Publishers {
    public struct ReefTimeout<Upstream: Publisher, Context: Scheduler>: Publisher {
        public typealias Output = Upstream.Output
        public typealias Failure = Upstream.Failure
        public let upstream: Upstream
        public let interval: Context.SchedulerTimeType.Stride
        public let scheduler: Context
        public let options: Context.SchedulerOptions?
        public let customError: (() -> Upstream.Failure)?

        public init(upstream: Upstream, interval: Context.SchedulerTimeType.Stride, scheduler: Context,
                    options: Context.SchedulerOptions?, customError: (() -> Publishers.ReefTimeout<Upstream, Context>.Failure)?) {
            self.upstream = upstream
            self.interval = interval
            self.scheduler = scheduler
            self.options = options
            self.customError = customError
        }

        public func receive<S: Subscriber>(subscriber: S) where S.Failure == Failure, S.Input == Output {
            upstream.subscribe(ReefTimeoutInner<S, Context>(subscriber, interval: interval, scheduler: scheduler,
                                                            options: options, customError: customError))
        }
    }
}

final class ReefTimeoutInner<Downstream: Subscriber, Context: Scheduler>: Subscriber, Subscription {
    typealias Input = Downstream.Input
    typealias Failure = Downstream.Failure
    private let lock = NSLock()
    private var downstream: Downstream?
    private var upstream: Subscription?
    private let interval: Context.SchedulerTimeType.Stride
    private let scheduler: Context
    private let options: Context.SchedulerOptions?
    private let customError: (() -> Failure)?
    private var generation = 0
    private var finished = false

    init(_ downstream: Downstream, interval: Context.SchedulerTimeType.Stride, scheduler: Context,
         options: Context.SchedulerOptions?, customError: (() -> Failure)?) {
        self.downstream = downstream
        self.interval = interval
        self.scheduler = scheduler
        self.options = options
        self.customError = customError
    }

    private func startTimer() {
        lock.lock(); generation += 1; let g = generation; lock.unlock()
        scheduler.schedule(after: scheduler.now.advanced(by: interval), tolerance: scheduler.minimumTolerance,
                           options: options) { [weak self] in self?.timedOut(g) }
    }

    private func timedOut(_ g: Int) {
        lock.lock()
        guard !finished, g == generation else { lock.unlock(); return }
        finished = true
        let up = upstream, down = downstream
        upstream = nil; downstream = nil
        lock.unlock()
        up?.cancel()
        if let customError { down?.receive(completion: .failure(customError())) }
        else { down?.receive(completion: .finished) }
    }

    func receive(subscription: Subscription) {
        lock.lock()
        guard upstream == nil, !finished else { lock.unlock(); subscription.cancel(); return }
        upstream = subscription
        lock.unlock()
        startTimer()
        scheduler.schedule(options: options) { [self] in
            lock.lock(); let down = finished ? nil : downstream; lock.unlock()
            down?.receive(subscription: self)
        }
    }

    func receive(_ input: Input) -> Subscribers.Demand {
        lock.lock(); let live = !finished; lock.unlock()
        guard live else { return .none }
        startTimer()
        scheduler.schedule(options: options) { [self] in
            lock.lock(); let down = finished ? nil : downstream, up = upstream; lock.unlock()
            if let demand = down?.receive(input), demand > .none { up?.request(demand) }
        }
        return .none
    }

    func receive(completion: Subscribers.Completion<Failure>) {
        scheduler.schedule(options: options) { [self] in
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            let down = downstream
            downstream = nil; upstream = nil
            lock.unlock()
            down?.receive(completion: completion)
        }
    }

    func request(_ demand: Subscribers.Demand) {
        lock.lock(); let up = upstream; lock.unlock()
        up?.request(demand)
    }

    func cancel() {
        lock.lock()
        finished = true
        let up = upstream
        upstream = nil; downstream = nil
        lock.unlock()
        up?.cancel()
    }
}

extension Publisher {
    public func timeout<S: Scheduler>(_ interval: S.SchedulerTimeType.Stride, scheduler: S, options: S.SchedulerOptions? = nil,
                                      customError: (() -> Failure)? = nil) -> Publishers.ReefTimeout<Self, S> {
        Publishers.ReefTimeout(upstream: self, interval: interval, scheduler: scheduler, options: options,
                               customError: customError)
    }
}
