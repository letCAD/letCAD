# Using the Kernel

Reach Open CASCADE directly for what letCAD doesn't have.

## Overview

letCAD's solids are made by its own `Kernel` module, a small Swift layer over
[Open CASCADE](https://github.com/Open-Cascade-SAS/OCCT) with the operations letCAD needs: shapes,
wires, faces, edges and files. You can go from one to the other at any point. Add the product
`Kernel` of the letCAD package to your target, and import it beside LetCAD:

```swift
import Kernel
import LetCAD
```

### Use a shape as a solid

A `Shape` goes anywhere a solid does:

```swift
Box(20).subtracting {
    Shape.cylinder(radius: 3, height: 20)
}
```

### Run an operation on a solid

``Solid/applying(_:_:)`` gives you the shape, and takes back what you make of it:

```swift
Box(20).applying("Scaling") { $0.scaled(by: 1.5) }
```

Return `nil` when it can't be done. The solid stays as it was, and the name you gave is in the
build's `issues`.

### Get a shape out

``Solid/shape`` is everything as one shape, and ``Solid/build(draft:only:)`` gives the parts apart:

```swift
let whole = Cube().shape
let parts = CubeInBox().build().printed  // [(name: String, shape: Shape)]
```

> Note: letCAD Studio can't read these steps for its instant preview. It shows them once the exact
> solid is built.
