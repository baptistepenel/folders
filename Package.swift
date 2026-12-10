// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Folders",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Folders", path: "Sources/Folders", swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
