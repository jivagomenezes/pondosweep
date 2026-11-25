// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Espaco",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Espaco", targets: ["Espaco"])],
    targets: [
        .executableTarget(
            name: "Espaco",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
