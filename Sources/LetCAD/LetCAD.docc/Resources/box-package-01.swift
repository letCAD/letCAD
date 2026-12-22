// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "cube",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")],
    targets: [
        .target(name: "cube", dependencies: [.product(name: "LetCAD", package: "letCAD")]),
        .testTarget(name: "cubeTests", dependencies: ["cube"]),
    ]
)
