// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "kibitz-shell",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "KibitzIPC"),
        .target(name: "KibitzAllowlist"),
        .target(name: "KibitzFocus", dependencies: ["KibitzAllowlist"]),
        .executableTarget(name: "kibitz-shell", dependencies: ["KibitzIPC"]),
        .executableTarget(name: "kibitz-gate-check", dependencies: ["KibitzAllowlist", "KibitzFocus"]),
        .executableTarget(name: "kibitz-menubar", dependencies: ["KibitzAllowlist", "KibitzFocus"]),
        .testTarget(name: "KibitzIPCTests", dependencies: ["KibitzIPC"]),
        .testTarget(name: "KibitzAllowlistTests", dependencies: ["KibitzAllowlist"]),
    ]
)
