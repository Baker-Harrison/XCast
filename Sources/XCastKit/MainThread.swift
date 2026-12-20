import Foundation
import os
import Synchronization

public extension String {
    init(nulTerminated chars: [CChar]) {
        self.init(decoding: chars.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

public enum Signpost {
    private static let signposter = OSSignposter(subsystem: "app.xcast", category: "performance")

    @discardableResult
    public static func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let state = signposter.beginInterval(name)
        defer { signposter.endInterval(name, state) }
        return try body()
    }
}

@MainActor
public enum MainThread {
    public static func repeating(every interval: TimeInterval, tolerance: TimeInterval = 0, firstFire: Date? = nil,
                                 _ action: @escaping @MainActor () -> Void) -> Timer {
        schedule(Timer(fire: firstFire ?? Date().addingTimeInterval(interval), interval: interval, repeats: true,
                       block: block(MainAction(action))), tolerance: tolerance)
    }

    public static func once(after delay: TimeInterval, tolerance: TimeInterval = 0,
                            _ action: @escaping @MainActor () -> Void) -> Timer {
        schedule(Timer(fire: Date().addingTimeInterval(delay), interval: 0, repeats: false,
                       block: block(MainAction(action))), tolerance: tolerance)
    }

    public static func observe(_ name: Notification.Name, object: AnyObject? = nil, in center: NotificationCenter = .default,
                               _ handler: @escaping @MainActor () -> Void) -> NSObjectProtocol {
        observe(name, object: object, in: center, extract: { _ in true }) { _ in handler() }
    }

    public static func observe<Value: Sendable>(_ name: Notification.Name, object: AnyObject? = nil,
                                                in center: NotificationCenter = .default,
                                                extract: @escaping @Sendable (Notification) -> Value,
                                                _ handler: @escaping @MainActor (Value) -> Void) -> NSObjectProtocol {
        let box = MainValueHandler(handler)
        return center.addObserver(forName: name, object: object, queue: .main) { note in
            let value = extract(note)
            MainActor.assumeIsolated { box.run(value) }
        }
    }

    @discardableResult
    public static func after(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        let box = MainAction(action)
        return Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { box.run() }
        }
    }

    public static func next(_ action: @escaping @MainActor () -> Void) {
        let box = MainAction(action)
        Task { @MainActor in box.run() }
    }

    public nonisolated static func blockingOnMain<T: Sendable>(_ body: @MainActor () -> T) -> T {
        DispatchQueue.main.sync { MainActor.assumeIsolated(body) }
    }

    public nonisolated static func blockingOnMain<T: Sendable>(timeout: TimeInterval, fallback: T,
                                                               _ body: @escaping @MainActor @Sendable () -> T) -> T {
        let result = Mutex<T?>(nil), done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            let value = MainActor.assumeIsolated(body)
            result.withLock { $0 = value }; done.signal()
        }
        return done.wait(timeout: .now() + timeout) == .success ? (result.withLock { $0 } ?? fallback) : fallback
    }

    public nonisolated static func fromAnyThread(_ body: @escaping @MainActor @Sendable () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated(body) }
    }

    public nonisolated static func fromMainRunLoop<T: Sendable>(_ body: @MainActor () -> T) -> T { MainActor.assumeIsolated(body) }

    private static func schedule(_ timer: Timer, tolerance: TimeInterval) -> Timer {
        timer.tolerance = tolerance; RunLoop.main.add(timer, forMode: .common); return timer
    }

    private static func block(_ action: MainAction) -> @Sendable (Timer) -> Void {
        { _ in MainActor.assumeIsolated { action.run() } }
    }
}

@MainActor private final class MainAction { let run: @MainActor () -> Void; init(_ run: @escaping @MainActor () -> Void) { self.run = run } }
@MainActor private final class MainValueHandler<Value: Sendable> { let run: @MainActor (Value) -> Void; init(_ run: @escaping @MainActor (Value) -> Void) { self.run = run } }
