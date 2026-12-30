import Foundation
import LetCAD

/// Holes to cut, from the surface at z = 0 down `depth`. Each reaches 1 mm above z = 0 so the cut is clean,
/// and is meant for `subtracting`:
///
/// ```swift
/// Box(40, 30, 6).subtracting {
///     Hole.counterbore(.m3, depth: 6).at(Pattern.corners(30, 20)).offset(z: 6)
/// }
/// ```
///
/// Without its `depth`, a hole is drawn in a cut, which says how deep it goes and turns it to the side:
///
/// ```swift
/// Box(40, 30, 6).cut(on: .bottom) { Hole.counterbore(.m3).at(x: 15) }
/// ```
///
/// `gap` is the room around a head, nut or cone, per side, for a printed part.
public struct Hole: Solid {
    enum Kind {
        case plain(diameter: Double)
        case drilled(diameter: Double, tip: Double)
        case counterbore(hole: Double, bore: Double, boreDepth: Double)
        case countersink(hole: Double, top: Double)
        case nutTrap(hole: Double, acrossFlats: Double, pocket: Double)
    }

    let kind: Kind
    public let depth: Double

    /// Through a part, for the screw to pass: ISO 273.
    public static func clearance(_ size: Metric, depth: Double, fit: Metric.Fit = .normal) -> Hole {
        Hole(kind: .plain(diameter: size.clearance(fit)), depth: depth)
    }

    /// For tapping a thread, or for a screw to cut its own in plastic.
    public static func tap(_ size: Metric, depth: Double) -> Hole {
        Hole(kind: .plain(diameter: size.tapDrill), depth: depth)
    }

    /// Any round hole. `tip` ends it in the cone a drill leaves, by the drill's angle in degrees: 118 for most, 135 for hard
    /// metal. The cone goes below `depth`, which is how deep the hole is at its full width. Without it, the bottom is flat.
    ///
    /// ```swift
    /// Hole.drilled(d: 5, depth: 12, tip: 118)
    /// ```
    public static func drilled(d diameter: Double, depth: Double, tip: Double? = nil) -> Hole {
        // an angle no cone has is a flat bottom, as 180 is
        guard let tip, tip > 0, tip < 180 else { return Hole(kind: .plain(diameter: diameter), depth: depth) }
        return Hole(kind: .drilled(diameter: diameter, tip: tip), depth: depth)
    }

    /// The head a counterbore is for.
    public enum Head: Sendable { case socket, button }

    /// A clearance hole with a bore for the head, deep enough that the head ends `sink` below the surface.
    public static func counterbore(_ size: Metric, depth: Double, head: Head = .socket, fit: Metric.Fit = .normal,
                                   gap: Double = 0.5, sink: Double = 0) -> Hole {
        let h = switch head {
        case .socket: SocketHeadScrew.head(size)
        case .button: ButtonHeadScrew.head(size) ?? SocketHeadScrew.head(size)
        }
        return Hole(kind: .counterbore(hole: size.clearance(fit), bore: h.diameter + 2 * gap, boreDepth: h.height + sink), depth: depth)
    }

    /// A clearance hole with a 90° cone, so an ISO 10642 head ends flush with the surface.
    public static func countersink(_ size: Metric, depth: Double, fit: Metric.Fit = .normal, gap: Double = 0.2) -> Hole {
        let cut = Countersink(size, fit: fit, gap: gap)
        return Hole(kind: .countersink(hole: cut.diameter, top: cut.head), depth: depth)
    }

    /// For a heat-set insert, 1 mm deeper than the insert so the melted plastic has somewhere to go.
    /// `style: .wide` is for the 5 mm wide M3 insert.
    public static func insert(_ size: Metric, style: HeatSetInsert.Style = .regular, length: Double? = nil) -> Hole {
        let s = HeatSetInsert.sizes(size, style: style)
        let long = length ?? s?.length ?? size.diameter * 2
        return Hole(kind: .plain(diameter: s?.hole ?? size.tapDrill), depth: long + 1)
    }

    /// A hex pocket at the surface a nut drops into, corner along X like `HexNut`, with the clearance hole below it.
    public static func nutTrap(_ size: Metric, depth: Double, style: HexNut.Style = .regular, gap: Double = 0.15) -> Hole {
        let nut = HexNut.sizes(size, style: style)
        return Hole(kind: .nutTrap(hole: size.clearance(), acrossFlats: nut.acrossFlats + 2 * gap, pocket: nut.height + gap), depth: depth)
    }

    /// The widest it is, at the surface.
    public var diameter: Double {
        switch kind {
        case .plain(let d), .drilled(let d, _): d
        case .counterbore(_, let bore, _): bore
        case .countersink(_, let top): top
        case .nutTrap(_, let flats, _): flats / (3.0.squareRoot() / 2)
        }
    }

    public var body: some Solid {
        switch kind {
        case .plain(let d):
            Cylinder(d: d, h: depth + 1).offset(z: -depth)
        case .drilled(let d, let tip):
            let cone = d / 2 / tan(tip / 2 * .pi / 180)
            Cylinder(d: d, h: depth + 1).offset(z: -depth)
            Cone(d1: 0, d2: d, h: cone).offset(z: -depth - cone)
        case .counterbore(let hole, let bore, let boreDepth):
            Cylinder(d: hole, h: depth + 1).offset(z: -depth)
            Cylinder(d: bore, h: boreDepth + 1).offset(z: -boreDepth)
        case .countersink(let hole, let top):
            let cone = (top - hole) / 2  // 90°: as deep as it is wide on each side
            Cylinder(d: hole, h: depth + 1).offset(z: -depth)
            Cone(d1: hole, d2: top, h: cone).offset(z: -cone)
            Cylinder(d: top, h: 1)
        case .nutTrap(let hole, let flats, let pocket):
            Cylinder(d: hole, h: depth + 1).offset(z: -depth)
            Extruded(.regular(6, acrossFlats: flats), h: pocket + 1).offset(z: -pocket)
        }
    }
}

// MARK: - In a cut

// The same holes without a depth, as profiles. Their sizes are the ones above
extension Hole {
    /// Through a part, for the screw to pass, in a cut: `.cut(on: .top) { Hole.clearance(.m3) }`.
    public static func clearance(_ size: Metric, fit: Metric.Fit = .normal) -> HoleProfile {
        clearance(size, depth: 0, fit: fit).profile()
    }

    /// For tapping a thread, in a cut: `.cut(on: .top, depth: 8) { Hole.tap(.m4) }`.
    public static func tap(_ size: Metric) -> HoleProfile { tap(size, depth: 0).profile() }

    /// Any round hole, in a cut. `tip` ends it in the cone a drill leaves, below the cut's `depth`:
    /// `.cut(on: .top, depth: 12) { Hole.drilled(d: 5, tip: 118) }`.
    public static func drilled(d diameter: Double, tip: Double? = nil) -> HoleProfile {
        drilled(d: diameter, depth: 0, tip: tip).profile()
    }

    /// A clearance hole with a bore for the head at the surface, in a cut: `.cut(on: .top) { Hole.counterbore(.m3) }`.
    public static func counterbore(_ size: Metric, head: Head = .socket, fit: Metric.Fit = .normal,
                                   gap: Double = 0.5, sink: Double = 0) -> HoleProfile {
        counterbore(size, depth: 0, head: head, fit: fit, gap: gap, sink: sink).profile()
    }

    /// A clearance hole with a 90° cone at the surface, in a cut. The same as `Countersink(.m3)`.
    public static func countersink(_ size: Metric, fit: Metric.Fit = .normal, gap: Double = 0.2) -> HoleProfile {
        countersink(size, depth: 0, fit: fit, gap: gap).profile()
    }

    /// For a heat-set insert, in a cut: `.cut(on: .top) { Hole.insert(.m3) }`. It is as deep as the insert needs, 1 mm more
    /// than its length, and never deeper than the cut.
    // `let hole = Hole.insert(.m3)` stays the solid it always was
    @_disfavoredOverload public static func insert(_ size: Metric, style: HeatSetInsert.Style = .regular, length: Double? = nil) -> HoleProfile {
        let hole: Hole = insert(size, style: style, length: length)
        return hole.profile(longest: hole.depth)
    }

    /// A hex pocket at the surface a nut drops into, with the clearance hole below it, in a cut: `.cut(on: .bottom) { Hole.nutTrap(.m3) }`.
    /// A corner points along x; turn it with `.rotated(30)`.
    public static func nutTrap(_ size: Metric, style: HexNut.Style = .regular, gap: Double = 0.15) -> HoleProfile {
        nutTrap(size, depth: 0, style: style, gap: gap).profile()
    }

    func profile(longest: Double? = nil) -> HoleProfile {
        switch kind {
        case .plain(let d): HoleProfile(d: d, longest: longest)
        case .drilled(let d, let tip): HoleProfile(d: d, tip: tip)
        case .counterbore(let d, let bore, let deep): HoleProfile(d: d, opening: .bore(diameter: bore, depth: deep))
        case .countersink(let d, let top): HoleProfile(d: d, opening: .cone(diameter: top))
        case .nutTrap(let d, let flats, let pocket): HoleProfile(d: d, opening: .hex(acrossFlats: flats, depth: pocket))
        }
    }
}

extension Countersink {
    /// For a countersunk screw, in a cut on any side: a clearance hole with a 90° cone, so an ISO 10642 head ends flush with
    /// the surface. `gap` is the room around the cone, per side, for a printed part.
    ///
    /// ```swift
    /// Box(40, 20, 6).cut(on: .bottom, from: .top) { Countersink(.m3).at(y: -5) }
    /// ```
    public init(_ size: Metric, fit: Metric.Fit = .normal, gap: Double = 0.2) {
        let head = CountersunkScrew.head(size)?.diameter ?? size.diameter * 2.24  // ISO 10642's proportion below M3
        self.init(d: size.clearance(fit), head: head + 2 * gap)
    }
}

// MARK: - Holes for screws

/// The head of the screw a hole is for.
public enum ScrewHead: Sendable {
    /// A cone at the surface, for the head of a `CountersunkScrew` to end flush with it.
    case countersunk
    /// A bore for the head of a `SocketHeadScrew`.
    case socket
    /// A bore for the head of a `ButtonHeadScrew`.
    case button
}

extension Solid {
    /// A hole a screw passes through, on any side, with room for its head when it is given:
    ///
    /// ```swift
    /// Box(60, 40, 10)
    ///     .hole(.m3, on: .top)                            // in the middle
    ///     .hole(.m3, on: .top, at: (20, 0), head: .countersunk)
    /// ```
    ///
    /// `at`, `depth` and `tip` are those of `hole` with a diameter. The depth is from the surface, the head included, and the
    /// room for the head is always whole. For a thread, use `.hole(Metric.m3.tapDrill, on: .top)`.
    public func hole(_ size: Metric, on side: Side, from origin: Origin = .center, at points: (Double, Double)...,
                      head: ScrewHead? = nil, fit: Metric.Fit = .normal, depth: Depth = .wall, tip: Double? = nil,
                      file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        hole(Hole.passing(size, head, fit).pointed(tip), on: side, from: origin, at: .places(points), depth: depth, file: file, line: line, column: column)
    }

    /// The same screw hole at each point: `.hole(.m3, on: .top, at: .corners(50, 30))`.
    public func hole(_ size: Metric, on side: Side, from origin: Origin = .center, at points: [SIMD2<Double>],
                      head: ScrewHead? = nil, fit: Metric.Fit = .normal, depth: Depth = .wall, tip: Double? = nil,
                      file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        hole(Hole.passing(size, head, fit).pointed(tip), on: side, from: origin, at: points, depth: depth, file: file, line: line, column: column)
    }
}

extension Hole {
    fileprivate static func passing(_ size: Metric, _ head: ScrewHead?, _ fit: Metric.Fit) -> HoleProfile {
        switch head {
        case nil: clearance(size, fit: fit)
        case .countersunk: countersink(size, fit: fit)
        case .socket: counterbore(size, head: .socket, fit: fit)
        case .button: counterbore(size, head: .button, fit: fit)
        }
    }
}

// MARK: - Placing copies

extension Solid {
    /// One copy at each point, as a group: `Hole.insert(.m3).at(Pattern.corners(50, 30)).offset(z: top)`.
    public func at(_ points: [SIMD2<Double>]) -> Group {
        let copies = points.map { (x: $0.x, y: $0.y) }
        return Group {
            for p in copies { self.offset(x: p.x, y: p.y) }
        }
    }
}

/// Points to place copies at. After `at:` they can be written without it: `at: .corners(50, 30)`.
public enum Pattern {
    /// The four corners of a rectangle centred on the origin, measured between the points.
    public static func corners(_ width: Double, _ depth: Double) -> [SIMD2<Double>] { .corners(width, depth) }

    /// Evenly round a circle, the first on +X.
    public static func circle(_ count: Int, d diameter: Double, startingAt degrees: Double = 0) -> [SIMD2<Double>] {
        .circle(count, d: diameter, startingAt: degrees)
    }

    /// For a `let count = 6`, which is a Double.
    @_disfavoredOverload public static func circle(_ count: Double, d diameter: Double, startingAt degrees: Double = 0) -> [SIMD2<Double>] {
        .circle(count, d: diameter, startingAt: degrees)
    }

    /// `count` points in a line along X, or `along: .y`, `spacing` apart, centred on the origin.
    public static func row(_ count: Int, spacing: Double, along axis: Axis = .x) -> [SIMD2<Double>] {
        .row(count, spacing: spacing, along: axis)
    }

    @_disfavoredOverload public static func row(_ count: Double, spacing: Double, along axis: Axis = .x) -> [SIMD2<Double>] {
        .row(count, spacing: spacing, along: axis)
    }

    /// `columns` along X by `rows` along Y, `spacing` apart both ways, centred on the origin:
    /// `Cylinder(d: 5, h: 2).at(Pattern.grid(4, 2, spacing: 8))`. The points go row by row, the front one first.
    public static func grid(_ columns: Int, _ rows: Int, spacing: Double) -> [SIMD2<Double>] {
        .grid(columns, rows, spacing: spacing)
    }

    @_disfavoredOverload public static func grid(_ columns: Double, _ rows: Double, spacing: Double) -> [SIMD2<Double>] {
        .grid(columns, rows, spacing: spacing)
    }
}
