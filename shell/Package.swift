// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "kibitz-shell",
    // v14 (not v13) because kibitz-glance-check's real capture uses
    // ScreenCaptureKit's SCScreenshotManager.captureImage, added in macOS 14.
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "KibitzIPC"),
        .target(name: "KibitzAllowlist"),
        .target(name: "KibitzFocus", dependencies: ["KibitzAllowlist"]),
        .target(name: "KibitzGlance", dependencies: ["KibitzAllowlist"]),
        .target(name: "KibitzVoice"),
        .target(name: "KibitzChat"),
        .target(name: "KibitzSettings"),
        .target(name: "KibitzIcon"),
        .executableTarget(name: "kibitz-shell", dependencies: ["KibitzIPC"]),
        .executableTarget(name: "kibitz-gate-check", dependencies: ["KibitzAllowlist", "KibitzFocus"]),
        .executableTarget(
            name: "kibitz-glance-check",
            dependencies: ["KibitzAllowlist", "KibitzFocus", "KibitzGlance", "KibitzIPC"]
        ),
        // The unified Shell app (ticket #16), replacing the former
        // kibitz-menubar/kibitz-glance-loop/kibitz-voice-input split.
        .executableTarget(
            name: "kibitz",
            dependencies: [
                "KibitzAllowlist", "KibitzFocus", "KibitzGlance", "KibitzIPC",
                "KibitzChat", "KibitzSettings", "KibitzVoice", "KibitzIcon",
            ]
        ),
        .testTarget(name: "KibitzIPCTests", dependencies: ["KibitzIPC"]),
        .testTarget(name: "KibitzAllowlistTests", dependencies: ["KibitzAllowlist"]),
        .testTarget(name: "KibitzGlanceTests", dependencies: ["KibitzGlance"]),
        .testTarget(name: "KibitzVoiceTests", dependencies: ["KibitzVoice"]),
        .testTarget(name: "KibitzChatTests", dependencies: ["KibitzChat"]),
        .testTarget(name: "KibitzSettingsTests", dependencies: ["KibitzSettings"]),
        .testTarget(name: "KibitzIconTests", dependencies: ["KibitzIcon"]),
    ]
)
