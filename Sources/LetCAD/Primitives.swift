import OCCTSwift

// Sizes are labelled: `d:` is a diameter and `r:` a radius, `Cylinder(d: 33.3, h: 59.4)`.

// Every building block is centred on the Z axis and stands on z = 0, except the sphere, which is centred
// on the origin. Sizes are along X, Y and Z: width, depth, height.

public struct Box: Solid, Primitive {
    public typealias Body = Never
    public var width, depth, height: Double

    // a cube
    public init(_ size: Double) { (width, depth, height) = (size, size, size) }
    public init(_ size: SIMD3<Double>) { (width, depth, height) = (size.x, size.y, size.z) }  // around something measured: Box(content.size + 2)
    public init(_ width: Double, _ depth: Double, _ height: Double) { (self.width, self.depth, self.height) = (width, depth, height) }

    func render() -> Rendered {
        made("Box \(width) x \(depth) x \(height)",
             Shape.box(origin: SIMD3(-width / 2, -depth / 2, 0), width: width, height: depth, depth: height))
    }

    func sketch() -> Sketched { block("Box", [width, depth, height], .box(SIMD3(width, depth, height), .none)) }
}

public struct Cylinder: Solid, Primitive {
    public typealias Body = Never
    public var diameter, height: Double

    public init(d diameter: Double, h height: Double) { (self.diameter, self.height) = (diameter, height) }
    public init(r radius: Double, h height: Double) { (diameter, self.height) = (radius * 2, height) }

    func render() -> Rendered {
        made("Cylinder ⌀\(diameter) x \(height)", Shape.cylinder(at: SIMD2(0, 0), bottomZ: 0, radius: diameter / 2, height: height))
    }

    func sketch() -> Sketched { block("Cylinder", [diameter, height], .cylinder(radius: diameter / 2, height: height, .none)) }
}

// from one diameter at the bottom to another at the top, 0 for a point
public struct Cone: Solid, Primitive {
    public typealias Body = Never
    public var bottom, top, height: Double

    public init(d1 bottom: Double, d2 top: Double, h height: Double) { (self.bottom, self.top, self.height) = (bottom, top, height) }

    func render() -> Rendered {
        made("Cone ⌀\(bottom) to ⌀\(top) x \(height)", Shape.cone(at: SIMD3(0, 0, 0), direction: SIMD3(0, 0, 1),
                                                              bottomRadius: bottom / 2, topRadius: top / 2, height: height))
    }

    func sketch() -> Sketched {
        guard bottom >= 0, top >= 0, bottom + top > 0, height > 0 else { return Sketched(issues: ["Cone ⌀\(bottom) to ⌀\(top) x \(height) could not be made"]) }
        return Sketched(solids: [.cone(bottom: bottom / 2, top: top / 2, height: height)])
    }
}

public struct Sphere: Solid, Primitive {
    public typealias Body = Never
    public var diameter: Double

    public init(d diameter: Double) { self.diameter = diameter }
    public init(r radius: Double) { diameter = radius * 2 }

    func render() -> Rendered {
        made("Sphere ⌀\(diameter)", Shape.sphere(center: SIMD3(0, 0, 0), radius: diameter / 2))
    }

    func sketch() -> Sketched { block("Sphere", [diameter], .sphere(radius: diameter / 2)) }
}

// a building block for the preview, left out like OpenCascade would when a size is 0 or less
func block(_ what: String, _ sizes: [Double], _ node: SketchNode) -> Sketched {
    guard sizes.allSatisfy({ $0 > 0 }) else { return Sketched(issues: ["\(what) could not be made"]) }
    return Sketched(solids: [node])
}

// a building block that OpenCascade refused, usually a size of 0 or less
func made(_ what: String, _ shape: Shape?) -> Rendered {
    guard let shape else { return Rendered(issues: ["\(what) could not be made"]) }
    return Rendered(solids: [shape])
}

// Nothing, with a warning: for a size a parts library doesn't have, so the rest of the model still shows and says why.
//
//     Unavailable("Bearing 6305 is not in the table")
public struct Unavailable: Solid, Primitive {
    public typealias Body = Never
    public var message: String

    public init(_ message: String) { self.message = message }

    func render() -> Rendered { Rendered(issues: [message]) }
    func sketch() -> Sketched { Sketched(issues: [message]) }
}
