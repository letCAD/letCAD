# Checking a Model

Build a model in a test, and check that its parts are right and fit together.

## Overview

``Solid/build(draft:only:)`` makes the model and gives you its parts by name:

```swift
let built = CubeInBox().build()

built.printed          // the parts that are made
built.ghosts           // the ones that are only shown
built["cube"]?.volume  // one part, as a `Shape` of the Kernel
built.issues           // what went wrong
```

### What letCAD tells you

A step that fails doesn't stop the model. It is left out and named in ``Built/issues``, so you still
see the rest. Among others, letCAD notices:

- a size of 0 or less
- a rounding that is too big, and which smaller one it used
- an edge rule that matches no edge
- a cut that removes nothing, because the tool doesn't reach
- sketch rules that can't all hold
- a colour that isn't written `"#rrggbb"`

### Test it

A model is Swift, so it can have tests, and they run in CI:

```swift
import Testing

@Test func modelBuilds() {
    let built = CubeInBox().build()
    #expect(built.issues.isEmpty)
    #expect(built.clashes().isEmpty)
}
```

``Built/clashes(tolerance:)`` lists every pair of parts that overlap.
``Built/fits(within:tolerance:)`` also lists the ones that touch or come close.

### Measure it

```swift
Cube().volume                                 // mm³
Cube().size                                   // the box around it
built.gap("cube", "container")                // the room between two parts
built.walls(of: "container", thinnerThan: 2)  // where it is thin
```

These measure the exact solid, not a mesh, except for the walls.

### What letCAD leaves to you

letCAD checks the geometry. It doesn't know whether a part is strong enough, or whether your printer
can make it.
