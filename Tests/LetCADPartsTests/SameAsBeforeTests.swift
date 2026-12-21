import Foundation
import LetCADParts
import LetCAD
import Testing

// The parts that are now drawn by their rules, against the hand-computed geometry they replaced: the T-slot
// extrusion's section by points turned with sin and cos, the button head's dome by atan2, and the bearing's
// shield recesses by a loop of offsets. Each must give the same solid, to a hundredth of a mm³.
private func same(_ a: Double?, _ b: Double?) -> Bool {
    guard let a, let b else { return false }
    return abs(a - b) < 0.01
}

// MARK: - Before

private enum Before {
    // Extrusion.section and body, as they were
    static func extrusion(units: Int, length: Double) -> some Solid {
        let (h, o, c) = (10.0, 6.2 / 2, 11.0 / 2)
        let lipEnd = h - 1.8, bottom = h - 6.1
        let flank = lipEnd - 1
        let notch: [SIMD2<Double>] = [
            [h, -o], [lipEnd, -o], [lipEnd, -c], [flank, -c], [flank - (c - o), -o], [bottom, -o],
            [bottom, o], [flank - (c - o), o], [flank, c], [lipEnd, c], [lipEnd, o], [h, o],
        ]
        var points: [SIMD2<Double>] = []
        for side in 0..<4 {
            let a = Double(side) * .pi / 2
            let turn = { (p: SIMD2<Double>) in SIMD2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a)) }
            points += ([SIMD2(h, -h)] + notch).map(turn)
        }
        let section = Outline(points)
        return Group {
            for i in 0..<units {
                Extruded(section, h: length).offset(y: (Double(i) - Double(units - 1) / 2) * 20)
            }
        }
        .subtracting {
            for i in 0..<units {
                Cylinder(d: 4.2, h: length + 2).offset(y: (Double(i) - Double(units - 1) / 2) * 20, z: -1)
            }
        }
    }

    // the old `dome`, turned, with the socket cut, on its shank
    static func buttonHead(_ size: Metric, length: Double) -> some Solid {
        let head = ButtonHeadScrew.head(size)!
        let r = head.diameter / 2, height = head.height
        let centre = (height * height - r * r) / (2 * height)
        let radius = height - centre
        let a = (atan2(-centre, r) + .pi / 2) / 2
        let dome = Outline(from: [0, 0], .line(to: [r, 0]), .arc(through: [radius * cos(a), centre + radius * sin(a)], to: [0, height]))
        return Group {
            Cylinder(d: size.diameter, h: length).offset(z: -length)
            Revolved(dome)
                .subtracting { Extruded(.regular(6, acrossFlats: head.key), h: head.socketDepth + 1).offset(z: head.height - head.socketDepth) }
        }
    }

    // Bearing.body, as it was
    static func bearing(_ size: Bearing.Size) -> some Solid {
        let (bore, outer, width) = size.dimensions
        let ring = (outer - bore) / 2
        let s = (inner: bore + ring * 0.6, outer: outer - ring * 0.6, recess: min(0.3, width * 0.06))
        return Cylinder(d: outer, h: width)
            .subtracting {
                Cylinder(d: bore, h: width + 2).offset(z: -1)
                for z in [-1, width - s.recess] {
                    Cylinder(d: s.outer, h: s.recess + 1).offset(z: z)
                        .subtracting { Cylinder(d: s.inner, h: s.recess + 3).offset(z: z - 1) }
                }
            }
    }
}

// MARK: - Now, against before

@Suite(.serialized) struct SameAsBeforeTests {
    @Test func extrusionDrawnByItsSlotIsTheSame() {
        let profiles: [(Extrusion.Size, Int)] = [(.p2020, 1), (.p2040, 2), (.p2080, 4)]
        for (profile, units) in profiles {
            let now = Extrusion(profile, length: 30)
            #expect(now.build().issues.isEmpty)
            #expect(same(now.volume, Before.extrusion(units: units, length: 30).volume))
            #expect(same(now.size?.y, Double(units) * 20))
        }
    }

    @Test func buttonHeadDomeDrawnByItsRulesIsTheSame() {
        for size in [Metric.m3, .m4, .m5, .m8] {
            let now = ButtonHeadScrew(size, length: 10)
            #expect(now.build().issues.isEmpty)
            #expect(same(now.volume, Before.buttonHead(size, length: 10).volume))
        }
    }

    @Test func bearingWithNamedRecessesIsTheSame() {
        for size in [Bearing.Size.mr63, .b608, .b6202] {
            #expect(same(Bearing(size).volume, Before.bearing(size).volume))
        }
    }
}
