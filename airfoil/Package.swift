// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "airfoil-hud",
    platforms: [.macOS(.v26)],
    targets: [.executableTarget(name: "airfoil-hud")]
)
