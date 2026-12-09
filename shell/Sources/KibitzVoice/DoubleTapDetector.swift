import Foundation

/// Pure state machine deciding double-tap vs. single-tap vs.
/// two-taps-too-far-apart for one key, given a configurable max gap between
/// the first tap's key-up and the second tap's key-down. Independent of any
/// real `CGEventTap` — callers feed it `KeyEvent`s one at a time, in order.
public struct DoubleTapDetector {
    /// The longest gap, in seconds, between the first tap's key-up and the
    /// second tap's key-down that still counts as a double-tap.
    public let maxGap: TimeInterval

    /// The key-up timestamp of a completed tap that is still eligible to be
    /// the first half of a double-tap, or `nil` if no such tap is pending.
    private var awaitingSecondTapSince: TimeInterval?

    /// Tolerance for floating-point drift when comparing a gap against
    /// `maxGap` (e.g. `0.4 - 0.1` is `0.30000000000000004` in `Double`,
    /// not exactly `0.3`) so a gap that is really exactly `maxGap` isn't
    /// spuriously rejected.
    private static let epsilon: TimeInterval = 1e-9

    public init(maxGap: TimeInterval) {
        self.maxGap = maxGap
    }

    /// Feed one event for this key, in chronological order. Returns `true`
    /// exactly on the event that completes a double-tap.
    public mutating func handle(_ event: KeyEvent) -> Bool {
        switch event.kind {
        case .down:
            if let since = awaitingSecondTapSince, event.timestamp - since <= maxGap + Self.epsilon {
                awaitingSecondTapSince = nil
                return true
            }
            awaitingSecondTapSince = nil
            return false
        case .up:
            awaitingSecondTapSince = event.timestamp
            return false
        }
    }
}
