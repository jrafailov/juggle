// swift-tools-version:6.0
import PackageDescription

// With only the Command Line Tools installed (no Xcode), Swift Testing lives here and SwiftPM
// doesn't add it to the search paths on its own.
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let cltLibs = "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

let package = Package(
    name: "Juggle",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Juggle", path: "Sources/Juggle"),
        .testTarget(
            name: "JuggleTests",
            dependencies: ["Juggle"],
            path: "Tests/JuggleTests",
            swiftSettings: [.unsafeFlags(["-F", cltFrameworks])],
            linkerSettings: [.unsafeFlags(["-F", cltFrameworks, "-framework", "Testing",
                                           "-Xlinker", "-rpath", "-Xlinker", cltFrameworks,
                                           "-Xlinker", "-rpath", "-Xlinker", cltLibs])]
        ),
    ],
    swiftLanguageModes: [.v5]
)
