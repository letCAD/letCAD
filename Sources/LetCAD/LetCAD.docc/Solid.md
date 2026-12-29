# ``LetCAD/Solid``

## Topics

### Describing a Solid

- ``body-swift.property``
- ``color-swift.property``
- ``material-swift.property``
- ``Body-swift.associatedtype``
- ``ColorValue``

### Moving

- ``offset(x:y:z:)``
- ``rotated(_:around:)``
- ``mirrored(_:)``
- ``placed(on:)``
- ``up(_:)``
- ``down(_:)``

### Combining

- ``adding(_:)``
- ``subtracting(_:)``
- ``intersecting(_:)``
- ``repeated(_:around:over:)-(Int,_,_)``
- ``repeated(_:around:over:)-(Double,_,_)``
- ``withoutSeams()``
- ``once()``

### Rounding and Bevelling Edges

- ``fillet(_:edges:file:line:)``
- ``fillet(_:file:line:)``
- ``fillet(firstOf:file:line:)``
- ``fillet(from:through:to:toward:edges:file:line:column:)``
- ``fillet(_:toward:edges:file:line:column:)``
- ``chamfer(_:edges:file:line:)``
- ``tagged(_:)``

### Working on a Side

- ``hollow(wall:open:)-(_,Side)``
- ``hollow(wall:open:)-(_,[Side])``
- ``cut(on:from:start:depth:_:)``
- ``hole(_:on:from:at:depth:tip:file:line:column:)-6ha98``
- ``hole(_:on:from:at:depth:tip:file:line:column:)-(_,_,_,[SIMD2<Double>],_,_,_,_,_)``
- ``extrude(on:from:h:twist:scale:_:)``
- ``drafted(_:from:)``

### Working on a Flat Face

- ``cut(onFace:depth:_:)``
- ``extrude(onFace:h:twist:scale:_:)``
- ``outline(ofFace:)``
- ``section(z:)``
- ``section(on:)``

### Threads

- ``threaded(core:depth:pitch:crest:from:to:)``

### Naming Parts, Colours and Materials

- ``part(_:color:)``
- ``ghost(_:color:)``
- ``color(_:file:line:column:)``
- ``partColors()``
- ``material(_:file:line:column:)``
- ``partMaterials()``
- ``assembled()``

### Measuring

- ``size``
- ``volume``
- ``gap(to:)``
- ``overlap(with:)``
- ``walls(thinnerThan:)``

### Building

- ``build(draft:only:)``
- ``shape``
- ``applying(_:_:)``
- ``previewJSON()``
