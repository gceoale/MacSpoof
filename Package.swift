// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WiFiChanger",
    // macOS 14 is the floor anyway: airport(8) is gone and CoreWLAN scanning
    // requires Location from 14 on.
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "WiFiChanger", path: "Sources/WiFiChanger")
    ]
)
