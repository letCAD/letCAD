# Working on a Side

Hollow a solid, and cut or raise shapes on its sides.

## Overview

### Hollow it

```swift
Box(60, 40, 25)
    .hollow(wall: 2, open: .top)
```

![An open box with thin walls.](sides-hollow)

`open: [.top, .front]` opens two sides. Without `open:`, the room inside is closed.

### Cut through a side

``Solid/cut(on:from:start:depth:_:)`` draws on a side as you look at it, x to the right and y up:

```swift
Box(60, 40, 25)
    .hollow(wall: 2, open: .top)
    .cut(on: .front, from: .bottom) {
        Slot(9, 3.5).at(y: 8)
    }
```

![The box with a slot in its front.](sides-cut)

`from: .bottom` measures from the bottom of the side instead of its middle. After a `hollow`, the
cut goes through the wall and stops there. Give a `depth:` to stop sooner, for lettering:

```swift
Box(60, 40, 10)
    .cut(on: .top, depth: 0.6) { Text("letCAD", size: 10) }
```

### Make a hole

`hole` makes a round hole in the middle of a side. `at:` puts it elsewhere, x to the right and y up
like a cut, or makes several:

```swift
Box(60, 40, 10)
    .hole(8, on: .top)
    .hole(3, on: .front, at: (-20, 0), (20, 0), depth: 12)
    .hole(3.4, on: .top, at: .corners(50, 30))
```

Without a `depth:` it goes through the wall of a hollow, or through everything when there isn't one.
A number is measured from the surface, and `.all` always goes through everything. The bottom is flat.
`tip: 118` adds the cone a drill leaves, below the depth.

With `import Parts` it takes the size of a screw, and makes room for its head:

```swift
Box(60, 40, 10)
    .hole(.m3, on: .top, at: .corners(50, 30), head: .countersunk)
```

`head:` can also be `.socket` or `.button`.

### Countersink a screw

``Countersink`` is a hole that opens in a cone at the surface, so the screw's head ends flush with it.
With `import Parts` it takes the screw's size:

```swift
Box(40, 20, 6)
    .cut(on: .bottom, from: .top) { Countersink(.m3).at(y: -5) }
```

The cone opens on the side you cut, whichever it is. Without `Parts`, give the diameters of the hole
and of the cone: `Countersink(d: 3.4, head: 7.12)`.

The other holes in `Parts` go in a cut too, written without their depth:

```swift
Box(40, 20, 8)
    .cut(on: .bottom) {
        Hole.counterbore(.m3).at(x: 12)
        Hole.nutTrap(.m3).at(x: -12)
    }
```

### Cut below the surface

`start:` leaves that much of the side whole. The cut begins behind it, and `depth:` is measured from
there. This makes a pocket for a nut that slides in from below, behind 3 mm of plastic:

```swift
Box(30, 20, 20)
    .cut(on: .back, from: .bottom, start: 3, depth: 4) {
        Rectangle(8, 14).at(y: 7)
    }
```

### Raise from a side

```swift
Box(60, 40, 10)
    .extrude(on: .top, h: 1) { Text("letCAD", size: 10) }
```

![A plate with raised lettering.](sides-text)

### Draw on a sloped face

`cut(onFace:)` and `extrude(onFace:)` draw from the middle of one flat face, picked by a rule from
``Faces``:

```swift
Box(40, 40, 20)
    .chamfer(12, edges: .top.and(.front))
    .extrude(onFace: .sloped, h: 6) { Circle(d: 8) }
```

![A block with a sloped front, and a round peg on the slope.](sides-sloped)

### Place on a plane

``Plane`` is a place to stand something. What stood on z = 0 stands on the plane:

```swift
Cylinder(d: 10, h: 20)
    .placed(on: Plane(at: [0, 0, 20], facing: [1, 0, 1]))
```
