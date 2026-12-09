import Foundation
import KibitzAllowlist
import KibitzFocus

/// Thin, one-shot OS glue for the capture gate: reads the allowlist YAML,
/// detects the currently focused app via NSWorkspace and, if it's a known
/// browser, the active tab's URL via AppleScript (ADR 0003) — via the shared
/// `KibitzFocus.FocusDetection` (also used by `kibitz-menubar`, ticket #6) —
/// then runs the pure `AllowlistMatch` predicate and logs the decision. No
/// screenshot is taken here — this ticket only proves the gate decision
/// itself.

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

guard let focus = FocusDetection.currentFocus() else {
    print("kibitz-gate-check: no frontmost app detected")
    exit(1)
}

let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
let verdict = decision == .allowed ? "allowed" : "blocked"

switch focus {
case .app(let bundleID):
    print("\(verdict): app \(bundleID)")
case .site(let browser, let url):
    print("\(verdict): \(browser) \(url)")
}
