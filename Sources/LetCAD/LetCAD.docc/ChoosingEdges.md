# Choosing Edges

Say which edges to round by what they are, so the choice holds when sizes change.

## Overview

``Solid/fillet(_:edges:file:line:)`` and ``Solid/chamfer(_:edges:file:line:)`` take every edge,
or the ones a rule picks. The rules are in ``Edges``:

```swift
Box(60).fillet(8)
Box(60).fillet(8, edges: .vertical)
Box(60).chamfer(3, edges: .top)
```

![A cube with only its upright edges round.](cube-vertical)

### By where they are

`.top`, `.bottom`, `.front`, `.back`, `.left` and `.right` are the edges in that side of the solid.
`.vertical`, `.horizontal` and `.parallel(to: .x)` go by direction.

### By what they are

`.straight`, `.circles`, `.curved`, `.longer(than: 10)` and `.shorter(than: 10)`.

### Together

```swift
Box(60).fillet(4, edges: [.top, .bottom])          // either
Box(60).fillet(4, edges: .vertical.and(.front))    // both
Box(60).fillet(4, edges: .top.excluding(.front))   // one but not the other
```

### By what made them

`.new` takes the edges of the last cut or join:

```swift
Box(40, 40, 10)
    .subtracting { Cylinder(d: 16, h: 10) }
    .chamfer(1, edges: .new)
```

Later steps make new edges of their own. To find a hole again after those, give it a name with
``Solid/tagged(_:)``:

```swift
Box(40, 40, 10)
    .subtracting { Cylinder(d: 16, h: 10).tagged("hole") }
    .fillet(3, edges: .vertical)
    .fillet(2, edges: .of("hole").at(.top))
```

![A plate whose hole has a round rim on top.](edges-hole)

`.at(.top)` keeps the highest of the edges, here the upper rim. It stays right wherever the hole is
and whatever its size.

> Tip: In letCAD Studio, ⌥-click an edge and it writes the rule for you.

### Edges that meet

Round them in one step when they need different radii. Each edge takes the first rule it matches:

```swift
Box(60, 40, 20).fillet([(6, .vertical), (2, .top)])
```

### A radius that changes along the edge

```swift
Box(60, 40, 20).fillet(from: 2, to: 10, edges: .vertical)
Box(60, 40, 20).fillet(from: 1, through: 8, to: 1, edges: .top.and(.front))
```

It goes from left to right, from front to back and from the bottom to the top. `through` is the radius
halfway. A radius of 0 fades out.

Edges that meet need the same radius there, so say which side they grow toward together:

```swift
Box(60, 40, 20).fillet(from: 1, to: 8, toward: .right, edges: .top)
```

This goes all round the top: 1 mm along the left edge, 8 mm along the right one, and growing on the two
between. The rim of a round hole needs `toward` as well, as it has no ends.

For other places than the ends and the middle, say how far along each radius is, from 0 to 1:

```swift
Box(60, 40, 20)
    .fillet([(at: 0, r: 1), (at: 0.2, r: 8), (at: 1, r: 1)], edges: .top.and(.front))
```

### Round ends

A radius can be half the width, so the two sides meet in one round end:

```swift
Box(20, 40, 10).fillet(10, edges: .vertical)
Arch(17, h: 10)
    .extruded(h: 20)
    .fillet(8.5, edges: .top.excluding(.front))
```

OpenCascade can't always make them meet exactly. The radius is then a thousandth smaller, 0.01 mm for
one of 10 mm.

### When a radius is too big

letCAD tries 75% and then 50% of it, and says so in the build's `issues`. The rest of the model is
still made. See <doc:CheckingAModel>.
