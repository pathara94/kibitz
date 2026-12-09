import AppKit
import Foundation
import ScreenCaptureKit

/// The real ScreenCaptureKit capture call behind a Glance's screenshot.
/// Originally written inline in `kibitz-glance-check`'s one-shot `main.swift`
/// (ticket #5); extracted here by ticket #8 so the new persistent
/// `kibitz-glance-loop` process can reuse it rather than fork a second,
/// inevitably-diverging copy. `kibitz-glance-check` now calls this same
/// type too — see that target's `main.swift`.
///
/// Thin OS glue, deliberately untested per this project's Testing Decisions
/// (same precedent as the AppleScript/NSWorkspace calls in `KibitzFocus`):
/// real `ScreenCaptureKit` and `CGWindowListCopyWindowInfo` calls are not
/// unit-tested here.
public enum GlanceCaptureError: Error {
    case noMatchingOnScreenWindow
    case pngEncodingFailed
}

public enum WindowCapture {
    /// Returns the `CGWindowID` of `bundleID`'s actually-frontmost on-screen
    /// window, using `CGWindowListCopyWindowInfo` — unlike
    /// `SCShareableContent.windows`, this is documented to return windows
    /// ordered front-to-back, so `.first` here is a real front-to-back pick
    /// rather than an arbitrary one. (Code review on ticket #5 caught that
    /// picking the first `SCShareableContent` match for a multi-window app
    /// isn't guaranteed to be the focused window.)
    static func frontmostOnScreenWindowID(forBundleID bundleID: String) -> CGWindowID? {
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

    /// Captures a single frame of the frontmost on-screen window belonging
    /// to `bundleID`, via ScreenCaptureKit's window-capture mode — per
    /// kibitz-v0-spec.md's Capture gate bullet, a Glance captures only the
    /// focused window's bounds, never the full display. Encodes the result
    /// as PNG.
    public static func captureFocusedWindowPNG(bundleID: String) async throws -> Data {
        guard let windowID = frontmostOnScreenWindowID(forBundleID: bundleID) else {
            throw GlanceCaptureError.noMatchingOnScreenWindow
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
            throw GlanceCaptureError.noMatchingOnScreenWindow
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        // window.frame is in points; scale to the owning display's native
        // pixel resolution so a Retina screen doesn't capture at half (or a
        // third) the real resolution. (Also caught by ticket #5's code
        // review.)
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
}
