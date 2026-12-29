# Getting Started

Add letCAD to a package, write a part and save it as a file you can print.

## Overview

A letCAD model is an ordinary Swift package. You need Xcode 26 on a Mac, or Swift 6.3 on Linux,
and the first build downloads OpenCascade, about 150 MB.

### Add the dependency

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "cube",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.2.0")],
    targets: [.target(name: "cube", dependencies: [.product(name: "LetCAD", package: "letCAD")])]
)
```

Use the product `Parts` instead for screws, nuts, bearings and connectors too. It brings
LetCAD with it.

### Write a part

A part is a struct that conforms to ``Solid``. Its `body` is made of other solids, as a SwiftUI
view is made of other views:

```swift
import LetCAD

struct Cube: Solid {
    let side = 60
    var edgeRounding = 8.0  // 2...20

    var body: some Solid {
        Box(side)
            .fillet(edgeRounding)
    }
}
```

### Look at it

Open the package's folder in [letCAD Studio](https://github.com/letCAD/Studio). It shows the cube
beside its code, with a slider for the rounding.

### Save it as a file

Studio exports STEP and STL. From your own code, `shape` gives the solid as a `Shape`, which the
`Kernel` product of the package can write:

```swift
import Foundation
import LetCAD
import Kernel

func export() throws {
    guard let shape = Cube().shape else { return }
    try Exporter.writeSTEP(shape: shape, to: URL(fileURLWithPath: "cube.step"))
    try Exporter.writeSTL(shape: shape, to: URL(fileURLWithPath: "cube.stl"))
}
```

## Next steps

- <doc:tutorials/LetCADTutorials> builds three models step by step.
- <doc:CombiningSolids> covers the building blocks and how they join.
- <doc:PlanningAPart> helps you choose how to build a shape.
- <doc:PuttingPartsTogether> is about models of several parts.
