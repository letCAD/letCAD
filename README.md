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

## Examples

<table>
<tr>
<td align="center" width="33%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/bottle"><img src="docs/examples/bottle.png" alt="Screw-top bottle"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/bottle">Screw-top bottle</a></b><br><sub>revolved, threaded, engraved</sub></td>
<td align="center" width="33%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/wrench"><img src="docs/examples/wrench.png" alt="Wrench"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/wrench">Wrench</a></b><br><sub>one flat sketch, extruded</sub></td>
<td align="center" width="33%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/controller"><img src="docs/examples/controller.png" alt="Controller box"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/controller">Controller box</a></b><br><sub>screws, inserts and a 2020 rail</sub></td>
</tr>
<tr>
<td align="center" width="33%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/lsh20"><img src="docs/examples/lsh20.png" alt="Battery case"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/lsh20">Battery case</a></b><br><sub>checked for wall and clearance</sub></td>
<td align="center" width="33%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/pen-cup"><img src="docs/examples/pen-cup.png" alt="Pen cup"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/pen-cup">Pen cup</a></b><br><sub>a rounded hexagon, twisted</sub></td>
<td align="center" width="33%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/phone-stand"><img src="docs/examples/phone-stand.png" alt="Phone stand"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/phone-stand">Phone stand</a></b><br><sub>sketched on a sloped face</sub></td>
</tr>
</table>

## Install

```swift
.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")
```

Add the product `LetCAD`, or `LetCADParts` for the standard parts too. It needs Xcode 26, and the first build downloads OpenCascade, about 150 MB.

## See it live

[letCAD Studio](https://github.com/letCAD/Studio), in the screenshot, shows your model beside its code, with a slider for every size you mark. Its [examples](https://github.com/letCAD/Studio/tree/main/Examples), pictured above, are a good place to start.

## Learn more

The [reference](docs/Reference.md) has every shape, modifier, edge rule and standard part.

## Licence

MIT. OCCTSwift and OpenCascade are LGPL 2.1 with an exception.
