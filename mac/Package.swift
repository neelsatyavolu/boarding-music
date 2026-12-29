// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BoardingMusic",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")],
    targets: [
        .target(name: "BoardingCore"),
        .executableTarget(
            name: "BoardingMusic",
            dependencies: ["BoardingCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "BoardingCoreTests", dependencies: ["BoardingCore"]),
    ]
)
