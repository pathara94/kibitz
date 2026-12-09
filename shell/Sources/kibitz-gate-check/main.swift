import AppKit
import Foundation
import KibitzAllowlist

/// Thin, one-shot OS glue for the capture gate: reads the allowlist YAML,
/// detects the currently focused app via NSWorkspace and, if it's a known
/// browser, the active tab's URL via AppleScript (ADR 0003), then runs the
/// pure `AllowlistMatch` predicate and logs the decision. No screenshot is
/// taken here — this ticket only proves the gate decision itself.

/// Bundle IDs of the browsers this gate knows how to query, mapped to the
/// browser name used in the allowlist YAML's `browser:` field.
let knownBrowsers: [String: String] = [
    "com.google.Chrome": "chrome",
    "com.apple.Safari": "safari",
    "company.thebrowser.Browser": "arc",
]

/// Queries the given browser's active tab URL via `osascript`, per ADR 0003.
func activeTabURL(forBrowserBundleID bundleID: String) -> String? {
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
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = Pipe()

    let data: Data
    do {
        try process.run()
        // Read to EOF before waitUntilExit: osascript's stdout is only ever a
        // short URL today, but reading after waitUntilExit risks the classic
        // Process/Pipe deadlock if output ever exceeds the pipe buffer while
        // nothing is draining it.
        data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
    } catch {
        return nil
    }

    let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    return (output?.isEmpty == false) ? output : nil
}

let defaultAllowlistPath = NSHomeDirectory() + "/.kibitz/allowlist.yaml"
let allowlistPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultAllowlistPath

guard let yaml = try? String(contentsOfFile: allowlistPath, encoding: .utf8) else {
    print("kibitz-gate-check: could not read allowlist at \(allowlistPath)")
    exit(1)
}

let allowlist: [AllowlistEntry]
do {
    allowlist = try AllowlistParser.parse(yaml)
} catch {
    print("kibitz-gate-check: could not parse allowlist at \(allowlistPath): \(error)")
    exit(1)
}

guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
      let bundleID = frontmostApp.bundleIdentifier else {
    print("kibitz-gate-check: no frontmost app detected")
    exit(1)
}

let focus: Focus
if let browserName = knownBrowsers[bundleID], let url = activeTabURL(forBrowserBundleID: bundleID) {
    focus = .site(browser: browserName, url: url)
} else {
    focus = .app(bundleID: bundleID)
}

let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
let verdict = decision == .allowed ? "allowed" : "blocked"

switch focus {
case .app(let bundleID):
    print("\(verdict): app \(bundleID)")
case .site(let browser, let url):
    print("\(verdict): \(browser) \(url)")
}
