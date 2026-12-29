# ``LetCAD``

CAD in Swift, written like SwiftUI.

## Overview

A part is a struct, and its `body` says what it is made of. This is a whole model:

```swift
import LetCAD

struct Cube: Solid {
    let side = 60
    var edgeRounding = 8.0  // 2...20

    var body: some Solid {
        Box(side)
            .fillet(edgeRounding)
    }
}
```

![A yellow cube with round edges.](cube-color)

letCAD builds it with OpenCascade, a CAD kernel, so a cylinder is a true cylinder and not a mesh of
triangles. The result is a solid you can measure, test, and export for a printer or a machine shop.

Everything is in mm. Z is up, and the front is the side facing -Y.

### See it while you write

[letCAD Studio](https://github.com/letCAD/Studio) shows the model beside its code. The comment
`// 2...20` makes a slider there. Move it and the number changes in your Swift file. Change the
number and the slider moves.

letCAD itself needs only Swift: see <doc:CheckingAModel> to build and test a model without Studio.

## Topics

### Essentials

- <doc:tutorials/LetCADTutorials>
- <doc:GettingStarted>
- <doc:SizesAndSliders>
- <doc:CheckingAModel>

### Making a Part

- <doc:PlanningAPart>
- <doc:CombiningSolids>
- <doc:ChoosingEdges>
- <doc:SidesAndFaces>
- <doc:DrawingSketches>
- <doc:SketchesFromRules>

### Making a Model

- <doc:PuttingPartsTogether>
- <doc:UsingTheKernel>

### Solids

- ``Solid``
- ``Box``
- ``Cylinder``
- ``Cone``
- ``Sphere``
- ``Cable``
- ``Imported``
- ``Piece``
- ``Pieces``

### Placing Solids

- ``Stack``
- ``Group``
- ``Axis``
- ``Side``
- ``Plane``

### Sketches

- ``Profile``
- ``Rectangle``
- ``Circle``
- ``Slot``
- ``Arch``
- ``Gear``
- ``Countersink``
- ``HoleProfile``
- ``Text``
- ``Outline``

### Solids from Sketches

- ``Extruded``
- ``ExtrudedUpTo``
- ``Revolved``
- ``Swept``
- ``Path``
- ``Loft``

### Sketch Rules

- ``Line``
- ``Arc``
- ``Stroke``
- ``Turn``
- ``Position``
- ``Quantity``
- ``Constraint``
- ``distance(_:_:)``
- ``sqrt(_:)``

### Choosing Edges and Faces

- ``Edges``
- ``Faces``
- ``Depth``
- ``Origin``

### Assemblies

- ``Assembly``
- ``Parts``
- ``Color``
- ``SolidColor``
- ``Material``

### Checking

- ``Built``
- ``Part``
- ``Clash``
- ``Fit``
- ``fits(_:within:tolerance:checked:progress:)``
- ``Walls``
- ``WallSpot``
- ``walls(of:thinnerThan:deflection:samples:spots:)``
- ``walls(points:triangles:thinnerThan:samples:spots:)``

### What Modifiers Return

You rarely write these names: `some Solid` and `some Profile` cover them.

- ``Modified``
- ``Once``
- ``ModifiedProfile``
- ``PlacedProfile``
- ``Unavailable``

### Result Builders

- ``SolidBuilder``
- ``PartsBuilder``
- ``ProfileBuilder``
- ``ConstraintBuilder``

### For Viewers

- ``Picking``
- ``PartColor``
- ``PartMaterial``
- ``CodeLine``
