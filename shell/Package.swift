// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "kibitz-shell",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "KibitzIPC"),
        .executableTarget(name: "kibitz-shell", dependencies: ["KibitzIPC"]),
        .testTarget(name: "KibitzIPCTests", dependencies: ["KibitzIPC"]),
    ]
)
