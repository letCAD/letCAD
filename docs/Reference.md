# letCAD reference

Everything is in mm, Z is up, and the front is the side facing -Y. Back to the [README](../README.md).

**Whole numbers are sizes.** In a file that imports LetCAD, `let side = 34` is the same as `let side = 34.0`: a `Double`, and `35 / 2` is 17.5, not Swift's 17. Loops still count in `Int`, so `for i in 0..<count` works whichever way `count` was written, and a count can be used with a size: `.offset(x: i * side)`. Where Swift itself wants an `Int`, such as an index, write `let count: Int = 6`. To have Swift's own rule back in a file, add `private typealias IntegerLiteralType = Int` to it.

## LetCAD: solids

- **Building blocks** `Box`, `Cylinder`, `Cone` and `Sphere` are centred on the Z axis and stand on z = 0 (the sphere is centred on the origin). `d:` gives a diameter and `r:` a radius, like `Cylinder(d: 34, h: 59)`.
- **Your own outlines**: `Outline(from: [0, 0], .line(to:), .corner(_:r:), .arc(through:to:), .curve(_:_:to:))`, where a `.corner` is a point the sides turn round with a radius, `Outline(corners: [([0, 0], r: 2), …])` for straight sides with round corners, `Outline([points])` for straight sides, and `.regular(6, acrossFlats: 5.5)` for a nut. `Loft([(z: 0, outline: a), (z: 8, outline: b)])` is a smooth skin through several with the same segments, and `Loft([(z: 0, profile: Rectangle(20, 20)), (z: 15, profile: Circle(d: 12))])` one through any sketches.
- **Sketch, then extrude**: any profile stands up with `Extruded(Slot(20, 6), h: 3)`, or `Slot(20, 6).extruded(h: 3)` at the end of a chain. `twist: 90` turns it on the way up, in degrees over the whole height, counterclockwise, around the sketch's origin; `scale: 0.5` makes the top half the size; `both: true` puts half the height below z = 0. `Circle(d: 6).extruded(upTo: dome)` stops where it meets another solid, which must cover the whole sketch.
- **Gears**: `Gear(teeth: 28, module: 2)` is a sketch of one, with the usual 20° involute teeth, one of them along x. `.extruded(h: 12, helix: 20)` slants them, and the gear it runs with needs -20. Gears of the same module run together `a.distance(to: b)` apart. `play: 0.1` is how much thinner each tooth is, `inside: true` makes it the hole of a ring to subtract, and `only: -2...2` leaves out the teeth that never meet another, counted from the one along x. `pitch`, `outer` and `root` are its diameters.
- **Sketches from sketches**: profiles take the same words as solids. `.adding { }`, `.subtracting { }` and `.intersecting { }` combine them, holes included, `.fillet(3)` and `.chamfer(1)` work on every corner, and `.offset(by: -2)` moves every side in, or out when it is positive (`sharp: true` keeps the corners sharp). Extruding, cutting, revolving and sweeping take the result:

  ```swift
  let plate = Rectangle(60, 40).fillet(6)
      .subtracting { Circle(d: 5).at(x: 20); Circle(d: 5).at(x: -20) }
  plate.extruded(h: 4)
  Outline.regular(6, acrossFlats: 40).fillet(5).extruded(h: 60, twist: 90)  // round it first: a twisted edge is a spiral, not .vertical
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
- **Lettering**: `Text("letCAD", size: 8, font: "Helvetica-Bold")` is a profile, so `.cut(on: .top, depth: 0.6) { Text(…) }` engraves it and `Extruded(Text(…), h: 1)` embosses it. Any installed font, holes in letters included.
- **Bought parts**: `Imported("parts/pcb.step")` reads a STEP, IGES or STL file, relative to the Swift file that names it, once per change. Usually a `.ghost`. Its `.pieces` are the separate solids in it, each with the box around it (`min`, `max`), to make a case fit round the chips of a board; `Pieces(some)` shows a choice of them as one.
- **`.threaded(core:depth:pitch:from:to:)`** joins a right-handed 45° thread to a round core standing around Z. The turns are fixed to z = 0, so a screw and a hole drawn from the same height line up. OpenCascade often gets threads wrong without saying so, so each try is measured; turn the core (`.rotated(75)`) if a later cut would cross its seam.
- **`Stack(.up)`**, `.down`, `.left`, `.right`, `.front`, `.back`, with `spacing:`, places each solid against the one before, so positions follow the sizes. `Group` joins solids where they are. `if` and `for` work inside both.
- **Modifiers** `.offset(x:y:z:)` (`.up(5)` and `.down(5)` are short for `z: 5` and `z: -5`), `.rotated(_:around:)`, `.mirrored(_:)`, `.adding { }`, `.subtracting { }`, `.intersecting { }`. `.repeated(6)` is six copies turned evenly round the Z axis, and `.repeated(3, over: 180)` spreads them over half a turn, for a bar across the axis that makes two ribs each.
- **Edges by rule**: `.fillet(2)`, up to half the width for a round end, `.fillet(2, edges: .vertical)`, `.top`, `.front` (edges in that side of the bounding box), `.horizontal`, `.parallel(to: .x)`, `[.top, .bottom]` for either, `.top.excluding(.front)`, `.vertical.and(.front)`, `.straight`, `.circles`, `.curved`, `.longer(than:)`, `.shorter(than:)`, `.within(x:y:z:)`, or your own test. `.new` takes the edges the last boolean or `cut(on:)` made, such as a hole's rims, wherever the sizes move them. `.tagged("hole")` names a solid, and `.of("hole")` takes the edges along its surface however many steps later, wherever it is; `.at(.top)` after any rule keeps the edges furthest that way, so `.of("hole").at(.top)` is the hole's top rim even when the hole stops inside the solid. Edges that meet with different radii go in one step: `.fillet([(4, .vertical), (2, .top)])`, where an edge takes the first radius it matches; `.fillet(firstOf: [[…], […]])` tries other radii when OpenCascade fails on the first, and `.ifAny` after a rule drops the note when no edge matches. `.withoutSeams()` before it removes the lines between flush blocks.
- **Chamfers and drafts**: `.chamfer(1, edges: .top)` bevels at 45°, `.fillet(from: 2, to: 6, edges: …)` changes along each edge, from left to right, front to back and bottom to top, `from: 1, through: 6, to: 1` is widest in the middle, `toward: .left` goes that way across all the edges together, for ones that meet and for round rims, and `.fillet([(at: 0, r: 1), (at: 0.2, r: 6), (at: 1, r: 1)], edges: …)` puts the radii at places of your own, `.drafted(2)` tilts the upright sides inward going up for moulding.
- **Sides**: `.hollow(wall:open:)` is OpenCascade's shelling. `.cut(on:from:start:depth:)` cuts `Rectangle`, `Circle`, `Slot` and `Arch` profiles through one side, drawn as you look at it, through the hollow's wall by default; `depth: 5` is 5 mm deep, and `start: 3` leaves the first 3 mm whole and measures the depth from there. `Arch(11, h: 8)` stands on its base, straight for 8 mm and then half a circle. `Countersink(d: 3.4, head: 7.12)` is a hole with a 90° cone at the surface, for cuts only: `Countersink(.m3)` with `import Parts`. `.extrude(on:from:h:)` is the opposite: it raises them from the side, `.extrude(on: .front, h: 1) { Text("letCAD") }`.
- **Holes**: `.hole(5, on: .top)` is a round hole in the middle of a side, `at: (10, 0)` puts it elsewhere, `at: (10, 0), (-10, 0)` makes two, and `at: .corners(50, 30)`, `.circle(6, d: 40)`, `.row(3, spacing: 15)` or `.grid(4, 2, spacing: 8)` a pattern. `from:` and `depth:` are those of `cut`: through the hollow's wall by default, or through everything when there isn't one, `depth: 12` for 12 mm from the surface, `depth: .all` through everything. The bottom is flat, and `tip: 118` adds a drill's cone below the depth. With `import Parts`, `.hole(.m3, on: .top, head: .countersunk)` fits a screw, or `.socket` or `.button`, and `fit: .close` or `.loose`.
- **Planes and faces**: `.placed(on: Plane(at: [0, 0, 20], facing: [1, 0, 1]))` moves a solid from the ground onto a tilted plane. `.cut(onFace:depth:)` and `.extrude(onFace:h:)` draw on one flat face, from its middle, picked by what it is: `.sloped`, `.facing([1, 0, 1])`, `.on(.top)`, `.of("boss").at(.top)` for a tagged solid's, or your own test. The other way, `solid.section(z: 10)`, `solid.section(on: plane)` and `solid.outline(ofFace: .on(.top))` give a sketch from a solid, for a gasket or a sleeve that fits.
- **Roles**: `.part("cup")` names a part that is made, `.ghost("battery")` one that is only shown. `build(draft: true)` leaves out threads, for a quick look, and `build(only: ["cup"])` builds only those parts of an assembly. `let shell = body.once()` makes a solid that several parts use only once.
- **Assemblies**: several parts put together, written like a part: `struct CubeInBox: Assembly { var body: some Assembly { … } }`. Each solid in its body is a part of its own, named after its struct, `PhoneStand` giving `phone-stand`, with its own colour; `.part("name")` names it otherwise, and `.ghost()` shows one that is bought. A part describes only itself, standing where it likes, and the assembly puts it in place: `Cap(…).offset(z: cup.height)`. Sizes that parts share are the assembly's own, and it passes them on: `Cup(radius: battery.radius + clearance)`. It can also give `notes` and `info` for the viewer. letCAD Studio opens an assembly, or a single part, as it is.
- **Containers**: a part around others takes them as content, as a SwiftUI view does: `@PartsBuilder var content: Parts` in the struct, then `Container { Cube() }`. `content.size` is the box around what is inside, so `Box(content.size + 2 * wall)` fits anything, and writing `content.offset(z: wall)` in the body places it. The content stays separate parts, not joined to the container. `content.isEmpty` tells when there is none, as in `Container {}`.
- **Colours**: `let color = "#e8994a"` in a struct is the colour of the part it becomes, in letCAD Studio, whose colour picker writes back to that line, and in the STEP it writes for CAD. Without one it is `.automatic`, left to the viewer. A struct's colour covers all of its body but the named parts inside that have their own, and ghosts. It is a value like any other: with `var color = "#e8994a"`, `Lid(color: "#c8553d")` makes one lid red, and `var color: Color { thick ? "#c8553d" : "#e8994a" }` follows a size. For a shape without a struct, `.color("#5b8ec4")` colours the part it becomes and the parts in it that have no colour yet, so one written further in wins, as in SwiftUI; a struct's `color` is over the ones in its body. `.part("lid", color: 0xe8994a)` sets it for one part, over all of these, and `solid.partColors()` lists them.
- **Materials**: `let material = Material.petg` in a struct, or `.material(.petg)` on a solid, says what a part is made of, for letCAD Studio's tests of how far parts bend; the shape stays the same. Ready ones: `.pla`, `.petg`, `.abs`, `.asa`, `.nylonPA12`, `.polycarbonate`, `.aluminium6061` and `.stainlessSteel304`; `.custom(stiffness: 2000)`, in MPa, is one of your own.
- **Measuring**: `solid.volume`, `solid.size`, `a.gap(to: b)`, `a.overlap(with: b)`, `solid.walls(thinnerThan: 1.2)`, where the walls are thinner than that and how thin the thinnest is, and on a build `built.volume(of: "cup")`, `built.size(of:)`, `built.gap("cap", "battery")`, `built.clashes()`, every pair of parts that overlap, and `built.fits(within: 0.2)`, every pair that overlaps, touches or is nearer than 0.2 mm.
- **Geometry doesn't throw.** A step OpenCascade refuses is left out and reported in `issues`; a rounding that is too big is tried smaller first. letCAD Studio shows them.
- **Both ways to the Kernel**: with `import Kernel`, a raw `Shape` goes anywhere a solid does, `.applying { $0.something() }` runs any of its operations, and `solid.shape` or `solid.build()` gives plain `Shape`s back.

`build()` gives the parts of an assembly by name, as plain `Shape`s, for tests and tools of your own. letCAD Studio does it for you:

```swift
let built = CubeInBox().build()
built.printed  // the parts that are made: container and cube
built.ghosts   // the ones that are only shown
built["cube"]?.volume
built.issues   // what went wrong
```

## Parts: standard parts with their real sizes

`Parts` is a library of standard hardware written as LetCAD solids, so a model can import it like any SwiftPM product. Each part takes its sizes from the standard's tables, or from a datasheet, and the holes for it come from the same tables, so a screw, its hole and its nut always agree:

```swift
import Parts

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
| Screws for plastic | `SelfTappingScrew(.d3, length: 10)`, 2, 2.6 and 3 mm, with a socket head. `Hole.pilot(.d3)` is for the thread to bite into, `Hole.clearance(.d3)` and `Hole.counterbore(.d3)` for the part it passes through. Makers' heads differ, so measure yours |
| Nuts and washers | `HexNut` (ISO 4032, or thin ISO 4035), `Washer` (ISO 7089), `HeatSetInsert` (common tapered inserts, M2 to M8, or `.m3, style: .wide` for the M3 x 5 x 4 one) |
| Magnets | `Magnet(d: 6, h: 2)`, any round size, with `Hole.magnet(d: 6, h: 2)` for its pocket |
| Standoffs | `Standoff(.m3, height: 20)`, hex with a thread in each end, M2 to M5 (Würth Elektronik), or `stud: 6` for a thread that sticks out below |
| Holes | `Hole.clearance`, `.tap`, `.counterbore`, `.countersink`, `.insert`, `.nutTrap`, `.drilled`, with `tip: 118` for a drill's cone at the bottom, placed with `.at(Pattern.corners / circle / row / grid)`, `row(_:spacing:along: .y)` for a column. For a screw to pass, `.hole(.m3, on: .top, head: .countersunk)` is shorter. Without `depth:`, each goes straight in a cut, which gives the depth and the side: `.cut(on: .bottom) { Hole.counterbore(.m3).at(x: 12) }`. An insert and a magnet keep their own depth there. `Countersink(.m3)` is short for `Hole.countersink(.m3)` in a cut |
| Bearings | `Bearing` (MR63 to 6202, with `seat(fit:through:)`), `LinearBearing` (LM6UU to LM12UU) |
| Batteries | `Battery(.aa)`: AAA, AA, C, D (IEC 60086-2), 18650, 21700, CR2016, CR2025, CR2032 and LR44, plus side up, with `seat(fit:depth:)` |
| Servos | `Servo(.mg90s)`: SG90, MG90S, MG996R and HS-422, with `cutout(clearance:)`, the points of its `screws`, and `horn` for the two micro ones. Its shaft is on the Z axis and its tabs rest on z = 0. Copies differ by a few tenths, so measure yours |
| Circuit boards | `CircuitBoard(.raspberryPi5)`: Raspberry Pi 3 to 5, Zero and Pico, Arduino Uno and Nano, Espressif's ESP32 DevKitC and Seeed's XIAO, with their plugs, chips and pins. `posts(height:)` are the posts to screw it on, `holes` the points of its screw holes. The ESP32 and the XIAO have none |
| Extrusion | `Extrusion(.p2020 / .p2040 / .p2060 / .p2080, length:)`, slot 6, M5 bore |
| Connectors | `USBC.cutout()`, `.plugCutout()`, `.receptacle()`; `JST(.ph / .xh, pins:)` with `cutout()` and `header` |

Screws and holes start at z = 0, the surface they go into, and go down. A size a standard doesn't have, like an M2 button head, builds nothing and says so in the notes. A slider can choose the size: `var size = 3  // 3, 4, 5`, then `Metric(size)`. `import Parts` brings LetCAD with it.
