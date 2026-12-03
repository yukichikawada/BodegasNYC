#if DEBUG
import Foundation

/// Whether the failing fixture photo still fails, read from `URLProtocol`
/// instances on any thread and opened once by the viewer's Retry.
nonisolated final class PhotoRetryGate: @unchecked Sendable {
    private let lock = NSLock()
    private var failing: Bool

    init(failing: Bool) {
        self.failing = failing
    }

    var isFailing: Bool {
        lock.withLock { failing }
    }

    func open() {
        lock.withLock { failing = false }
    }
}

/// Counts requests across `URLProtocol` instances (which start on any
/// thread): the first `failures` calls to `nextFails()` return true.
nonisolated final class RequestBudget: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: Int

    init(failures: Int) {
        remaining = failures
    }

    func nextFails() -> Bool {
        lock.withLock {
            guard remaining > 0 else { return false }
            remaining -= 1
            return true
        }
    }
}
#endif
