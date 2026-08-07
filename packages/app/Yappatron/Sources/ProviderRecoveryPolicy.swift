import Foundation

/// Bounded reconnect timing for a cloud transcription provider.
///
/// Attempt one is immediate. Later attempts back off so a temporary network
/// interruption heals without turning Yappatron into a tight retry loop.
struct ProviderRecoveryPolicy: Equatable {
    let delaysNanoseconds: [UInt64]

    static let production = ProviderRecoveryPolicy(
        delaysNanoseconds: [
            0,
            500_000_000,
            1_000_000_000,
            2_000_000_000,
            4_000_000_000,
            8_000_000_000,
        ]
    )

    var maximumAttempts: Int {
        delaysNanoseconds.count
    }

    func delayNanoseconds(forAttempt attempt: Int) -> UInt64? {
        guard attempt >= 1, attempt <= delaysNanoseconds.count else { return nil }
        return delaysNanoseconds[attempt - 1]
    }
}
