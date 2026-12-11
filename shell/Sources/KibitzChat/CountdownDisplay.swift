/// Ticket #28: formats the floating icon's visible countdown label. Pure
/// string formatting only; the real `NSTextField`/`NSPanel` rendering is
/// thin AppKit glue in `shell/Sources/kibitz/CountdownLabelPanel.swift`.
public enum CountdownDisplay {
    /// "Glance in N sec" -- shown while waiting for the next ambient glance.
    public static func glanceText(secondsRemaining: Int) -> String {
        "Glance in \(max(0, secondsRemaining)) sec"
    }

    /// "Cooldown for N sec" -- shown instead, while Cooldown is active.
    /// Same phrasing style as `glanceText`, per explicit user feedback
    /// (not "Cooldown: N sec").
    public static func cooldownText(secondsRemaining: Int) -> String {
        "Cooldown for \(max(0, secondsRemaining)) sec"
    }
}
