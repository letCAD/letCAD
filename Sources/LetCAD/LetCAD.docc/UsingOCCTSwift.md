# Using OCCTSwift

Reach OpenCascade directly for what letCAD doesn't have.

## Overview

letCAD is written on [OCCTSwift](https://github.com/SecondMouseAU/OCCTSwift), which brings
OpenCascade to Swift. You can go from one to the other at any point. Add OCCTSwift to your package
and import it beside LetCAD. Use the copy letCAD uses, a frozen OCCTSwift 4.0.2, because a package
can't have two:

```swift
.package(url: "https://github.com/letCAD/OCCTSwift.git", exact: "4.0.2-letcad.1")
```

### Use a shape as a solid

An OCCTSwift `Shape` goes anywhere a solid does:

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
