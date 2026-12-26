# Planning a Part

Choose how to build a shape, so it stays right when a size changes.

## Overview

The same shape can be written in many ways. A good one still works after you move a slider, and says
what the part is. These rules help you get there. They are habits, not laws: break one when you have
a reason, and write the reason in a comment.

### Start with what the part is

| The part is | Start with |
|---|---|
| a block, a cylinder, or a few of them | ``Box``, ``Cylinder``, ``Stack`` |
| one outline with a thickness | a sketch and `extruded(h:)` |
| round, with a width that changes | ``Revolved`` |
| a box or a cup | a solid and `hollow(wall:open:)` |

If you join blocks only to get an outline, draw the outline:

```swift
// Before
Box(40, 20, 4)
    .adding {
        Cylinder(d: 20, h: 4).offset(x: -20)
        Cylinder(d: 20, h: 4).offset(x: 20)
    }

// After
Slot(60, 20).extruded(h: 4)
```

### Write the reason, not the result

This divider goes from wall to wall. As a number it fits one tray only: when `width` is 100, it
stops short on both sides.

```swift
// Before
Box(width, 50, 20)
    .hollow(wall: wall, open: .top)
    .adding { Box(76, wall, 20) }

// After
Box(width, 50, 20)
    .hollow(wall: wall, open: .top)
    .adding { Box(width - 2 * wall, wall, 20) }
```

### Decide each size once

A size that two parts share belongs to what holds them both. Written twice, it will be changed once.

```swift
// Before
struct Cup: Solid {
    let wall = 2
    var body: some Solid { Cylinder(r: 19 + wall, h: 40).hollow(wall: wall, open: .top) }
}
struct Lid: Solid {
    let wall = 2  // the same as the cup's
    var body: some Solid { Cylinder(r: 19 + wall, h: 3) }
}

// After
struct Cup: Solid {
    let radius, wall: Double
    var body: some Solid { Cylinder(r: radius, h: 40).hollow(wall: wall, open: .top) }
}
struct Lid: Solid {
    let radius: Double
    var body: some Solid { Cylinder(r: radius, h: 3) }
}
struct CupWithLid: Assembly {
    var wall = 2  // 1...4
    var radius: Double { 19 + wall }

    var body: some Assembly {
        Cup(radius: radius, wall: wall)
        Lid(radius: radius).offset(z: 40)
    }
}
```

### Go from big to small

First the main shape, then what you add, then the holes. A hole cut too early is filled again by
what comes after it:

```swift
// Before: the boss closes the hole
Box(40, 40, 6)
    .subtracting { Cylinder(d: 10, h: 6) }
    .adding { Cylinder(d: 20, h: 18) }

// After
Box(40, 40, 6)
    .adding { Cylinder(d: 20, h: 18) }
    .subtracting { Cylinder(d: 10, h: 18) }
```

### Round while the rule still means your edges

Many CAD guides say to round last. In letCAD the moment matters more than the order: a rule like
`.vertical` takes every edge that matches *at that step*. Round a shape before you add something
with edges of the same kind:

```swift
// Before: the post is rounded too
Box(60, 40, 5)
    .adding { Box(10, 10, 20) }
    .fillet(3, edges: .vertical)

// After: only the plate is
Box(60, 40, 5)
    .fillet(3, edges: .vertical)
    .adding { Box(10, 10, 20) }
```

Round what a cut or a join made right after it, with `edges: .new`, or later by name: see
<doc:ChoosingEdges>.

### Round a box, then hollow it

The inside then follows the round corners, and the wall is 2 mm everywhere. With a square room cut
into it, the same box is only 0.3 mm thick in the corners:

```swift
// Before
Box(60, 40, 25)
    .fillet(6, edges: .vertical)
    .cut(on: .top, depth: 23) { Rectangle(56, 36) }

// After
Box(60, 40, 25)
    .fillet(6, edges: .vertical)
    .hollow(wall: 2, open: .top)
```

A rounding no bigger than the wall is the exception: hollow first, then round. The other order fails
there, and letCAD says so in `issues`. If the rounding has a slider, start its range above the wall.

### Build a sketch from simple ones

Points you worked out yourself say nothing about why they are there. Join, cut and round simple
sketches instead:

```swift
// Before
Outline([[-30, 0], [30, 0], [30, 8], [5, 8], [5, 40], [-5, 40], [-5, 8], [-30, 8]])
    .extruded(h: 4)

// After
Rectangle(60, 8).at(y: 4)
    .adding { Rectangle(10, 40).at(y: 20) }
    .extruded(h: 4)
```

A hole that goes all the way through can be in the sketch. Leave pockets, countersinks and
the rounding of the top and bottom edges for the solid. When you know how the sides relate but not
where they meet, see <doc:SketchesFromRules>.

### Measure from what stays put

A port sits at a height above the floor, not at a distance from the middle of the wall. Measured from
the middle, it moves when the box gets taller:

```swift
// Before
Box(60, 40, height)
    .hollow(wall: 2, open: .top)
    .cut(on: .front) { Slot(9, 3.5).at(y: -4.5) }

// After
Box(60, 40, height)
    .hollow(wall: 2, open: .top)
    .cut(on: .front, from: .bottom) { Slot(9, 3.5).at(y: 8) }
```

Edges work the same way: `.of("hole").at(.top)` finds the rim at any height, and
`.within(z: 9...11)` only at one.

### Make each real part a struct

Solids in one `body` are joined into one part. If you would print or buy them separately, give each
its own struct and let an ``Assembly`` place them:

```swift
// Before: one solid, with the lid stuck to the box
struct BoxWithLid: Solid {
    var body: some Solid {
        Box(60, 40, 25).hollow(wall: 2, open: .top)
        Box(60, 40, 3).offset(z: 25)
    }
}

// After: two parts, with the same shapes in structs of their own
struct BoxWithLid: Assembly {
    var body: some Assembly {
        Tray()
        Lid().offset(z: 25)
    }
}
```

See <doc:PuttingPartsTogether>.

### Make it read like the sentence

Say what the part is in one sentence: "a box, open at the top, with 2 mm walls". When two versions
make the same shape, keep the one that reads like it:

```swift
// Before
Box(60, 40, 25)
    .subtracting { Box(56, 36, 23).offset(z: 2) }

// After
Box(60, 40, 25)
    .hollow(wall: 2, open: .top)
```

### Try the ends of the sliders

That is the real test of a part. Do it by hand in letCAD Studio, or for every change in a test:

```swift
@Test(arguments: [40.0, 80, 120]) func trayBuilds(width: Double) {
    #expect(Tray(width: width).build().issues.isEmpty)
}
```

`issues` names a step that failed, not a part that came out wrong: the box with 0.3 mm corners has
none. So look at the ends too, and see <doc:CheckingAModel> for what else a test can check.
