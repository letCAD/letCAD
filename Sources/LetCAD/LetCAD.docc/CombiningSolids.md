# Combining Solids

Start from simple blocks, move them, and join or cut them.

## Overview

### Building blocks

```swift
Box(60)                    // a cube
Box(60, 40, 25)            // width, depth, height
Cylinder(d: 20, h: 30)     // d: is a diameter, r: a radius
Cone(d1: 20, d2: 8, h: 15) // from the bottom to the top
Sphere(d: 20)
```

Each is centred on the Z axis and stands on z = 0. Only the sphere is centred on the origin.

### Move and turn

```swift
Box(20, 10, 5).offset(x: 30, z: 5)
Box(20, 10, 5).rotated(45)              // around Z
Box(20, 10, 5).rotated(90, around: .x)
```

Turning is around the origin, so the order matters: a solid that is moved and then turned swings
around the origin.

### Join and cut

``Solid/adding(_:)`` joins solids, ``Solid/subtracting(_:)`` cuts them out, and
``Solid/intersecting(_:)`` keeps what they share:

```swift
Box(40, 40, 6)
    .adding { Cylinder(d: 20, h: 18) }
    .subtracting { Cylinder(d: 10, h: 18) }
```

![A square plate with a round boss and a hole through both.](combining-boss)

Solids written one after the other in a `body` are joined too.

### Stack

``Stack`` puts each solid against the one before, so you don't work out heights:

```swift
Stack(.up) {
    Cylinder(d: 33.3, h: 59.4)
    Cylinder(d: 8, h: 2.1)
}
```

![A battery: a large cylinder with a small one on top.](combining-stack)

It goes `.up`, `.down`, `.left`, `.right`, `.front` or `.back`. `spacing: 5` leaves room between.

### Repeat

``Solid/repeated(_:around:over:)-(Int,_,_)`` makes copies turned evenly around the Z axis:

```swift
Cylinder(d: 30, h: 10)
    .adding { Box(4, 4, 10).offset(x: 15).repeated(8) }
```

![A knob with eight ribs.](combining-repeat)

`for` and `if` work in every closure, as in SwiftUI:

```swift
Box(80, 20, 5)
    .subtracting {
        for i in 0..<4 {
            Cylinder(d: 6, h: 5).offset(x: i * 18 - 27)
        }
    }
```

### Hardware

The `LetCADParts` module has screws, nuts, inserts, bearings, extrusion and connectors in their
standard sizes, with holes that fit them.
