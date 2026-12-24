# Putting Parts Together

Make a model of several parts, each with its own name, colour and file.

## Overview

A ``Solid`` is one part. An ``Assembly`` is several, and says where each goes:

```swift
struct Cup: Solid {
    let color = "#5b8ec4"
    let radius, height, wall: Double

    var body: some Solid {
        Cylinder(r: radius + wall, h: height + wall)
            .hollow(wall: wall, open: .top)
    }
}

struct Cell: Solid {
    let color = "#1a9661"
    let radius = 17
    let height = 61

    var body: some Solid { Cylinder(r: radius, h: height) }
}

struct BatteryCup: Assembly {
    let wall = 2
    var clearance = 2.0  // 0...5
    var cell = Cell()

    var body: some Assembly {
        cell.offset(z: wall).ghost()
        Cup(radius: cell.radius + clearance, height: 40, wall: wall)
    }
}
```

![A battery standing in a blue cup.](assembly-battery)

- **A part describes only itself.** It stands on its own origin. The assembly puts it in place.
- **Shared sizes belong to the assembly**, which passes them on.
- **Parts are named after their struct**, so this makes `cup`. ``Solid/part(_:color:)`` gives
  another name.
- **A ghost is shown but not made**, like the battery you buy.

### Fit a part around another

A container takes what goes in it as content, as a SwiftUI view does. `content.size` is the box
around it:

```swift
struct Container: Solid {
    var wall = 8  // 2...10
    @PartsBuilder var content: Parts

    var body: some Solid {
        Box(content.size + 2 * wall)
            .hollow(wall: wall, open: .top)
        content.offset(z: wall)
    }
}

struct SphereInBox: Assembly {
    var body: some Assembly {
        Container { Sphere(d: 40).offset(z: 20) }
    }
}
```

The content stays a part of its own. It isn't joined to the container.

### Colours

`let color = "#5b8ec4"` in a struct colours its part. For a shape without a struct, use
``Solid/color(_:file:line:column:)``:

```swift
Cylinder(d: 30, h: 5).color("#e8994a").part("cap")
```

### Materials

`let material = Material.petg` in a struct says what its part is made of. For a shape without a struct, or something
bought, use ``Solid/material(_:file:line:column:)``:

```swift
Cylinder(d: 34, h: 61).material(.custom(stiffness: 2000)).ghost("battery")
```

It changes nothing in the shape. letCAD Studio uses it in its tests of how far parts bend.

### Bought parts from a file

```swift
Imported("parts/pcb.step").ghost("board")
```

The path is relative to the Swift file. STEP, IGES and STL work.
