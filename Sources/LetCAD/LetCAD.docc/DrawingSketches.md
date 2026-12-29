# Drawing Sketches

Draw a flat shape, then make it a solid.

## Overview

``Rectangle``, ``Circle``, ``Slot``, ``Arch`` and ``Text`` are flat shapes. `extruded(h:)` gives one a height:

```swift
Rectangle(60, 40)
    .fillet(6)
    .subtracting {
        Circle(d: 5).at(x: 20)
        Circle(d: 5).at(x: -20)
    }
    .extruded(h: 4)
```

![A plate with round corners and two holes.](sketch-plate)

Sketches take the same words as solids: `adding`, `subtracting`, `intersecting`, `fillet` and
`chamfer`. `offset(by: -2)` moves every side 2 mm in, and `offset(by: 2)` moves it out.

### Round on top

``Arch`` stands on its base: straight sides `h` high, with a half circle on them. `h` is also the
height of the middle of the round, so an arch around a screw takes the screw's height:

```swift
Arch(17, h: 10)
    .subtracting { Circle(d: 5).at(y: 10) }
    .extruded(h: 20)
```

### Twist and taper

```swift
Outline.regular(6, acrossFlats: 40)
    .fillet(5)
    .extruded(h: 60, twist: 60)
```

![A hexagonal column, twisted.](sketch-twist)

`scale: 0.5` makes the top half the size of the bottom.

### Gears

``Gear`` draws the teeth, from their number and the `module`, which is their size. Two gears with the same module run together
when their middles are `distance(to:)` apart and a tooth of one points at a gap of the other:

```swift
let small = Gear(teeth: 18, module: 2), large = Gear(teeth: 36, module: 2)

small.extruded(h: 8)
large.rotated(180 + 360 / 36 / 2).extruded(h: 8)
    .offset(x: small.distance(to: large))
```

`play` makes each tooth thinner, so printed gears turn: it is 0.1 mm unless you say otherwise. `helix: 20` slants the teeth,
and the other gear then needs -20. A ring around a gear has a hole in the shape of one, with `inside: true`:

```swift
Circle(d: 82)
    .subtracting { Gear(teeth: 72, module: 1, inside: true) }
    .extruded(h: 10)
```

### Your own outline

``Outline`` goes from point to point, and closes itself:

```swift
Outline(from: [0, 0],
    .line(to: [30, 0]),
    .arc(through: [35, 5], to: [30, 10]),
    .line(to: [0, 10])
)
.extruded(h: 5)
```

A side is a `.line`, an `.arc`, a `.curve`, or a `.corner`, which is a point with a radius. When you
know how the sides relate but not where the points are, see <doc:SketchesFromRules>.

### Turn it

``Revolved`` turns half a section around the Z axis, like a lathe. x is the distance from the axis
and y the height:

```swift
Revolved(Outline([[0, 0], [15, 0], [15, 3], [4, 6], [4, 25], [10, 30], [0, 30]]))
```

![A turned stand: a round foot, a thin stem and a wide top.](sketch-revolved)

### Sweep it along a path

```swift
Swept(Circle(d: 3), along: .helix(radius: 10, pitch: 6, turns: 5))
```

![A coil spring.](sketch-swept)

`.lines(…)` goes straight from point to point and `.smooth(…)` curves through them.

### Join two

``Loft`` is a skin from one sketch to another:

```swift
Loft([(z: 0, profile: Rectangle(30, 30).fillet(3)), (z: 25, profile: Circle(d: 16))])
```

![A square base that becomes a circle at the top.](sketch-loft)
