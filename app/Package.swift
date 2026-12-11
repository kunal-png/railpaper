// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Railpaper",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        // everything testable without a window: art store, scheme paths, Aerial files, ride matching
        .target(name: "RailpaperCore"),
        .executableTarget(name: "Railpaper", dependencies: ["RailpaperCore", .product(name: "Sparkle", package: "Sparkle")],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        // `swift run railpaper-checks`: the test suite (XCTest/Testing need Xcode to run)
        .executableTarget(name: "railpaper-checks", dependencies: ["RailpaperCore"]),
    ]
)
