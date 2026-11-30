// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "ScouterCore"),
    .testTarget(name: "ScouterCoreTests", dependencies: ["ScouterCore"]),
]

// The menu bar app needs AppKit; on Linux only the pure core is built and tested.
#if os(macOS)
targets.append(.executableTarget(name: "Scouter", dependencies: ["ScouterCore"]))
#endif

let package = Package(
    name: "Scouter",
    platforms: [.macOS(.v13)],
    targets: targets
)
