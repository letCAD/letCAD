import LetCAD

/// A screw that cuts its own thread in plastic, so it needs no nut and no insert. It stands like `SocketHeadScrew`: the
/// underside of the head on z = 0, and `length` below it.
///
/// ```swift
/// lid.cut(on: .top) { Hole.counterbore(.d3) }              // it passes through one part
/// post.cut(on: .top, depth: 8) { Hole.pilot(.d3) }         // and bites into the other
/// SelfTappingScrew(.d3, length: 10).offset(z: top).ghost()
/// ```
///
/// The thread is left smooth at its outside diameter, so in a pilot hole it overlaps the plastic, as the real one does.
///
/// These screws have no ISO standard. The head is the one of an ISO 4762 screw, M2.5's for the 2.6 mm size. Makers differ,
/// so measure yours.
public struct SelfTappingScrew: Solid {
    /// The outside diameter of the thread. Shops write 2.6 mm as M2.6, BT2.6 or ST2.6.
    public enum Size: Double, Sendable, CaseIterable, Comparable {
        case d2 = 2, d2_6 = 2.6, d3 = 3

        /// The nearest size to a diameter in mm, for a slider that holds a plain number.
        public init(_ diameter: Double) {
            self = Self.allCases.min { abs($0.rawValue - diameter) < abs($1.rawValue - diameter) }!
        }

        public static func < (a: Size, b: Size) -> Bool { a.rawValue < b.rawValue }

        public var diameter: Double { rawValue }

        /// The hole to print for the thread to bite into: 0.85 of the diameter. EJOT advises 0.8 for ABS, and Bambu Lab's
        /// tests of upright holes came to 0.8 for PETG and 0.85 to 0.9 for PLA.
        public var pilot: Double {
            switch self {
            case .d2: 1.7
            case .d2_6: 2.2
            case .d3: 2.55
            }
        }

        /// The hole it passes through without biting: as much wider as ISO 273 has it from M2 to M3.
        public func clearance(_ fit: Metric.Fit = .normal) -> Double {
            switch self {
            case .d2: Metric.m2.clearance(fit)
            case .d2_6: ((Metric.m2_5.clearance(fit) + 0.1) * 10).rounded() / 10
            case .d3: Metric.m3.clearance(fit)
            }
        }

        public var head: SocketHeadScrew.Head {
            switch self {
            case .d2: SocketHeadScrew.head(.m2)
            case .d2_6: SocketHeadScrew.head(.m2_5)
            case .d3: SocketHeadScrew.head(.m3)
            }
        }
    }

    public var type: Size
    public var length: Double

    public init(_ size: Size, length: Double) { (self.type, self.length) = (size, length) }

    public var diameter: Double { type.diameter }
    public var head: SocketHeadScrew.Head { type.head }

    public var body: some Solid {
        Cylinder(d: diameter, h: length).offset(z: -length)
        Cylinder(d: head.diameter, h: head.height)
            .subtracting { Extruded(.regular(6, acrossFlats: head.key), h: head.socketDepth + 1).offset(z: head.height - head.socketDepth) }
    }
}

// MARK: - Its holes

extension Hole {
    /// For a self-tapping screw to bite into. Give it a mm more than the screw goes in, for the plastic it pushes down.
    public static func pilot(_ size: SelfTappingScrew.Size, depth: Double) -> Hole {
        Hole(kind: .plain(diameter: size.pilot), depth: depth)
    }

    /// Through a part, for a self-tapping screw to pass.
    public static func clearance(_ size: SelfTappingScrew.Size, depth: Double, fit: Metric.Fit = .normal) -> Hole {
        Hole(kind: .plain(diameter: size.clearance(fit)), depth: depth)
    }

    /// A clearance hole with a bore for a self-tapping screw's head, deep enough that the head ends `sink` below the surface.
    public static func counterbore(_ size: SelfTappingScrew.Size, depth: Double, fit: Metric.Fit = .normal,
                                   gap: Double = 0.5, sink: Double = 0) -> Hole {
        Hole(kind: .counterbore(hole: size.clearance(fit), bore: size.head.diameter + 2 * gap, boreDepth: size.head.height + sink), depth: depth)
    }

    /// For a self-tapping screw to bite into, in a cut: `.cut(on: .top, depth: 8) { Hole.pilot(.d3) }`.
    public static func pilot(_ size: SelfTappingScrew.Size) -> HoleProfile { pilot(size, depth: 0).profile() }

    /// Through a part, for a self-tapping screw to pass, in a cut: `.cut(on: .top) { Hole.clearance(.d3) }`.
    public static func clearance(_ size: SelfTappingScrew.Size, fit: Metric.Fit = .normal) -> HoleProfile {
        clearance(size, depth: 0, fit: fit).profile()
    }

    /// A clearance hole with a bore for a self-tapping screw's head, in a cut: `.cut(on: .top) { Hole.counterbore(.d3) }`.
    public static func counterbore(_ size: SelfTappingScrew.Size, fit: Metric.Fit = .normal, gap: Double = 0.5, sink: Double = 0) -> HoleProfile {
        counterbore(size, depth: 0, fit: fit, gap: gap, sink: sink).profile()
    }
}
