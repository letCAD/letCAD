import Foundation
import Shapes

// Screws stand on the Z axis with their shank going down from z = 0, so z = 0 is the surface they're
// screwed into: the underside of the head for socket and button heads, the top of the head for countersunk
// ones, which sit flush. `length` is measured as the standards do: under the head, or overall for countersunk.
//
//     SocketHeadScrew(.m3, length: 10).offset(z: lidTop).ghost("screws")
//
// The thread is left smooth at its nominal diameter, which is what a clearance check needs and builds fast.
// `threaded: true` cuts a real ISO thread, slow but right for a printed screw or a close look.

// ISO 4762 (DIN 912)
public struct SocketHeadScrew: Solid {
    public var thread: Metric
    public var length: Double
    public var threaded: Bool

    public init(_ size: Metric, length: Double, threaded: Bool = false) {
        (self.thread, self.length, self.threaded) = (size, length, threaded)
    }

    public struct Head: Sendable, Equatable {
        public var diameter, height, key, socketDepth: Double

        public init(diameter: Double, height: Double, key: Double, socketDepth: Double) {
            (self.diameter, self.height, self.key, self.socketDepth) = (diameter, height, key, socketDepth)
        }
    }

    // largest head diameter, head height, hex key across flats, smallest socket depth
    public static func head(_ size: Metric) -> Head {
        let (dk, t): (Double, Double) = switch size {
        case .m2: (3.8, 1)
        case .m2_5: (4.5, 1.1)
        case .m3: (5.5, 1.3)
        case .m4: (7, 2)
        case .m5: (8.5, 2.5)
        case .m6: (10, 3)
        case .m8: (13, 4)
        case .m10: (16, 5)
        case .m12: (18, 6)
        }
        return Head(diameter: dk, height: size.diameter, key: size.socketHeadKey, socketDepth: t)
    }

    public var head: Head { Self.head(thread) }

    public var body: some Solid {
        let h = head
        Shank(size: thread, length: length, threaded: threaded)
        Cylinder(d: h.diameter, h: h.height)
            .subtracting { Extruded(.regular(6, acrossFlats: h.key), h: h.socketDepth + 1).offset(z: h.height - h.socketDepth) }
    }
}

// ISO 7380-1, M3 and up: the standard has no smaller ones
public struct ButtonHeadScrew: Solid {
    public var thread: Metric
    public var length: Double
    public var threaded: Bool

    public init(_ size: Metric, length: Double, threaded: Bool = false) {
        (self.thread, self.length, self.threaded) = (size, length, threaded)
    }

    public static func head(_ size: Metric) -> SocketHeadScrew.Head? {
        let sizes: (Double, Double, Double, Double)? = switch size {
        case .m2, .m2_5: nil
        case .m3: (5.7, 1.65, 2, 1.04)
        case .m4: (7.6, 2.2, 2.5, 1.3)
        case .m5: (9.5, 2.75, 3, 1.56)
        case .m6: (10.5, 3.3, 4, 2.08)
        case .m8: (14, 4.4, 5, 2.6)
        case .m10: (17.5, 5.5, 6, 3.12)
        case .m12: (21, 6.6, 8, 4.16)
        }
        return sizes.map { SocketHeadScrew.Head(diameter: $0.0, height: $0.1, key: $0.2, socketDepth: $0.3) }
    }

    public var head: SocketHeadScrew.Head? { Self.head(thread) }

    public var body: some Solid {
        if let h = head {
            Shank(size: thread, length: length, threaded: threaded)
            Revolved(dome(diameter: h.diameter, height: h.height))
                .subtracting { Extruded(.regular(6, acrossFlats: h.key), h: h.socketDepth + 1).offset(z: h.height - h.socketDepth) }
        } else {
            Unavailable("ISO 7380 has no \(thread) button head screw, it starts at M3")
        }
    }
}

// ISO 10642 (DIN 7991), 90° head, M3 and up. `length` is overall, head included
public struct CountersunkScrew: Solid {
    public var thread: Metric
    public var length: Double
    public var threaded: Bool

    public init(_ size: Metric, length: Double, threaded: Bool = false) {
        (self.thread, self.length, self.threaded) = (size, length, threaded)
    }

    // the head's theoretical sharp diameter, which is what a countersink is cut to
    public static func head(_ size: Metric) -> SocketHeadScrew.Head? {
        let sizes: (Double, Double, Double, Double)? = switch size {
        case .m2, .m2_5: nil
        case .m3: (6.72, 1.86, 2, 1.1)
        case .m4: (8.96, 2.48, 2.5, 1.5)
        case .m5: (11.2, 3.1, 3, 1.9)
        case .m6: (13.44, 3.72, 4, 2.2)
        case .m8: (17.92, 4.96, 5, 3)
        case .m10: (22.4, 6.2, 6, 3.6)
        case .m12: (26.88, 7.44, 8, 4.3)
        }
        return sizes.map { SocketHeadScrew.Head(diameter: $0.0, height: $0.1, key: $0.2, socketDepth: $0.3) }
    }

    public var head: SocketHeadScrew.Head? { Self.head(thread) }

    public var body: some Solid {
        if let h = head {
            Shank(size: thread, length: length - h.height, threaded: threaded).offset(z: -h.height)
            Cone(d1: thread.diameter, d2: h.diameter, h: h.height).offset(z: -h.height)
                .subtracting { Extruded(.regular(6, acrossFlats: h.key), h: h.socketDepth + 1).offset(z: -h.socketDepth) }
        } else {
            Unavailable("ISO 10642 has no \(thread) countersunk screw, it starts at M3")
        }
    }
}

public typealias ISO4762 = SocketHeadScrew
public typealias ISO7380 = ButtonHeadScrew
public typealias ISO10642 = CountersunkScrew

// A threaded rod from z = 0 down to -length. Smooth at the nominal diameter, or with an ISO 68-1 thread
struct Shank: Solid {
    var size: Metric
    var length: Double
    var threaded: Bool

    // ISO 68-1: an external thread's minor diameter is d - 1.2269 P, its crest P / 8 wide
    var minor: Double { size.diameter - 1.22687 * size.pitch }

    var body: some Solid {
        if threaded {
            Cylinder(d: minor, h: length).offset(z: -length)
                .threaded(core: minor / 2, depth: (size.diameter - minor) / 2, pitch: size.pitch, crest: size.pitch / 8, from: -length, to: 0)
        } else {
            Cylinder(d: size.diameter, h: length).offset(z: -length)
        }
    }
}

// a dome's half section for `Revolved`: a circular arc from the rim at z = 0 to the top on the axis
func dome(diameter: Double, height: Double) -> Outline {
    let r = diameter / 2
    let centre = (height * height - r * r) / (2 * height)  // on the axis, below the rim for a low dome
    let radius = height - centre
    let a = (atan2(-centre, r) + .pi / 2) / 2  // halfway from the rim to the top
    return Outline(from: [0, 0], .line(to: [r, 0]), .arc(through: [radius * cos(a), centre + radius * sin(a)], to: [0, height]))
}
