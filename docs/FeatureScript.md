# letCAD next to FeatureScript

The same part written twice: a cover for the head of a key, as a custom feature for [Onshape](https://www.onshape.com) in FeatureScript, and in letCAD. Both have the same seven sizes with the same defaults, and the same three checks. Back to the [README](../README.md).

| | FeatureScript | letCAD |
|---|---|---|
| Lines | 132 | 43 |
| without blank lines and comments | 106 | 34 |

## letCAD

```swift
import LetCAD

struct KeyCover: Assembly {

    var outerDiameter = 26     // 1...100
    var height = 4             // 0.5...20
    var innerDiameter = 12     // 1...100 Head pocket diameter
    var slotWidth = 6          // 0.5...50 Insertion slot width
    var wallThickness = 0.5    // 0.2...5
    var keyringHoleWidth = 3   // 1...10
    var keyringHoleOffset = 2  // 0.5...20 Keyring hole offset, from the outer edge

    var notes: [String] {
        if innerDiameter >= outerDiameter { return ["Head pocket must be smaller than the outer diameter."] }
        if slotWidth >= outerDiameter { return ["Slot width must be smaller than the outer diameter."] }
        if wallThickness * 2 >= height { return ["Wall thickness is too large; top and bottom layers would not be intact."] }
        return []
    }

    var body: some Assembly {
        let radius = outerDiameter / 2
        let cutHeight = height - 2 * wallThickness

        if notes.isEmpty {
            Cylinder(d: outerDiameter, h: height)
                .subtracting {
                    // the pocket and the slot, between the top and bottom layers
                    Cylinder(d: innerDiameter, h: cutHeight)
                        .offset(z: wallThickness)
                    Box(outerDiameter, slotWidth, cutHeight)
                        .offset(x: radius, z: wallThickness)

                    Cylinder(d: keyringHoleWidth, h: height)
                        .offset(x: keyringHoleOffset + keyringHoleWidth / 2 - radius)

                    // the top layer on the keyring side, up to 2 mm past the middle
                    Box(radius + 2, innerDiameter + 4, wallThickness)
                        .offset(x: 1 - radius / 2, z: height - wallThickness)
                }
                .part("key-cover")
        }
    }
}
```

## FeatureScript

```javascript
FeatureScript 3070;
import(path : "onshape/std/geometry.fs", version : "3070.0");

annotation { "Feature Type Name" : "Key Cover" }
export const keyCover = defineFeature(function(context is Context, id is Id, definition is map)
    precondition
    {
        annotation { "Name" : "Outer diameter" }
        isLength(definition.outerDiameter, { (millimeter) : [1, 26, 1e5] } as LengthBoundSpec);

        annotation { "Name" : "Height" }
        isLength(definition.height, { (millimeter) : [0.5, 4, 1e5] } as LengthBoundSpec);

        annotation { "Name" : "Head pocket diameter" }
        isLength(definition.innerDiameter, { (millimeter) : [1, 12, 1e5] } as LengthBoundSpec);

        annotation { "Name" : "Insertion slot width" }
        isLength(definition.slotWidth, { (millimeter) : [0.5, 6, 1e5] } as LengthBoundSpec);

        annotation { "Name" : "Wall thickness" }
        isLength(definition.wallThickness, { (millimeter) : [0.2, 0.5, 5] } as LengthBoundSpec);

        annotation { "Name" : "Keyring hole width" }
        isLength(definition.keyringHoleWidth, { (millimeter) : [1, 3, 10] } as LengthBoundSpec);

        annotation { "Name" : "Keyring hole offset" }
        isLength(definition.keyringHoleOffset, { (millimeter) : [0.5, 2, 20] } as LengthBoundSpec);
    }
    {
        if (definition.innerDiameter >= definition.outerDiameter)
        {
            throw regenError("Head pocket must be smaller than the outer diameter.", ["innerDiameter"]);
        }
        if (definition.slotWidth >= definition.outerDiameter)
        {
            throw regenError("Slot width must be smaller than the outer diameter.", ["slotWidth"]);
        }
        if (definition.wallThickness * 2 >= definition.height)
        {
            throw regenError("Wall thickness is too large; top and bottom layers would not be intact.", ["wallThickness"]);
        }

        const outerR = definition.outerDiameter / 2;
        const innerR = definition.innerDiameter / 2;
        const halfSlot = definition.slotWidth / 2;
        const wallThickness = definition.wallThickness;
        const cutHeight = definition.height - 2 * wallThickness;
        const lateralExtra = 0.1 * millimeter;
        const keyringHoleR = definition.keyringHoleWidth / 2;
        // Offset is the distance from the outer edge to the hole edge
        const keyringX = -(outerR - keyringHoleR - definition.keyringHoleOffset);

        // Cover body - full height
        fCylinder(context, id + "body", {
            "bottomCenter" : vector(0, 0, 0) * millimeter,
            "topCenter"    : vector(0, 0, 1) * definition.height,
            "radius"       : outerR
        });

        // The 2 cutouts (pocket + slot) defined as a 2D slice (sketch profile) then extruded ONLY in the middle
        // to keep top and bottom layers intact
        var cutSketch = newSketchOnPlane(context, id + "cutSketch", {
                "sketchPlane" : plane( vector(0, 0, 1) * wallThickness , vector(0, 0, 1))
        });

        skCircle(cutSketch, "pocket", {
                "center" : vector(0 * millimeter, 0 * millimeter),
                "radius" : innerR
        });

        skRectangle(cutSketch, "slot", {
                "firstCorner" : vector(0 * millimeter, -halfSlot),
                "secondCorner" : vector(outerR + lateralExtra, halfSlot)
        });

        skSolve(cutSketch);

        opExtrude(context, id + "cutTool", {
                "entities" : qSketchRegion(id + "cutSketch"),
                "direction" : vector(0, 0, 1),
                "startBound" : BoundingType.BLIND,
                "startDepth" : 0,
                "endBound" : BoundingType.BLIND,
                "endDepth" : cutHeight
        });

        // Keyring hole - small through hole on the opposite side for the keyring
        fCylinder(context, id + "keyring", {
            "bottomCenter" : vector(keyringX, 0 * millimeter, -0.1 * millimeter),
            "topCenter"    : vector(keyringX, 0 * millimeter, definition.height + 0.1 * millimeter),
            "radius"       : keyringHoleR
        });

        // Remove top layer on the keyring side (negative X) to allow inserting the key head from above
        var topSketch = newSketchOnPlane(context, id + "topSketch", {
                "sketchPlane" : plane( vector(0, 0, 1) * (definition.height - wallThickness) , vector(0, 0, 1))
        });

        skRectangle(topSketch, "topRemove", {
                "firstCorner" : vector( keyringX - keyringHoleR - definition.keyringHoleOffset, -(innerR + 2 * millimeter) ),
                "secondCorner" : vector( 2 * millimeter, innerR + 2 * millimeter )
        });

        skSolve(topSketch);

        opExtrude(context, id + "topRemoveTool", {
                "entities" : qSketchRegion(id + "topSketch"),
                "direction" : vector(0, 0, 1),
                "startBound" : BoundingType.BLIND,
                "startDepth" : 0,
                "endBound" : BoundingType.BLIND,
                "endDepth" : wallThickness
        });

        opBoolean(context, id + "cuts", {
            "tools" : qUnion([
                qCreatedBy(id + "cutTool", EntityType.BODY),
                qCreatedBy(id + "keyring", EntityType.BODY),
                qCreatedBy(id + "topRemoveTool", EntityType.BODY)
            ]),
            "targets" : qCreatedBy(id + "body", EntityType.BODY),
            "operationType" : BooleanOperationType.SUBTRACTION
        });
    }, {
        outerDiameter : 26 * millimeter,
        height : 4 * millimeter,
        innerDiameter : 12 * millimeter,
        slotWidth : 6 * millimeter,
        wallThickness : 0.5 * millimeter,
        keyringHoleWidth : 3 * millimeter,
        keyringHoleOffset : 2 * millimeter
    });
```

## What differs

- **Limits.** FeatureScript's bounds are enforced when a size is typed. The ranges in letCAD's comments are for the sliders of [letCAD Studio](https://github.com/letCAD/Studio), and code can go past them. The minimums are the script's; four maximums are lower, because a slider up to the script's 100,000 mm would be of no use.
- **Checks.** A failed check stops the script with an error on the size at fault. In letCAD the message is one of the assembly's `notes` and the `if` leaves the part out. The size at fault isn't marked, and it is a note, not an error: Studio's `c2c build` prints it and still exits with 0.
- **Where they run.** The script is a feature in Onshape, beside others in the same document. The letCAD version is a Swift package that builds on a Mac or Linux, with or without Studio.

[`FeatureScriptTests`](../Tests/PartsTests/FeatureScriptTests.swift) checks the letCAD solid against the script's operations repeated one by one with the Kernel alone. The script itself has not been compared from Onshape.

Studio's [key cover example](https://github.com/letCAD/Studio/tree/main/Examples/key-cover) is the finished part, with other sizes. It adds 0.4 mm roundings and a 0.6 mm chamfer under the lid, which neither version here has.
