# Sketches from Rules

Say how lines and arcs relate, and let letCAD find the points.

## Overview

In a CAD program you draw roughly, then add rules: this line is level, this arc meets that one
without a kink. ``Outline`` does the same:

```swift
Outline {
    let bottom = Line(), right = Line(), top = Line(), left = Line()
    bottom.horizontal; top.horizontal
    right.vertical; left.vertical
    bottom.start == [0, 0]
    bottom.length == 30
    right.length == 20
}
.extruded(h: 5)
```

Lines and arcs join in the order you make them, and the last meets the first.

### Draw half

`mirroredAcross: .y` takes the right half, from the axis back to it, and adds its mirror image:

```swift
Outline(mirroredAcross: .y) {
    let tube = Arc("tube"), bend = Arc("bend"), side = Line("side"), top = Line("top")
    tube.start == [0, -10]
    tube.center == .origin
    bend.tangent(to: tube)
    side.tangent(to: bend)
    side.vertical
    side.start == [18, 12]
    side.length == 6
    top.horizontal
    top.end.x == 0
}
.extruded(h: 8)
```

![A shield shape: round at the bottom, with a flat top.](rules-tube)

You never say how big the bend is. It is the one that meets both neighbours smoothly.

### The rules

| Rule | Means |
|---|---|
| `a.horizontal`, `a.vertical` | a line is level, or upright |
| `a.parallel(to: b)`, `a.perpendicular(to: b)` | two lines run the same way, or at 90° |
| `b.tangent(to: a)` | they meet without a kink |
| `a.length == 12` | any size, also `radius`, `heading` and `sweep` |
| `a.end == [10, 4]` | any point, also `start` and `center` |
| `distance(a.start, b.end) == 30` | how far apart two points are |

Sizes can be sums of each other, as in `a.length == b.length * 2 + 3`.

### When rules disagree

A rule decided twice, a size nothing decides, and rules that can't all hold are named in the
build's `issues`. The names you give, as in `Arc("bend")`, are used there.

### See the sketch

letCAD Studio draws the sketch flat, with each side's name and size. What the rules leave free, and
the rules that disagree, are shown in colour.
