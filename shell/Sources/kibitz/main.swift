import AppKit

/// kibitz (ticket #16): the unified Shell entry point, replacing
/// `kibitz-menubar`, `kibitz-glance-loop`, and `kibitz-voice-input` as
/// three separate processes. All the real wiring lives in `AppDelegate`.
///
/// A bare SPM executable (no .app bundle) has no WindowServer connection by
/// default; both ScreenCaptureKit and a real NSPanel need one.
/// `NSApplication.shared` plus `.run()` provides it. `.run()`'s own main
/// run loop is also what keeps the Fn-key `CGEventTap`'s run-loop source
/// (added via `CFRunLoopAddSource(CFRunLoopGetCurrent(), ...)` in
/// `FnKeyEventTap.start`) firing -- the same run loop, whether driven by
/// `NSApp.run()` or a bare `CFRunLoopRun()` as `kibitz-voice-input` used
/// to call directly.
let app = NSApplication.shared
app.setActivationPolicy(.accessory) // floating icon + chat bubble only, no Dock icon
// Top-level `main.swift` code runs on the main thread (process startup,
// before anything else), but isn't itself `@MainActor`-isolated as far as
// the compiler's static checking is concerned; `assumeIsolated` asserts
// what's already true at runtime so `AppDelegate`'s `@MainActor` init can
// be called here.
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
