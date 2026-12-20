// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MenuGrove",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "MenuGrove", targets: ["MenuGrove"])],
    targets: [
        .target(name: "GroveCore"),
        // Sparkle 2.11.0, pinned to the official SwiftPM release checksum.
        .binaryTarget(name: "Sparkle",
                      url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
                      checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
        .executableTarget(name: "MenuGrove", dependencies: ["GroveCore", "Sparkle"],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "GroveCoreTests", dependencies: ["GroveCore"]),
        .testTarget(name: "MenuGroveTests", dependencies: ["MenuGrove", "GroveCore"])
    ]
)
