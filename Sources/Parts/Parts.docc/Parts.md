# ``Parts``

Screws, nuts, magnets, bearings, batteries, servos, circuit boards and connectors in their real sizes, with holes that fit them.

## Overview

Each part takes its sizes from the standard's tables, or from a datasheet, and so does the hole for it. A screw, its hole
and its nut always agree:

```swift
import Parts

struct Plate: Assembly {
    let corners = Pattern.corners(50, 30)

    var body: some Assembly {
        Box(60, 40, 12)
            .subtracting {
                Hole.counterbore(.m3, depth: 12).at(corners).offset(z: 12)
                Bearing(.b608).seat(through: 5).offset(z: 12)
            }
            .part("plate")
        SocketHeadScrew(.m3, length: 16).at(corners).offset(z: 9).ghost("screws")
    }
}
```

![A plate with four screws and a seat for a bearing.](parts-plate)

`import Parts` brings LetCAD with it.

### Where they stand

Screws and holes start at z = 0, the surface they go into, and go down. Move them up to the surface
with `.offset(z:)`. Nuts, washers, magnets, bearings,
batteries, standoffs and circuit boards stand on z = 0. A servo's tabs rest on it, with its body below.

### A hole for a screw

`hole` takes a screw's size, on any side, and `head:` makes room for its head:

```swift
Box(60, 40, 10)
    .hole(.m3, on: .top, at: .corners(50, 30), head: .socket)
    .hole(.m4, on: .front)
```

### In a cut

Written without its depth, a hole goes in a `cut`. The cut says how deep it goes, and turns it to the
side:

```swift
Box(40, 20, 8)
    .cut(on: .bottom) {
        Hole.counterbore(.m3).at(x: 12)
        Hole.nutTrap(.m3).at(x: -12)
    }
```

`Hole.insert(.m3)` is as deep as its insert needs, unless the cut is shallower. `Hole.insert(.m3, style: .wide)` is
for the short M3 insert that is 5 mm across.

### A screw for plastic

A self-tapping screw cuts its own thread, with no nut or insert. It passes through one part and bites into the
pilot hole of the other:

```swift
struct ScrewedLid: Assembly {
    var body: some Assembly {
        Box(20, 20, 12)
            .cut(on: .top, depth: 9) { Hole.pilot(.d3) }
            .part("post")
        Box(20, 20, 6)
            .cut(on: .top) { Hole.counterbore(.d3) }
            .offset(z: 12)
            .part("lid")
        SelfTappingScrew(.d3, length: 10).offset(z: 15).ghost("screw")
    }
}
```

### A magnet

`Hole.magnet` is the pocket for a round one, a little deeper than the magnet so it never sticks out:

```swift
Box(40, 40, 6)
    .cut(on: .bottom) {
        for p in Pattern.corners(26, 26) { Hole.magnet(d: 6, h: 2).at(x: p.x, y: p.y) }
    }
```

### The tip of a drill

A drill leaves a cone at the bottom. Give `tip:` its angle, and it is cut below the depth:

```swift
Box(20, 20, 20)
    .subtracting { Hole.drilled(d: 5, depth: 12, tip: 118).offset(z: 20) }
```

### A battery

`seat` is the pocket a battery stands in, from the surface down. Sizes are the largest a cell may be, so
any one fits:

```swift
Box(24, 24, 40)
    .subtracting { Battery(.cr2032).seat().offset(z: 40) }
```

### A servo

`cutout` is the opening the body goes through, and `screws` the points for the screws. The shaft is at
the middle of the drawing:

```swift
struct ServoPlate: Assembly {
    let servo = Servo(.mg90s)

    var body: some Assembly {
        Box(30, 50, 4)
            .cut(on: .top) { servo.cutout() }
            .hole(servo.screw.tapDrill, on: .top, at: servo.screws)
            .part("plate")
        servo.offset(z: 4).ghost()
    }
}
```

Servos sold under one name differ by a few tenths, so measure yours and give `cutout` more `clearance`
when it needs it.

### A circuit board

`posts` stand under a board's screw holes, for screws that cut their own thread. Its plugs show where a case
needs openings:

```swift
struct PiMount: Assembly {
    let board = CircuitBoard(.raspberryPi5)

    var body: some Assembly {
        Group {
            Box(95, 66, 3)
            board.posts(height: 5).offset(z: 8)
        }
        .part("base")
        board.offset(z: 8).ghost()
    }
}
```

### Several at once

``Pattern`` gives the points and `at(_:)` puts a copy at each:

```swift
Hole.tap(.m4, depth: 8).at(Pattern.circle(6, d: 40))
Hole.insert(.m3).at(Pattern.row(3, spacing: 15))
Cylinder(d: 5, h: 2).at(Pattern.grid(4, 2, spacing: 8))  // 4 across, 2 deep
```

### A size to choose

``Metric`` takes a number too, so a slider can choose the screw:

```swift
struct Bracket: Solid {
    var screw = 3  // 3, 4, 5

    var body: some Solid {
        Box(30, 30, 5)
            .subtracting { Hole.clearance(Metric(screw), depth: 5).offset(z: 5) }
    }
}
```

A size a standard doesn't have, such as an M2 button head, builds nothing and is named in the
build's `issues`.

## Topics

### Sizes

- ``Metric``
- ``ScrewLength``

### Screws

- ``SocketHeadScrew``
- ``ButtonHeadScrew``
- ``CountersunkScrew``
- ``SelfTappingScrew``

### Nuts, Washers and Inserts

- ``HexNut``
- ``Washer``
- ``HeatSetInsert``
- ``Standoff``

### Magnets

- ``Magnet``

### Holes

- ``Hole``
- ``ScrewHead``
- ``Pattern``

### Bearings and Extrusion

- ``Bearing``
- ``LinearBearing``
- ``Extrusion``

### Batteries and Servos

- ``Battery``
- ``Servo``

### Circuit Boards

- ``CircuitBoard``

### Connectors

- ``USBC``
- ``JST``

### By Standard

- ``ISO4762``
- ``ISO7380``
- ``ISO10642``
- ``ISO4032``
- ``ISO7089``
