import Foundation

/// Thread-safe one-shot gate for a live provider session.
///
/// A failed WebSocket can surface through receive, keepalive, and audio-send
/// paths almost simultaneously. Recovery must start once, not three times.
final class ProviderConnectionFailureGate: @unchecked Sendable {
    private let lock = NSLock()
    private var hasReportedFailure = false

    func reset() {
        lock.withLock {
            hasReportedFailure = false
        }
    }

    @discardableResult
    func report(_ error: Error, to callback: ((Error) -> Void)?) -> Bool {
        let shouldReport = lock.withLock {
            guard !hasReportedFailure else { return false }
            hasReportedFailure = true
            return true
        }

        guard shouldReport else { return false }
        callback?(error)
        return true
    }
}
