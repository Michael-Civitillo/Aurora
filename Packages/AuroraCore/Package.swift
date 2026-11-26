// swift-tools-version: 6.0
import PackageDescription

// AuroraCore holds everything that does not need a screen: models, feed clients,
// and the logic behind the home board. It builds on macOS, iOS and Linux, so its
// tests run anywhere and the `aurora` command can exercise the live feeds from a terminal.
let package = Package(
    name: "AuroraCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AuroraCore", targets: ["AuroraCore"]),
        .executable(name: "aurora", targets: ["aurora"]),
    ],
    targets: [
        .target(name: "AuroraCore"),
        .executableTarget(name: "aurora", dependencies: ["AuroraCore"]),
        .testTarget(
            name: "AuroraCoreTests",
            dependencies: ["AuroraCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
