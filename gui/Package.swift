// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WineLauncher",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "WineLauncher"),
        .testTarget(name: "WineLauncherTests", dependencies: ["WineLauncher"])
    ]
)
