// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "adi-oracle",
    targets: [
        .executableTarget(
            name: "ADIOracle",
            path: "Sources/ADIOracle"
        )
    ]
)
