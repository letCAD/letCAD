import OCCTSwift

/// X goes right, Y to the back, and Z up.
public enum Axis: Sendable {
    case x, y, z
    var vector: SIMD3<Double> {
        switch self {
        case .x: SIMD3(1, 0, 0)
        case .y: SIMD3(0, 1, 0)
        case .z: SIMD3(0, 0, 1)
        }
    }
    var index: Int {
        switch self {
        case .x: 0
        case .y: 1
        case .z: 2
        }
    }
}

/// A side of a solid, and the direction it faces. The front faces -Y, as letCAD Studio's Front view looks.
public enum Side: Sendable, CaseIterable {
    case top, bottom, front, back, left, right

    /// Directions for a Stack read better as up and down.
    public static let up = Side.top
    public static let down = Side.bottom

    var axis: Axis {
        switch self {
        case .top, .bottom: .z
        case .front, .back: .y
        case .left, .right: .x
        }
    }
    var sign: Double {
        switch self {
        case .top, .back, .right: 1
        case .bottom, .front, .left: -1
        }
    }
    var normal: SIMD3<Double> { axis.vector * sign }
}

/// Places each solid against the one before, so heights and positions follow the sizes:
///
/// ```swift
/// Stack(.up) {
///     Cylinder(d: 33.3, h: 59.4)
///     Cylinder(d: 8, h: 2.1)  // starts where the first ends
/// }
/// ```
///
/// Only the position along the direction changes: across it each solid stays where it was made, and the
/// building blocks are made centred. The first solid stays where it is.
public struct Stack: Solid, Primitive {
    public typealias Body = Never
    let direction: Side
    let spacing: Double
    let children: [any Solid]

    /// Stacks the solids in a direction, `spacing` apart.
    public init(_ direction: Side, spacing: Double = 0, @SolidBuilder _ content: () -> Group) {
        (self.direction, self.spacing, children) = (direction, spacing, content().children)
    }

    func render() -> Rendered {
        var result = Rendered()
        var reached: Double?  // how far along the direction the solids before reach
        let i = direction.axis.index
        for child in children {
            var piece = LetCAD.render(child)
            guard let b = piece.bounds else { result.merge(piece); continue }
            // along the direction, so `.down` works the same way as `.up`
            let (start, end) = direction.sign > 0 ? (b.min[i], b.max[i]) : (-b.max[i], -b.min[i])
            if let before = reached {
                let shift = (before + spacing - start) * direction.sign
                if abs(shift) > 1e-9 { piece = piece.map("Stacking") { $0.translated(by: direction.axis.vector * shift) } }
                reached = before + spacing + (end - start)
            } else {
                reached = end
            }
            result.merge(piece)
        }
        return result
    }

    // the same placing, with the preview's sizes
    func sketch() -> Sketched {
        var result = Sketched()
        var reached: Double?
        let i = direction.axis.index
        for child in children {
            var piece = sketched(child)
            guard let b = piece.bounds else { result.merge(piece); continue }
            let (start, end) = direction.sign > 0 ? (b.min[i], b.max[i]) : (-b.max[i], -b.min[i])
            if let before = reached {
                let shift = (before + spacing - start) * direction.sign
                if abs(shift) > 1e-9 { piece = piece.placed(.translation(direction.axis.vector * shift)) }
                reached = before + spacing + (end - start)
            } else {
                reached = end
            }
            result.merge(piece)
        }
        return result
    }
}
