// swift-tools-version: 6.1
import PackageDescription

// Swift 6.2 for Linux gives a solid with a `@PartsBuilder` a closure where its parts should be, and the model crashes
#if os(Linux) && !compiler(>=6.3)
#error("letCAD needs Swift 6.3 or later on Linux: https://www.swift.org/install/linux")
#endif

// Open Cascade 8.0.2, built ahead of time. Kept with our frozen copy of OCCTSwift, whose LETCAD.md
// says how it was built, with Open Cascade's source beside it
#if os(Linux)
let openCascade = Target.binaryTarget(
    name: "OCCT",
    url: "https://github.com/letCAD/OCCTSwift/releases/download/kernel-8.0.2-c2/OCCT-linux.artifactbundle.zip",
    checksum: "e9d9c7f61eecf1167f46d1a0cb72fd3200ef89f232cc782222248f60705ba489")
let cxxLibraries: [LinkerSetting] = ["stdc++", "m", "dl", "pthread"].map { .linkedLibrary($0) }
#else
let openCascade = Target.binaryTarget(
    name: "OCCT",
    url: "https://github.com/letCAD/OCCTSwift/releases/download/kernel-8.0.2-c2/OCCT.xcframework.zip",
    checksum: "0a01bb7911c2d8a3626af28f813a4d328fadb734e71d0f02f4e6280712d121a0")
let cxxLibraries: [LinkerSetting] = [.linkedLibrary("c++")]
#endif

let package = Package(
    name: "letCAD",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LetCAD", targets: ["LetCAD"]),
        .library(name: "Parts", targets: ["Parts"]),
        // the shapes under a solid, for what letCAD doesn't have
        .library(name: "Kernel", targets: ["Kernel"]),
    ],
    targets: [
        openCascade,
        // the only C++: what letCAD needs of Open Cascade, as C functions Swift can call
        .target(
            name: "KernelBridge", dependencies: ["OCCT"],
            cxxSettings: [.define("OCCT_NO_DEPRECATED")],
            linkerSettings: cxxLibraries),
        // the same in Swift: shapes, wires, faces, edges and files
        .target(name: "Kernel", dependencies: ["KernelBridge"]),
        // a declarative way to write the model, like SwiftUI
        .target(name: "LetCAD", dependencies: ["LetCADNumbers", "Kernel"]),
        // makes `let side = 34` a size, for files that import LetCAD
        .target(name: "LetCADNumbers"),
        // standard parts with their real sizes: screws, nuts, inserts, magnets, holes, bearings, batteries, servos, standoffs, circuit boards, extrusion, connectors
        .target(name: "Parts", dependencies: ["LetCAD"]),
        .testTarget(name: "LetCADTests", dependencies: ["LetCAD", "Kernel"]),
        .testTarget(name: "PartsTests", dependencies: ["Parts", "LetCAD", "Kernel"]),
    ],
    cxxLanguageStandard: .cxx17
)
