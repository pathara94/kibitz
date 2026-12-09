import AppKit
import Foundation
import KibitzAllowlist

/// Shared OS glue for reducing the real desktop's current focus to a `Focus`
/// value: `NSWorkspace` for the frontmost app, AppleScript (ADR 0003) for a
/// known browser's active tab URL. Shared by `kibitz-gate-check` (one-shot
/// CLI) and `kibitz-menubar` (persistent polling) so the two never drift on
/// which browsers/sites they know how to detect. Thin, one-shot-per-call OS
/// glue — not unit-tested, consistent with this project's precedent (see
/// `kibitz-gate-check`'s original main.swift).
public enum FocusDetection {
    /// Bundle IDs of the browsers this gate knows how to query, mapped to the
    /// browser name used in the allowlist YAML's `browser:` field.
    public static let knownBrowsers: [String: String] = [
        "com.google.Chrome": "chrome",
        "com.apple.Safari": "safari",
        "company.thebrowser.Browser": "arc",
    ]

    /// Queries the given browser's active tab URL via `osascript`, per ADR 0003.
    public static func activeTabURL(forBrowserBundleID bundleID: String) -> String? {
        let script: String
        switch bundleID {
        case "com.google.Chrome":
            script = "tell application \"Google Chrome\" to get URL of active tab of front window"
        case "com.apple.Safari":
            script = "tell application \"Safari\" to get URL of current tab of front window"
        case "company.thebrowser.Browser":
            script = "tell application \"Arc\" to get URL of active tab of front window"
        default:
            return nil
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let data: Data
        do {
            try process.run()
            // Read both pipes to EOF before waitUntilExit: osascript's stdout
            // is only ever a short URL today, but reading after
            // waitUntilExit risks the classic Process/Pipe deadlock if
            // output (stdout *or* stderr, e.g. a verbose Automation-denied
            // error) ever exceeds the pipe buffer while nothing drains it —
            // a risk that matters more here than in a one-shot CLI, since
            // kibitz-menubar hits this path on every poll for the life of
            // the process.
            data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            _ = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
        } catch {
            return nil
        }

        let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (output?.isEmpty == false) ? output : nil
    }

    /// Reduces the currently frontmost app (and, for known browsers, its
    /// active tab URL) to a `Focus` value. `nil` when no frontmost app is
    /// detected.
    public static func currentFocus() -> Focus? {
        guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontmostApp.bundleIdentifier else {
            return nil
        }
        if let browserName = knownBrowsers[bundleID], let url = activeTabURL(forBrowserBundleID: bundleID) {
            return .site(browser: browserName, url: url)
        }
        return .app(bundleID: bundleID)
    }
}
