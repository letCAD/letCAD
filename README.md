<div align="center">

<img src="docs/icon.svg" width="112" alt="letCAD icon">

# letCAD

**CAD in Swift, written like SwiftUI.** Move a slider and your code changes. Change the code and the part moves.

[![CI](https://github.com/letCAD/letCAD/actions/workflows/ci.yml/badge.svg)](https://github.com/letCAD/letCAD/actions/workflows/ci.yml)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-1c1d22?logo=apple&logoColor=white)
![SwiftPM](https://img.shields.io/badge/SwiftPM-compatible-f2b400)
[![MIT](https://img.shields.io/badge/licence-MIT-4c9a5b)](LICENSE)

<img src="docs/screenshot.png" width="900" alt="A wrench made with letCAD, open in letCAD Studio beside its code">

</div>

> **Early days.** letCAD runs on the Mac only, and its syntax may still change.

```swift
import LetCADParts

struct Case: Solid {
    var width = 60, depth = 40, height = 25

    var body: some Solid {
        Box(width, depth, height)
            .rounded(3, edges: .vertical)
            .hollow(wall: 2, open: .top)
            .cut(on: .front, from: .bottom) { USBC.cutout().at(y: 8) }
            .subtracting { Hole.clearance(.m3, depth: 2).at(Pattern.corners(44, 24)).offset(z: 2) }
    }
}
```

## What makes it letCAD

### Code and sliders are the same thing

```swift
var split = 0.7  // 0.3...0.9
```

That comment makes a slider in [letCAD Studio](https://github.com/letCAD/Studio). Let go of it and the new number is in your Swift file, ready to commit. Click the number in the code instead, and the slider and the model follow.

### You see it while you drag

Studio draws each step straight from your code, on the graphics card, before anything is built. That preview is approximate: threads, for one, are left out. The exact solid replaces it when it's ready.

### Exact solids, not triangles

<table>
<tr><th align="left">Your code</th><th align="left">The STEP file</th></tr>
<tr>
<td>

```swift
Cylinder(r: 21, h: 46.1)
    .hollow(wall: 2, open: .top)
```

</td>
<td>

```
CYLINDRICAL_SURFACE('',#32,21.);
CYLINDRICAL_SURFACE('',#134,19.);
```

</td>
</tr>
</table>

letCAD builds with [OpenCascade](https://github.com/SecondMouseAU/OCCTSwift), a CAD kernel, so a cylinder stays a true cylinder. Studio exports STEP for other CAD apps and machine shops, and STL for printing.

### Models that check themselves

```swift
// requirement: wall(cup, cap)
let thinnestWall = 1.0

// requirement: gap(battery / cap)
let batteryRoom = 0.4
```

Write what the design must meet next to the design. Studio measures it on the exact solids, along with every pair of parts that overlaps or sits too close. An overlap or a missed requirement fails `c2c build`, Studio's command line, so CI catches it too.

### Code that says what you mean

- **Edges by what they are.** `.rounded(2, edges: .of("hole").at(.top))` still finds the hole's rim when the sizes change. In Studio, ⌥-click an edge and it writes the rule for you.
- **Parts that fit what's inside.** `Container { Cube() }` measures its content, as a SwiftUI view does.
- **Sketches with rules.** Say `bend.tangent(to: tube)` or `lid.horizontal`, and a solver finds the points.
- **Standard parts included.** Screws, nuts, inserts, bearings, extrusion and connectors, with holes that fit them.
- **Plain Swift.** Diff it, review it, test it: `#expect(Case().build().issues.isEmpty)`.

A key cover takes 43 lines in letCAD and 132 in Onshape's FeatureScript: [see both](docs/FeatureScript.md).

## Examples

From two lines to a whole model. Click a picture for the full model, with sliders.

<table>
<tr>
<td align="center" width="42%"><a href="https://github.com/letCAD/Studio/tree/main/Examples/cube"><img src="docs/examples/cube.png" alt="Rounded cube"></a><br><b><a href="https://github.com/letCAD/Studio/tree/main/Examples/cube">Rounded cube</a></b><br>a box, rounded</td>
<td>

```swift
Box(60)
    .rounded(8)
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
.subtracting {
    Cylinder(r: 17.6, h: 25.9).offset(z: -1)
}
.chamfered(0.8, edges: .top)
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
    .rounded(9)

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
    .rounded(6, edges: .bottom.and(.circles))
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
    .rounded(8)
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
    .rounded(3, edges: .vertical)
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
let back = Rectangle(70, 95).rounded(12)
    .at(y: 47.5).extruded(h: 4).placed(on: front)

back
    .extrude(onFace: .facing(front.normal), h: 15) {
        Rectangle(70, 4).at(y: -25.5)  // the shelf
    }
    .extrude(onFace: .facing(front.up).at(.front), h: 5) {
        Rectangle(70, 4).at(y: 5.5)  // and its lip
    }
    .adding {
        Rectangle(76, 80).rounded(12)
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
.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")
```

Add the product `LetCAD`, or `LetCADParts` for the standard parts too. It needs Xcode 26, and the first build downloads OpenCascade, about 150 MB.

## See it live

[letCAD Studio](https://github.com/letCAD/Studio), in the screenshot, shows your model beside its code, with a slider for every size you mark. Its [examples](https://github.com/letCAD/Studio/tree/main/Examples), pictured above, are a good place to start.

## Learn more

The documentation has [three tutorials](Sources/LetCAD/LetCAD.docc/Tutorials) that build a model step by step, articles, and a page for every type. Open this package in Xcode and choose Product > Build Documentation.

The [reference](docs/Reference.md) has every shape, modifier, edge rule and standard part on one page.

## Licence

MIT. OCCTSwift and OpenCascade are LGPL 2.1 with an exception.
