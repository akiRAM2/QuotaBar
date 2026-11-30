// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QuotaBar",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "QuotaBar", targets: ["QuotaBar"])],
    targets: [
        .executableTarget(name: "QuotaBar", resources: [.copy("Resources")]),
        .testTarget(name: "QuotaBarTests", dependencies: ["QuotaBar"])
    ]
)
