// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Folders",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Folders", path: "Sources/Folders")
    ]
)
