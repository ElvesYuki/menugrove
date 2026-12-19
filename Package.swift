// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MenuGrove",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "MenuGrove", targets: ["MenuGrove"])],
    targets: [
        .target(name: "GroveCore"),
        .executableTarget(name: "MenuGrove", dependencies: ["GroveCore"]),
        .testTarget(name: "GroveCoreTests", dependencies: ["GroveCore"]),
        .testTarget(name: "MenuGroveTests", dependencies: ["MenuGrove", "GroveCore"])
    ]
)
