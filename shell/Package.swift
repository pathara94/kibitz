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
        .executableTarget(name: "kibitz-shell", dependencies: ["KibitzIPC"]),
        .executableTarget(name: "kibitz-gate-check", dependencies: ["KibitzAllowlist"]),
        .testTarget(name: "KibitzIPCTests", dependencies: ["KibitzIPC"]),
        .testTarget(name: "KibitzAllowlistTests", dependencies: ["KibitzAllowlist"]),
        .target(name: "KibitzGlance", dependencies: ["KibitzAllowlist"]),
        .executableTarget(name: "kibitz-glance-check", dependencies: ["KibitzAllowlist", "KibitzGlance", "KibitzIPC"]),
        .testTarget(name: "KibitzGlanceTests", dependencies: ["KibitzGlance"]),
    ]
)
