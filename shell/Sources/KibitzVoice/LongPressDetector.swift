import Foundation

/// Pure state machine deciding long-press-vs-tap for one key, given a
/// configurable hold threshold -- the long-press-Fn counterpart to
/// `DoubleTapDetector`. Unlike a double-tap (a discrete, already-completed
/// event classifier), a long-press needs a real timer in the OS glue: this
/// type only decides *when* that timer should fire (`keyDown(at:)`'s
/// returned deadline) and *what it means* when it fires or the key is
/// released early (`deadlineReached()`/`keyUp(at:)`) -- callers feed it
/// timestamps one at a time, in order, with no real `Timer`/`CGEventTap`
/// involved.
public struct LongPressDetector {
    /// How long the key must be held down before it counts as a long-press.
    public let threshold: TimeInterval

    /// The key-down timestamp currently armed, waiting for either its
    /// deadline to fire or an early key-up -- `nil` once that resolves
    /// (deadline fired-and-consumed by `keyUp`, or an early release).
    private var armedSince: TimeInterval?

    /// Whether the long-press has actually started (the deadline fired
    /// while the key was still down) and is therefore active, awaiting a
    /// `keyUp` to stop it.
    private var isActive = false

    public init(threshold: TimeInterval) {
        self.threshold = threshold
    }

    /// Call on Fn key-down. Returns the deadline the OS-glue `Timer` should
    /// be scheduled against -- if the key is still down when that deadline
    /// arrives, call `deadlineReached()`.
    public mutating func keyDown(at timestamp: TimeInterval) -> TimeInterval {
        armedSince = timestamp
        isActive = false
        return timestamp + threshold
    }

    /// Call when the `Timer` scheduled against `keyDown`'s deadline
    /// actually fires. Returns whether listening should really start now:
    /// `false` if the key was already released before this fired (the
    /// pure detector can't cancel a real `Timer`, so the glue calls this
    /// unconditionally and trusts its answer).
    public mutating func deadlineReached() -> Bool {
        guard armedSince != nil else { return false }
        isActive = true
        return true
    }

    /// Call on Fn key-up, at `timestamp`. Returns whether an active
    /// long-press should stop (i.e. listening was actually started) --
    /// `false` if the key is released before the deadline ever fired, in
    /// which case nothing was started and there is nothing to stop.
    public mutating func keyUp(at timestamp: TimeInterval) -> Bool {
        defer {
            armedSince = nil
            isActive = false
        }
        return isActive
    }
}
