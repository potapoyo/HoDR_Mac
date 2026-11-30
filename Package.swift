// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DriveViewer",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "DriveViewer", targets: ["DriveViewer"])],
    targets: [
        .executableTarget(name: "DriveViewer"),
        .testTarget(name: "DriveViewerTests", dependencies: ["DriveViewer"])
    ]
)
