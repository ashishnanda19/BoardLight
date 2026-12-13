import Foundation
import os

/// Runs blocking work on another thread and stops waiting for it after `seconds`, returning nil.
/// Work that has stalled can't be interrupted, so it is left to finish or not on its own.
func answer<T: Sendable>(within seconds: TimeInterval, from work: @escaping @Sendable () -> T) async -> T? {
    guard seconds > 0 else { return nil }
    return await withCheckedContinuation { continuation in
        let waiting = OSAllocatedUnfairLock<CheckedContinuation<T?, Never>?>(initialState: continuation)
        @Sendable func resume(_ value: T?) {
            let first = waiting.withLock { pending in
                defer { pending = nil }
                return pending
            }
            first?.resume(returning: value)
        }
        DispatchQueue.global(qos: .userInitiated).async { resume(work()) }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) { resume(nil) }
    }
}
