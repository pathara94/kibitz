import AppKit
import Foundation

import KibitzAllowlist
import KibitzFocus
import KibitzGlance
import KibitzIPC

/// Thin, one-shot OS glue wiring the capture gate (ticket #3) to a real
/// screenshot and the Brain socket (ticket #2): detects the currently
/// focused app/site via the shared `KibitzFocus.FocusDetection` (also used
/// by `kibitz-menubar`), runs the pure `AllowlistMatch`/`CaptureGate` seams
/// to decide, and — only when allowed — captures the focused window via
/// `KibitzGlance.WindowCapture` (also used by the persistent
/// `kibitz-glance-loop`, ticket #8), builds the `glance` message via
/// `GlanceMessage`, and sends it to the Brain. On `.blocked`, this does
/// nothing further: no capture call is ever made.
///
/// A one-shot "check once and send if allowed" tool, matching
/// `kibitz-gate-check`'s existing pattern. `kibitz-glance-loop` (ticket #8)
/// is the persistent process that repeats this on a timer; this target is
/// left as-is for ad hoc manual checks during development.

// A bare SPM executable (no .app bundle) has no WindowServer connection by
// default; ScreenCaptureKit's image-rendering path needs one, or it crashes
// with a CGS_REQUIRE_INIT assertion. Touching `NSApplication.shared` opens
// that connection without presenting any UI (no `.activate()`/run loop).
_ = NSApplication.shared

let defaultAllowlistPath = NSHomeDirectory() + "/.kibitz/allowlist.yaml"
let defaultSocketPath = NSHomeDirectory() + "/.kibitz/run/kibitz.sock"
let allowlistPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultAllowlistPath
let socketPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : defaultSocketPath

guard let yaml = try? String(contentsOfFile: allowlistPath, encoding: .utf8) else {
    print("kibitz-glance-check: could not read allowlist at \(allowlistPath)")
    exit(1)
}

let allowlist: [AllowlistEntry]
do {
    allowlist = try AllowlistParser.parse(yaml)
} catch {
    print("kibitz-glance-check: could not parse allowlist at \(allowlistPath): \(error)")
    exit(1)
}

guard let (focus, bundleIDToCapture) = FocusDetection.currentFocusWithBundleID() else {
    print("kibitz-glance-check: no frontmost app detected")
    exit(1)
}

let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)

switch focus {
case .app(let bundleID):
    print("\(decision == .allowed ? "allowed" : "blocked"): app \(bundleID)")
case .site(let browser, let url):
    print("\(decision == .allowed ? "allowed" : "blocked"): \(browser) \(url)")
}

guard CaptureGate.shouldCapture(for: decision) else {
    // Blocked: no capture call is ever made, full stop.
    exit(0)
}

let imageData: Data
do {
    imageData = try await WindowCapture.captureFocusedWindowPNG(bundleID: bundleIDToCapture)
} catch {
    print("kibitz-glance-check: capture failed: \(error)")
    exit(1)
}

guard let connection = Client.connectWithRetry(path: socketPath) else {
    print("kibitz-glance-check: could not reach Brain at \(socketPath)")
    exit(1)
}

do {
    let message = GlanceMessage.build(focus: focus, imageData: imageData)
    try connection.send(message)
    print("kibitz-glance-check: sent glance (\(imageData.count) bytes) to Brain")
} catch {
    print("kibitz-glance-check: failed to send glance to Brain: \(error)")
    exit(1)
}
