# letCAD

CAD models in plain Swift, written the way SwiftUI writes views. letCAD is a small declarative layer over [OCCTSwift](https://github.com/SecondMouseAU/OCCTSwift) (OpenCascade): solids are structs with a `body`, and they stack the way views do.

[letCAD Studio](https://github.com/letCAD/Studio) shows a model live, with a slider for every size you mark, and exports it as STL and STEP. letCAD doesn't need it: a model is a Swift package, and `swift run` or `swift test` can build it on their own.

```swift
import LetCAD

struct Battery: Solid {
    var body: some Solid {
        Stack(.up) {
            Cylinder(d: 33.3, h: 59.4)
            Cylinder(d: 8, h: 2.1)  // starts where the first one ends
        }
    }
}

Box(60, 40, 25)
    .rounded(3, edges: .vertical)
    .hollow(wall: 2, open: .top)
    .cut(on: .front, from: .bottom) {
        Slot(9, 3.5).at(y: 6)  // a USB-C port, through the front wall only
    }
```

## Use it

macOS 13 or later, Swift 6.2 (Xcode 26). In your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/letCAD/letCAD.git", branch: "main"),
],
targets: [
    .executableTarget(name: "cup", dependencies: [
        .product(name: "LetCAD", package: "letCAD"),
        .product(name: "LetCADParts", package: "letCAD"),  // standard screws, nuts, holes, bearings
    ])
]
```

The first build downloads OpenCascade, about 150 MB. letCAD Studio's [examples](https://github.com/letCAD/Studio/tree/main/Examples) are whole models to start from.

## What's in it

- **Building blocks** `Box`, `Cylinder`, `Cone` and `Sphere` are centred on the Z axis and stand on z = 0 (the sphere is centred on the origin). `d:` gives a diameter and `r:` a radius, like `Cylinder(d: 33.3, h: 59.4)`.
- **Your own outlines**: `Outline(from: [0, 0], .line(to:), .corner(_:r:), .arc(through:to:), .curve(_:_:to:))`, where a `.corner` is a point the sides turn round with a radius, `Outline(corners: [([0, 0], r: 2), …])` for straight sides with round corners, `Outline([points])` for straight sides, and `.regular(6, acrossFlats: 5.5)` for a nut. `Loft([(z: 0, outline: a), (z: 8, outline: b)])` is a smooth skin through several with the same segments, and `Loft([(z: 0, profile: Rectangle(20, 20)), (z: 15, profile: Circle(d: 12))])` one through any sketches.
- **Sketch, then extrude**: any profile stands up with `Extruded(Slot(20, 6), h: 3)`, or `Slot(20, 6).extruded(h: 3)` at the end of a chain. `twist: 90` turns it on the way up, in degrees over the whole height, counterclockwise, around the sketch's origin; `scale: 0.5` makes the top half the size; `both: true` puts half the height below z = 0. `Circle(d: 6).extruded(upTo: dome)` stops where it meets another solid, which must cover the whole sketch.
- **Sketches from sketches**: profiles take the same words as solids. `.adding { }`, `.subtracting { }` and `.intersecting { }` combine them, holes included, `.rounded(3)` and `.chamfered(1)` work on every corner, and `.offset(by: -2)` moves every side in, or out when it is positive (`sharp: true` keeps the corners sharp). Extruding, cutting, revolving and sweeping take the result:

  ```swift
  let plate = Rectangle(60, 40).rounded(6)
      .subtracting { Circle(d: 5).at(x: 20); Circle(d: 5).at(x: -20) }
  plate.extruded(h: 4)
  Outline.regular(6, acrossFlats: 40).rounded(5).extruded(h: 60, twist: 90)  // round it first: a twisted edge is a spiral, not .vertical
  ```
- **Outlines from rules**, like a CAD sketch: draw lines and arcs, say how they relate, and a solver works out every point. They join end to start in the order you make them, and the outline works anywhere an `Outline` does:

  ```swift
  Outline(mirroredAcross: .y) {  // the right half, from the axis back to it
      let tube = Arc("tube"), bend = Arc("bend"), lid = Line("lid")
      tube.start == [0, -r]; tube.center == .origin
      bend.tangent(to: tube)  // no kink, whatever radius that takes
      bend.end == [halfW, straight]; bend.endHeading == 90
      lid.horizontal; lid.end.x == 0
  }
  ```

  The rules are `.horizontal`, `.vertical`, `.parallel(to:)` and `.perpendicular(to:)` for a `Line`, `.tangent(to:)` where two meet, and any equation with `==` of lengths, points, headings in degrees, an `Arc`'s `radius`, `center` and `sweep`, or `distance(a, b)`. `Arc(r: 2)` has a fixed radius, `Arc()` bends as much as the rules need, either way. A rule decided twice, sizes nothing decides, and rules that can't all hold are named in the notes. A sketch solves in well under a millisecond, so sliders drive the rules.
- **Turned and swept**: `Revolved(halfSection)` turns a sketch drawn as x from the axis and y up around Z, like a lathe; `degrees:` for part of a turn. `Swept(outline, along: .lines(points))`, `.smooth(points)` or `.helix(radius:pitch:turns:)` sweeps a profile along a path, for rails, handles, gaskets and springs; `Swept(Circle(d: 2), along: …)` for a round one.
- **`Cable(through: points, d: 1.7)`** is a round wire with soft corners.
- **Lettering**: `Text("letCAD", size: 8, font: "Helvetica-Bold")` is a profile, so `.cut(on: .top, depth: 0.6) { Text(…) }` engraves it and `Extruded(Text(…), h: 1)` embosses it. Any font on the Mac, holes in letters included.
- **Bought parts**: `Imported("parts/pcb.step")` reads a STEP, IGES or STL file, relative to the Swift file that names it, once per change. Usually a `.ghost`. Its `.pieces` are the separate solids in it, each with the box around it (`min`, `max`), to make a case fit round the chips of a board; `Pieces(some)` shows a choice of them as one.
- **`.threaded(core:depth:pitch:from:to:)`** joins a right-handed 45° thread to a round core standing around Z. The turns are fixed to z = 0, so a screw and a hole drawn from the same height line up. OpenCascade often gets threads wrong without saying so, so each try is measured; turn the core (`.rotated(75)`) if a later cut would cross its seam.
- **`Stack(.up)`**, `.down`, `.left`, `.right`, `.front`, `.back`, with `spacing:`, places each solid against the one before, so positions follow the sizes. `Group` joins solids where they are. `if` and `for` work inside both.
- **Modifiers** `.offset(x:y:z:)`, `.rotated(_:around:)`, `.mirrored(_:)`, `.adding { }`, `.subtracting { }`, `.intersecting { }`. `.repeated(6)` is six copies turned evenly round the Z axis, and `.repeated(3, over: 180)` spreads them over half a turn, for a bar across the axis that makes two ribs each.
- **Edges by rule**: `.rounded(2)`, `.rounded(2, edges: .vertical)`, `.top`, `.front` (edges in that side of the bounding box), `.horizontal`, `.parallel(to: .x)`, `[.top, .bottom]` for either, `.top.excluding(.front)`, `.vertical.and(.front)`, `.straight`, `.circles`, `.curved`, `.longer(than:)`, `.shorter(than:)`, `.within(x:y:z:)`, or your own test. `.new` takes the edges the last boolean or `cut(on:)` made, such as a hole's rims, wherever the sizes move them. `.tagged("hole")` names a solid, and `.of("hole")` takes the edges along its surface however many steps later, wherever it is; `.at(.top)` after any rule keeps the edges furthest that way, so `.of("hole").at(.top)` is the hole's top rim even when the hole stops inside the solid. Edges that meet with different radii go in one step: `.rounded([(4, .vertical), (2, .top)])`, where an edge takes the first radius it matches; `.rounded(firstOf: [[…], […]])` tries other radii when OpenCascade fails on the first, and `.ifAny` after a rule drops the note when no edge matches. `.withoutSeams()` before it removes the lines between flush blocks.
- **Chamfers and drafts**: `.chamfered(1, edges: .top)` bevels at 45°, `.rounded(from: 1, to: 4, edges: …)` grows along each edge, `.drafted(2)` tilts the upright sides inward going up for moulding.
- **Sides**: `.hollow(wall:open:)` is OpenCascade's shelling. `.cut(on:from:depth:)` cuts `Rectangle`, `Circle` and `Slot` profiles through one side, drawn as you look at it, through the hollow's wall by default; `depth: 5` is 5 mm deep. `.extrude(on:from:h:)` is the opposite: it raises them from the side, `.extrude(on: .front, h: 1) { Text("letCAD") }`.
- **Planes and faces**: `.placed(on: Plane(at: [0, 0, 20], facing: [1, 0, 1]))` moves a solid from the ground onto a tilted plane. `.cut(onFace:depth:)` and `.extrude(onFace:h:)` draw on one flat face, from its middle, picked by what it is: `.sloped`, `.facing([1, 0, 1])`, `.on(.top)`, `.of("boss").at(.top)` for a tagged solid's, or your own test. The other way, `solid.section(z: 10)`, `solid.section(on: plane)` and `solid.outline(ofFace: .on(.top))` give a sketch from a solid, for a gasket or a sleeve that fits.
- **Roles**: `.part("cup")` names a part that is made, `.ghost("battery")` one that is only shown. `let shell = body.once()` makes a solid that several parts use only once.
- **Measuring**: `solid.volume`, `solid.size`, `a.gap(to: b)`, `a.overlap(with: b)`, `solid.walls(thinnerThan: 1.2)`, where the walls are thinner than that and how thin the thinnest is, and on a build `built.volume(of: "cup")`, `built.size(of:)`, `built.gap("cap", "battery")`, `built.clashes()`, every pair of parts that overlap, and `built.fits(within: 0.2)`, every pair that overlaps, touches or is nearer than 0.2 mm.
- **Geometry doesn't throw.** A step OpenCascade refuses is left out and reported in `issues`; a rounding that is too big is tried smaller first. Pass them to a Studio model's `notes` and the viewer shows them.
- **Both ways to OCCTSwift**: a raw `Shape` goes anywhere a solid does, `.applying { $0.something() }` runs any OCCTSwift operation, and `solid.shape` or `solid.build()` gives plain `Shape`s back.

`build()` gives the parts by name, ready for the `Assembly` that letCAD Studio shows:

```swift
let built = Group {
    cup.part("cup")
    enclosure.battery.ghost("battery")
}.build()
a.parts = built.printed
a.references = built.ghosts
a.notes += built.issues
```

## LetCADParts: standard parts with their real sizes

`LetCADParts` is a library of standard hardware written as LetCAD solids, so a model can import it like any SwiftPM product. Each part takes its sizes from the standard's tables, and the holes for it come from the same tables, so a screw, its hole and its nut always agree:

```swift
import LetCADParts

Box(60, 40, 12)
    .subtracting {
        Hole.counterbore(.m3, depth: 12).at(Pattern.corners(50, 30)).offset(z: 12)
        Bearing(.b608).seat(through: 5).offset(z: 12)
    }
SocketHeadScrew(.m3, length: 16).at(Pattern.corners(50, 30)).offset(z: 12 - 3).ghost("screws")  // seated in the bores, for the clearance checks
```

| | |
|---|---|
| Sizes | `Metric` M2 to M12: coarse pitch (ISO 261), tap drill, clearance holes close, normal and loose (ISO 273), `ScrewLength.longest(upTo:)` |
| Screws | `SocketHeadScrew` (ISO 4762), `ButtonHeadScrew` (ISO 7380-1), `CountersunkScrew` (ISO 10642), plain or with a real thread (`threaded: true`) |
| Nuts and washers | `HexNut` (ISO 4032, or thin ISO 4035), `Washer` (ISO 7089), `HeatSetInsert` (common tapered inserts, M2 to M8) |
| Holes | `Hole.clearance`, `.tap`, `.counterbore`, `.countersink`, `.insert`, `.nutTrap`, `.drilled`, placed with `.at(Pattern.corners / circle / row)`, `row(_:spacing:along: .y)` for a column |
| Bearings | `Bearing` (MR63 to 6202, with `seat(fit:through:)`), `LinearBearing` (LM6UU to LM12UU) |
| Extrusion | `Extrusion(.p2020 / .p2040 / .p2060 / .p2080, length:)`, slot 6, M5 bore |
| Connectors | `USBC.cutout()`, `.plugCutout()`, `.receptacle()`; `JST(.ph / .xh, pins:)` with `cutout()` and `header` |

Screws and holes start at z = 0, the surface they go into, and go down. A size a standard doesn't have, like an M2 button head, builds nothing and says so in the notes. A slider can choose the size: `// code2cad: 3, 4, 5 Screws: Size` over `var size: Double = 3`, then `Metric(size)`. `import LetCADParts` brings LetCAD with it.

## Licence

MIT. OCCTSwift and OpenCascade are LGPL 2.1 with an exception, see their repositories.
