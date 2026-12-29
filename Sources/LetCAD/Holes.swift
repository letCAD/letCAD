import Foundation

// MARK: - Holes in a side

extension Solid {
    /// A round hole through a side, in its middle. `at` puts it elsewhere, or several, drawn as in `cut(on:)`: as you
    /// look at that side from outside, x to the right, y up.
    ///
    /// ```swift
    /// Box(60, 40, 20)
    ///     .hole(5, on: .top)                           // straight through, in the middle
    ///     .hole(5, on: .top, at: (20, 0), (-20, 0))    // two of them
    ///     .hole(3, on: .front, from: .bottom, at: (0, 6), depth: 12)
    /// ```
    ///
    /// Without a `depth` it goes through the wall a `hollow` made, or through everything when there isn't one. A number is in
    /// mm, from the surface down to where the hole is still at its full width, and `.all` goes through everything.
    ///
    /// The bottom is flat. `tip` ends it in the cone a drill leaves, below the depth, by the drill's angle in degrees: 118 for
    /// most, 135 for hard metal.
    ///
    /// With `import Parts` it takes a screw's size: `.hole(.m3, on: .top, head: .countersunk)`. Other shapes are for `cut(on:)`.
    public func hole(_ diameter: Double, on side: Side, from origin: Origin = .center, at points: (Double, Double)...,
                      depth: Depth = .wall, tip: Double? = nil,
                      file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        hole(HoleProfile(d: diameter, tip: tip), on: side, from: origin, at: .places(points), depth: depth, file: file, line: line, column: column)
    }

    /// The same round hole at each point, such as the corners of a rectangle:
    ///
    /// ```swift
    /// Box(60, 40, 5).hole(3.4, on: .top, at: .corners(50, 30))
    /// ```
    ///
    /// The points can also be a `.circle`, a `.row`, a `.grid`, or a list of your own: `[[10, 0], [-10, 5]]`.
    public func hole(_ diameter: Double, on side: Side, from origin: Origin = .center, at points: [SIMD2<Double>],
                      depth: Depth = .wall, tip: Double? = nil,
                      file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        hole(HoleProfile(d: diameter, tip: tip), on: side, from: origin, at: points, depth: depth, file: file, line: line, column: column)
    }

    // every hole is this cut
    package func hole(_ hole: HoleProfile, on side: Side, from origin: Origin, at points: [SIMD2<Double>], depth: Depth,
                       file: String, line: Int, column: Int) -> Modified {
        cut(on: side, from: origin, depth: depth, file: file, line: line, column: column) {
            for p in points { hole.at(x: p.x, y: p.y) }
        }
    }
}

// MARK: - Points

extension [SIMD2<Double>] {
    /// The points written after `at:`, or the middle when there are none.
    package static func places(_ points: [(Double, Double)]) -> Self {
        points.isEmpty ? [.zero] : points.map { SIMD2($0.0, $0.1) }
    }

    /// The four corners of a rectangle centred on the origin, measured between the points: `at: .corners(50, 30)`.
    public static func corners(_ width: Double, _ depth: Double) -> Self {
        [[-width / 2, -depth / 2], [width / 2, -depth / 2], [width / 2, depth / 2], [-width / 2, depth / 2]]
    }

    /// Evenly round a circle, the first on +X: `at: .circle(6, d: 40)`.
    public static func circle(_ count: Int, d diameter: Double, startingAt degrees: Double = 0) -> Self {
        (0..<Swift.max(count, 0)).map { i in
            let a = (degrees + 360 * Double(i) / Double(count)) * .pi / 180
            return SIMD2(diameter / 2 * cos(a), diameter / 2 * sin(a))
        }
    }

    /// For a `let count = 6`, which is a Double.
    @_disfavoredOverload public static func circle(_ count: Double, d diameter: Double, startingAt degrees: Double = 0) -> Self {
        circle(Int(count.rounded()), d: diameter, startingAt: degrees)
    }

    /// `count` points in a line along X, or `along: .y`, `spacing` apart, centred on the origin: `at: .row(3, spacing: 15)`.
    public static func row(_ count: Int, spacing: Double, along axis: Axis = .x) -> Self {
        (0..<Swift.max(count, 0)).map {
            let d = (Double($0) - Double(count - 1) / 2) * spacing
            return axis == .y ? SIMD2(0, d) : SIMD2(d, 0)
        }
    }

    @_disfavoredOverload public static func row(_ count: Double, spacing: Double, along axis: Axis = .x) -> Self {
        row(Int(count.rounded()), spacing: spacing, along: axis)
    }

    /// `columns` along X by `rows` along Y, `spacing` apart both ways, centred on the origin: `at: .grid(4, 2, spacing: 8)`.
    /// The points go row by row, the front one first.
    public static func grid(_ columns: Int, _ rows: Int, spacing: Double) -> Self {
        row(rows, spacing: spacing, along: .y).flatMap { y in row(columns, spacing: spacing).map { $0 + y } }
    }

    @_disfavoredOverload public static func grid(_ columns: Double, _ rows: Double, spacing: Double) -> Self {
        grid(Int(columns.rounded()), Int(rows.rounded()), spacing: spacing)
    }
}
