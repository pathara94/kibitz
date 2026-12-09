import KibitzAllowlist

/// Whether an `AllowlistDecision` should trigger an actual capture call.
/// Pure and trivial by design — its only job is to give the "a blocked
/// focus change never triggers a capture" acceptance criterion a real,
/// tested assertion rather than code inspection alone.
public enum CaptureGate {
    public static func shouldCapture(for decision: AllowlistDecision) -> Bool {
        decision == .allowed
    }
}
