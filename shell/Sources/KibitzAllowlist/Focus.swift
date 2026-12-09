/// What's currently focused, already reduced to plain values by the Shell's
/// OS glue (NSWorkspace for the app, AppleScript for the active tab's URL) —
/// this type itself never touches those APIs.
public enum Focus: Equatable {
    case app(bundleID: String)
    case site(browser: String, url: String)
}
