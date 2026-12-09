import Foundation

/// Tracks the last-committed value of some `Equatable` type and reports
/// whether a newly-polled value differs from it -- the shared "poll
/// `Settings`, detect a changed field, act only on change" shape this
/// ticket's settings-propagation design needs wherever a Shell process
/// polls the shared settings file (`kibitz-glance-loop`'s cooldown-duration
/// forwarding is the one user of this type; see its doc comment there for
/// why `kibitz-voice-input`'s mic-activation-mode tracking does *not* also
/// go through this -- that site's "last mode" is simultaneously the
/// dispatch state the whole controller needs anyway, not a value kept
/// *only* to detect a change, so routing it through here would add
/// indirection without removing any actual duplication).
///
/// Deliberately two-step (`hasChanged` then `commit`) rather than one
/// `hasChanged(andCommit:)` call: a caller whose action for a detected
/// change can fail (e.g. a network send) needs to decide for itself
/// whether to commit the new value -- committing unconditionally would
/// silently stop retrying a change whose action keeps failing.
public struct ChangeDetector<Value: Equatable> {
    private var lastCommitted: Value?

    public init() {}

    /// Whether `newValue` differs from the last value passed to `commit`.
    /// `nil`'s mismatch against any real value means the very first call
    /// always reports a change, so the first poll after startup
    /// establishes a baseline (e.g. synchronizing the Brain to whatever
    /// is already in the settings file) rather than being skipped.
    public func hasChanged(to newValue: Value) -> Bool {
        lastCommitted != newValue
    }

    /// Records `value` as the new baseline `hasChanged` compares against.
    /// Call this once the caller's action for the detected change has
    /// actually succeeded.
    public mutating func commit(_ value: Value) {
        lastCommitted = value
    }
}
