// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PondoSweep",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "PondoSweep", targets: ["PondoSweep"])],
    targets: [
        .executableTarget(
            name: "PondoSweep",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
