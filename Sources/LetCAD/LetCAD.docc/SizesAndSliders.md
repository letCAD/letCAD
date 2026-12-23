# Sizes and Sliders

Write sizes as plain numbers, and mark the ones you want to play with.

## Overview

Sizes are in mm and angles in degrees. Use `let` for a size that stays, and `var` with a range for
one you want to change:

```swift
struct Tray: Solid {
    let wall = 2
    var width = 80     // 40...120
    var rounding = 6.0 // 2...12

    var body: some Solid {
        Box(width, 50, 20)
            .rounded(rounding, edges: .vertical)
            .hollow(wall: wall, open: .top)
    }
}
```

letCAD Studio reads the comments. To Swift they are only comments, so a model works the same
without Studio.

| Comment | In Studio |
|---|---|
| `// 40...120` | a slider from 40 to 120 |
| `// 40...120 Outer width` | the same, with a name of your own |
| `// 3, 4, 5` | only these values |

### On or off

A `var` that is `true` or `false` is a switch in Studio, without a comment:

```swift
struct Tray: Solid {
    var round = true

    var body: some Solid {
        if round {
            Box(80, 50, 20).rounded(6, edges: .vertical)
        } else {
            Box(80, 50, 20)
        }
    }
}
```

Flipping the switch writes `true` or `false` in your code. To give it a name of your own, write
`// toggle: Rounded corners` after it.

### Whole numbers are sizes

In a file that imports LetCAD, `let side = 34` is a `Double`, so you never write `34.0` or
`: Double`. Dividing works as on paper too:

```swift
let side = 35
let half = side / 2  // 17.5, not 17
```

Loops still count in whole numbers. Where Swift itself wants an `Int`, say so:

```swift
let count: Int = 6
```

### Sizes from other sizes

A size that follows from others is a computed property, so it can't get out of step:

```swift
struct Battery: Solid {
    var diameter = 34.0  // 20...40
    var height = 61.0    // 40...80

    var radius: Double { diameter / 2 }

    var body: some Solid { Cylinder(r: radius, h: height) }
}
```
