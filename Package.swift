// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Proofline",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Proofline", path: "Sources/Proofline")
    ],
    swiftLanguageModes: [.v5]
)
