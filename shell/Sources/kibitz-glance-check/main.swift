import AppKit
import Foundation
import ScreenCaptureKit

import KibitzAllowlist
import KibitzGlance
import KibitzIPC

/// Thin, one-shot OS glue wiring the capture gate (ticket #3) to a real
/// screenshot and the Brain socket (ticket #2): detects the currently
/// focused app/site exactly like `kibitz-gate-check`, runs the pure
/// `AllowlistMatch`/`CaptureGate` seams to decide, and — only when
/// allowed — captures the focused window via ScreenCaptureKit, builds the
/// `glance` message via `GlanceMessage`, and sends it to the Brain. On
/// `.blocked`, this does nothing further: no capture call is ever made.
///
/// A one-shot "check once and send if allowed" tool, matching
/// `kibitz-gate-check`'s existing pattern — a continuous watch loop that
/// re-runs this on a timer/focus-change is future integration work (the
/// Brain's glance-interval timer per kibitz-v0-spec.md), not this ticket's
/// scope.

enum GlanceCaptureError: Error {
    case noMatchingOnScreenWindow
    case pngEncodingFailed
}

/// Bundle IDs of the browsers this gate knows how to query, mapped to the
/// browser name used in the allowlist YAML's `browser:` field. Mirrors
/// `kibitz-gate-check`'s table.
let knownBrowsers: [String: String] = [
    "com.google.Chrome": "chrome",
    "com.apple.Safari": "safari",
    "company.thebrowser.Browser": "arc",
]

/// Queries the given browser's active tab URL via `osascript`, per ADR 0003.
/// Identical to `kibitz-gate-check`'s helper — duplicated rather than shared
/// because both are thin, untested OS glue (per this project's Testing
/// Decisions), and a one-shot CLI isn't worth a shared library target for.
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
        data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
    } catch {
        return nil
    }

    let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    return (output?.isEmpty == false) ? output : nil
}

/// Returns the `CGWindowID` of `bundleID`'s actually-frontmost on-screen
/// window, using `CGWindowListCopyWindowInfo` — unlike
/// `SCShareableContent.windows`, this is documented to return windows
/// ordered front-to-back, so `.first` here is a real front-to-back pick
/// rather than an arbitrary one. (Code review caught that picking the first
/// `SCShareableContent` match for a multi-window app isn't guaranteed to be
/// the focused window.)
func frontmostOnScreenWindowID(forBundleID bundleID: String) -> CGWindowID? {
    guard let infoList = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
    ) as? [[String: Any]] else {
        return nil
    }
    for info in infoList {
        guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
              let app = NSRunningApplication(processIdentifier: ownerPID),
              app.bundleIdentifier == bundleID,
              let windowID = info[kCGWindowNumber as String] as? CGWindowID
        else { continue }
        return windowID
    }
    return nil
}

/// Captures a single frame of the frontmost on-screen window belonging to
/// `bundleID`, via ScreenCaptureKit's window-capture mode — per
/// kibitz-v0-spec.md's Capture gate bullet, a Glance captures only the
/// focused window's bounds, never the full display. Encodes the result as
/// PNG. Thin OS glue, deliberately untested per this project's Testing
/// Decisions (same precedent as the AppleScript/NSWorkspace calls above).
func captureFocusedWindowPNG(bundleID: String) async throws -> Data {
    guard let windowID = frontmostOnScreenWindowID(forBundleID: bundleID) else {
        throw GlanceCaptureError.noMatchingOnScreenWindow
    }
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
        throw GlanceCaptureError.noMatchingOnScreenWindow
    }

    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = SCStreamConfiguration()
    // window.frame is in points; scale to the owning display's native pixel
    // resolution so a Retina screen doesn't capture at half (or a third)
    // the real resolution. (Also caught by code review.)
    let scale = NSScreen.screens.first { $0.frame.intersects(window.frame) }?.backingScaleFactor ?? 1
    config.width = max(1, Int(window.frame.width * scale))
    config.height = max(1, Int(window.frame.height * scale))
    config.showsCursor = false

    let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

    let bitmap = NSBitmapImageRep(cgImage: cgImage)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw GlanceCaptureError.pngEncodingFailed
    }
    return png
}

func connectWithRetry(path: String, maxAttempts: Int = 20) -> NDJSONConnection? {
    var attempt = 0
    while true {
        attempt += 1
        if let connection = try? Client.connect(path: path) {
            return connection
        }
        if attempt >= maxAttempts {
            return nil
        }
        Thread.sleep(forTimeInterval: 0.25)
    }
}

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

guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
      let bundleID = frontmostApp.bundleIdentifier else {
    print("kibitz-glance-check: no frontmost app detected")
    exit(1)
}

let focus: Focus
if let browserName = knownBrowsers[bundleID], let url = activeTabURL(forBrowserBundleID: bundleID) {
    focus = .site(browser: browserName, url: url)
} else {
    focus = .app(bundleID: bundleID)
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
    imageData = try await captureFocusedWindowPNG(bundleID: bundleID)
} catch {
    print("kibitz-glance-check: capture failed: \(error)")
    exit(1)
}

guard let connection = connectWithRetry(path: socketPath) else {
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
