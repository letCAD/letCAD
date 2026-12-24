// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "board-case",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.1.0")],
    targets: [
        .target(name: "boardcase", dependencies: [.product(name: "Parts", package: "letCAD")]),
    ]
)
