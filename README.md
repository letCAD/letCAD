<div align="center">

<img src="docs/icon.svg" width="112" alt="letCAD icon">

# letCAD

**Code-first CAD in Swift.**<br>
Write a part the way you write a SwiftUI view, and get an exact solid to print or machine.<br>
Built on [Open CASCADE](https://github.com/Open-Cascade-SAS/OCCT), the open-source geometry kernel behind FreeCAD.

[![CI](https://github.com/letCAD/letCAD/actions/workflows/ci.yml/badge.svg)](https://github.com/letCAD/letCAD/actions/workflows/ci.yml)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-1c1d22?logo=apple&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-x86__64%20%7C%20arm64-1c1d22?logo=linux&logoColor=white)
![SwiftPM](https://img.shields.io/badge/SwiftPM-compatible-f2b400)
[![Documentation](https://img.shields.io/badge/docs-read-2f7de1)](https://swiftpackageindex.com/letCAD/letCAD/documentation)
[![MIT](https://img.shields.io/badge/licence-MIT-4c9a5b)](LICENSE)

<img src="docs/cube.gif" width="900" alt="A rounded cube in letCAD Studio: as the slider moves, the cube and the number in its Swift code change together">

</div>

```swift
import LetCAD

struct Cube: Solid {
    var side = 40     // 10...80
    var rounding = 6  // 0...15

    var body: some Solid {
        Box(side)
            .fillet(rounding)
            .color("#f2b500")
    }
}
```

## Why it's nice to write

- **Edges by what they are.** `.fillet(2, edges: .of("hole").at(.top))` still finds the hole's rim when the sizes change.
- **Sketches with rules.** Say `bend.tangent(to: tube)` or `lid.horizontal`, and a solver finds the points.
- **Real hardware.** Screws, nuts, magnets, bearings, batteries, servos, circuit boards and connectors come with holes that fit them.
- **Exact solids, not triangles.** A cylinder stays a true cylinder, whatever you cut from it.
- **Plain Swift.** Diff it, review it, test it: `#expect(Cube().build().issues.isEmpty)`.

A key cover takes 43 lines in letCAD and 132 in Onshape's FeatureScript: [see both](docs/FeatureScript.md).

## Examples

From two lines to a whole model. Click a picture for the full model, with sliders.

<table>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/cube"><img src="docs/examples/cube.png" alt="Rounded cube"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/cube">Rounded cube</a></b><br>a box, rounded</td>
<td>

```swift
Box(60)
    .fillet(8)
```

</td>
</tr>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/cube-in-box"><img src="docs/examples/cube-in-box.png" alt="Cube in a box"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/cube-in-box">Cube in a box</a></b><br>two parts, one around the other</td>
<td>

```swift
struct Cube: Solid {
    var body: some Solid { Box(80) }
}

struct Container: Solid {
    @PartsBuilder var content: Parts

    var body: some Solid {
        Box(content.size + 18)  // fits what is in it
            .hollow(wall: 8, open: .top)
        content.offset(z: 8)
    }
}

Container { Cube() }
```

</td>
</tr>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/battery-case"><img src="docs/examples/battery-case.png" alt="Battery case"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/battery-case">Battery case</a></b><br>the cap: stacked, cut and engraved</td>
<td>

```swift
Stack(.up) {
    Cylinder(r: 18.8, h: 6)  // slides into the cup
    Cylinder(r: 21, h: 20.9)
}
.cut(on: .bottom, depth: 24.9) { Circle(r: 17.6) }
.chamfer(0.8, edges: .top)
.cut(on: .top, depth: 0.6) {
    Text("D CELL", size: 8.5)
}
```

</td>
</tr>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/pen-cup"><img src="docs/examples/pen-cup.png" alt="Pen cup"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/pen-cup">Pen cup</a></b><br>a sketch, twisted on its way up</td>
<td>

```swift
let cup = Outline.regular(6, acrossFlats: 72)
    .fillet(9)

cup.extruded(h: 95, twist: 60)
    .adding { cup.offset(by: 3).extruded(h: 3) }
    .subtracting {
        cup.offset(by: -2)
            .extruded(h: 93, twist: 60 * 93 / 95)
            .rotated(60 * 3 / 95)
            .offset(z: 3)
    }
```

</td>
</tr>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/bottle"><img src="docs/examples/bottle.png" alt="Screw-top bottle"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/bottle">Screw-top bottle</a></b><br>the bottle: turned, hollowed and threaded</td>
<td>

```swift
let half = Outline(from: [0, 0],
    .line(to: [28, 0]), .line(to: [28, 102]),
    .curve([28, 117], [14, 113], to: [14, 124]),
    .line(to: [14, 140]), .line(to: [0, 140]))

Revolved(half)
    .fillet(6, edges: .bottom.and(.circles))
    .hollow(wall: 1.6, open: .top)
    .rotated(75)
    .threaded(core: 14, depth: 1.2, pitch: 3,
              from: 126, to: 138)
```

</td>
</tr>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/wrench"><img src="docs/examples/wrench.png" alt="Wrench"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/wrench">Wrench</a></b><br>sketches joined, then made thick</td>
<td>

```swift
let jaw = Circle(d: 23).at(x: -55)
let ring = Circle(d: 19).at(x: 55)
let nut = Outline.regular(6, acrossFlats: 10.2)

Rectangle(110, 11)
    .adding { jaw; ring }
    .fillet(8)
    .extruded(h: 4.2, both: true)
    .adding {
        jaw.extruded(h: 7, both: true)
        ring.extruded(h: 7, both: true)
    }
    .subtracting {
        nut.adding { Rectangle(20, 10.2).at(x: -10) }
            .extruded(h: 9, both: true)
            .rotated(15).offset(x: -55)
        nut.extruded(h: 9, both: true).offset(x: 55)
    }
```

</td>
</tr>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/controller"><img src="docs/examples/controller.png" alt="Controller box"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/controller">Controller box</a></b><br>the housing: standard screws and connectors</td>
<td>

```swift
let posts = Pattern.corners(62.4, 42.4)

Box(74, 54, 30)
    .fillet(3, edges: .vertical)
    .hollow(wall: 2, open: .top)
    .adding { Cylinder(d: 8.6, h: 30).at(posts) }
    .subtracting {
        Hole.insert(.m3).at(posts).offset(z: 30)
        Hole.clearance(.m5, depth: 2)
            .at(Pattern.row(2, spacing: 42)).offset(z: 2)
    }
    .cut(on: .front, from: .bottom) {
        USBC.cutout().at(y: 8)
    }
    .cut(on: .back, from: .bottom) {
        JST(.xh, pins: 4).cutout().at(y: 10)
    }
```

</td>
</tr>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/phone-stand"><img src="docs/examples/phone-stand.png" alt="Phone stand"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/phone-stand">Phone stand</a></b><br>drawn on a sloped face</td>
<td>

```swift
let front = Plane(at: [0, -16, 1],
                  facing: [0, -0.906, 0.423])
let back = Rectangle(70, 95).fillet(12)
    .at(y: 47.5).extruded(h: 4).placed(on: front)

back
    .extrude(onFace: .facing(front.normal), h: 15) {
        Rectangle(70, 4).at(y: -25.5)  // the shelf
    }
    .extrude(onFace: .facing(front.up).at(.front), h: 5) {
        Rectangle(70, 4).at(y: 5.5)  // and its lip
    }
    .adding {
        Rectangle(76, 80).fillet(12)
            .extruded(h: 6, scale: 0.95)
        for x in [-17.5, 17.5] {
            Circle(d: 9).at(x: x, y: 8).extruded(upTo: back)
        }
    }
```

</td>
</tr>
</table>

## Install

```swift
.package(url: "https://github.com/letCAD/letCAD.git", from: "0.2.0")
```

Add the product `LetCAD`, or `Parts` for the standard parts too. The first build downloads Open CASCADE, about 150 MB.

- **Mac**: it needs Xcode 26.
- **Linux**: it needs [Swift 6.3](https://www.swift.org/install/linux/) or later, on Ubuntu 22.04, Debian 12 or newer. Engraved text uses the fonts you have installed: `fonts-liberation` has the one that stands in for Helvetica.

## Learn more

- [Documentation](https://swiftpackageindex.com/letCAD/letCAD/documentation): three tutorials that build a model step by step, articles, and a page for every type.
- [Reference](docs/Reference.md): every shape, modifier, edge rule and standard part on one page.
- [letCAD Studio](https://github.com/letCAD/Studio), in the clip above: your model beside its code, with a slider for every size you mark.

## Credits

letCAD stands on two open-source projects:

- **Open CASCADE Technology**, the geometry kernel: [website](https://occt3d.com), [repository](https://github.com/Open-Cascade-SAS/OCCT).
- **OCCTSwift** by SecondMouseAU, which brings it to Swift: [website](https://secondmouseau.github.io/OCCTSwift/), [repository](https://github.com/SecondMouseAU/OCCTSwift). letCAD was first built on it, and its own `Kernel` keeps the names OCCTSwift gave these operations. The Open CASCADE that letCAD downloads is built with its scripts, in our [frozen copy](https://github.com/letCAD/OCCTSwift).

## Licence

letCAD is MIT. Open CASCADE, which it downloads and links, is LGPL 2.1 with an exception.
