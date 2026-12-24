// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "letCAD",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LetCAD", targets: ["LetCAD"]),
        .library(name: "Parts", targets: ["Parts"]),
    ],
    dependencies: [
        // our frozen copy of OCCTSwift 4.0.2, so its download can't disappear: its LETCAD.md says what differs
        .package(url: "https://github.com/letCAD/OCCTSwift.git", exact: "4.0.2-letcad.1")
    ],
    targets: [
        // a declarative way to write the model, like SwiftUI. It uses OCCTSwift only
        .target(name: "LetCAD", dependencies: ["LetCADNumbers", .product(name: "OCCTSwift", package: "OCCTSwift")]),
        // makes `let side = 34` a size, for files that import LetCAD
        .target(name: "LetCADNumbers"),
        // standard parts with their real sizes: screws, nuts, inserts, holes, bearings, extrusion, connectors
        .target(name: "Parts", dependencies: ["LetCAD"]),
        .testTarget(name: "LetCADTests", dependencies: ["LetCAD", .product(name: "OCCTSwift", package: "OCCTSwift")]),
        .testTarget(name: "PartsTests", dependencies: ["Parts", "LetCAD", .product(name: "OCCTSwift", package: "OCCTSwift")]),
    ]
)
