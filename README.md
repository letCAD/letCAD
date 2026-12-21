<div align="center">

<img src="docs/icon.svg" width="112" alt="letCAD icon">

# letCAD

**CAD in Swift, written like SwiftUI.** Real solids out, ready to print.

[![CI](https://github.com/letCAD/letCAD/actions/workflows/ci.yml/badge.svg)](https://github.com/letCAD/letCAD/actions/workflows/ci.yml)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-1c1d22?logo=apple&logoColor=white)
![SwiftPM](https://img.shields.io/badge/SwiftPM-compatible-f2b400)
[![MIT](https://img.shields.io/badge/licence-MIT-4c9a5b)](LICENSE)

<img src="docs/screenshot.png" width="900" alt="A wrench made with letCAD, open in letCAD Studio beside its code">

</div>

```swift
import LetCADParts

struct Case: Solid {
    var width = 60.0, depth = 40.0, height = 25.0

    var body: some Solid {
        Box(width, depth, height)
            .rounded(3, edges: .vertical)
            .hollow(wall: 2, open: .top)
            .cut(on: .front, from: .bottom) { USBC.cutout().at(y: 8) }
            .subtracting { Hole.clearance(.m3, depth: 2).at(Pattern.corners(44, 24)).offset(z: 2) }
    }
}
```

- **Says what it is.** `Stack(.up)`, `.rounded(3, edges: .vertical)`, `.cut(on: .front)`: no corner coordinates to work out.
- **Real geometry.** [OpenCascade](https://github.com/SecondMouseAU/OCCTSwift) solids with fillets, threads, lofts, sweeps and lettering, exported as STEP or STL.
- **Sketches with constraints.** Say how lines and arcs relate, and a solver finds the points.
- **Standard parts included.** Screws, nuts, inserts, bearings, extrusion and connectors, with holes that fit them.
- **Plain Swift.** Diff it, review it, test it: `#expect(Case().volume > 0)`.

## Install

```swift
.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")
```

Add the product `LetCAD`, or `LetCADParts` for the standard parts too. It needs Xcode 26, and the first build downloads OpenCascade, about 150 MB.

## See it live

[letCAD Studio](https://github.com/letCAD/Studio), in the screenshot, shows your model beside its code, with a slider for every size you mark. Start from one of its [examples](https://github.com/letCAD/Studio/tree/main/Examples).

## Learn more

The [reference](docs/Reference.md) has every shape, modifier, edge rule and standard part.

## Licence

MIT. OCCTSwift and OpenCascade are LGPL 2.1 with an exception.
