import Foundation
import OCCTSwift
import Testing
@testable import LetCAD

// `Outline { rules }`: the sketch solver, on its own and as the fahlo housing's cross-section

private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) < tolerance }
private func near(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ tolerance: Double = 1e-6) -> Bool { near(a.x, b.x, tolerance) && near(a.y, b.y, tolerance) }

// the corners of an outline, where each segment ends
private func ends(_ o: Outline) -> [SIMD2<Double>] { o.segments.map(\.end) }

// MARK: - The housing's cross-section, by hand and by its rules

// As in fahlo's Housing.swift, `Outside.section`: a circle of radius r whose sides bend over into straight ones
// at (±halfW, straight). The bend is a B-spline from where a line from the corner touches the circle, with
// its inner poles at 0.45 of that line.
private func handSection(r: Double, halfW: Double, straight: Double) -> [SIMD2<Double>] {
    let angle = atan2(straight, halfW) - acos(r / hypot(halfW, straight))
    let (tx, tz) = (r * cos(angle), r * sin(angle))
    let reach = 0.45 * hypot(halfW - tx, straight - tz)
    let poles = [SIMD2(tx, tz), SIMD2(tx - reach * sin(angle), tz + reach * cos(angle)), SIMD2(halfW, straight - reach), SIMD2(halfW, straight)]
    var right: [SIMD2<Double>] = (0...200).map { i in
        let t = -Double.pi / 2 + (angle + .pi / 2) * Double(i) / 200
        return SIMD2(cos(t), sin(t)) * r
    }
    right += (1...200).map { i in  // four poles: a Bézier curve
        let t = Double(i) / 200, u = 1 - t
        return poles[0] * (u * u * u) + poles[1] * (3 * u * u * t) + poles[2] * (3 * u * t * t) + poles[3] * (t * t * t)
    }
    return right.reversed().map { SIMD2(-$0.x, $0.y) } + right
}

// The same section written as what it must be: the tube's arc, a bend that leaves it without a kink and
// reaches the saddle's corner going straight up, and the lid across. The bend's radius is whatever that
// takes, and it straightens and turns the other way when the tube is wider than the saddle.
func housingSection(r: Double, halfW: Double, straight: Double) -> Outline {
    Outline(mirroredAcross: .y) {
        let tube = Arc("tube"), bend = Arc("bend"), lid = Line("lid")
        tube.start == [0, -r]
        tube.center == .origin
        bend.tangent(to: tube)
        bend.end == [halfW, straight]
        bend.endHeading == 90
        lid.horizontal
        lid.end.x == 0
    }
}

// how far the furthest point of one is from the other, below the lid
private func gap(_ a: [SIMD2<Double>], _ b: [SIMD2<Double>]) -> Double {
    func toSegment(_ p: SIMD2<Double>, _ s: SIMD2<Double>, _ e: SIMD2<Double>) -> Double {
        let d = e - s, l = (d * d).sum()
        let t = l > 0 ? max(0, min(1, ((p - s) * d).sum() / l)) : 0
        let q = s + d * t - p
        return (q * q).sum().squareRoot()
    }
    return a.map { p in zip(b, b.dropFirst()).map { toSegment(p, $0, $1) }.min() ?? .infinity }.max() ?? 0
}

// the housing's sizes: a 38 mm saddle, and the tube from the cap's collar down to the battery's
private let halfW = 19.0
private func straight(collarR: Double, tubeR: Double) -> Double {
    let clear = 1.08 * collarR
    return max(tubeR - 1, max(0, clear * clear - halfW * halfW).squareRoot())
}

@Suite(.serialized) struct ConstraintTests {
    @Test func aRectangleFromItsRules() {
        let o = Outline {
            let bottom = Line(), right = Line(), top = Line(), left = Line()
            bottom.horizontal; top.horizontal; right.vertical; left.vertical
            bottom.start == [0, 0]
            bottom.length == 30; right.length == 20
        }
        #expect(o.notes.isEmpty)
        #expect(near(o.start, [0, 0]))
        let corners = ends(o)
        #expect(corners.count == 4)
        let rectangle: [SIMD2<Double>] = [[30, 0], [30, 20], [0, 20], [0, 0]]
        #expect(zip(corners, rectangle).allSatisfy { near($0, $1) })
        let made = render(Extruded(o, h: 5))
        #expect(made.issues.isEmpty)
        let box: Double = 30 * 20 * 5
        #expect(near(made.solids.first?.volume ?? 0, box, 1e-3))
    }

    @Test func tangentArcsMakeASlot() {
        let o = Outline {
            let bottom = Line(), right = Arc(r: 6), top = Line(), left = Arc(r: 6)
            bottom.horizontal
            bottom.start == [-10, -6]
            bottom.length == 20
            right.tangent(to: bottom); top.tangent(to: right); left.tangent(to: top); bottom.tangent(to: left)
        }
        #expect(o.notes.isEmpty)
        let corners = ends(o)
        let slotEnds: [SIMD2<Double>] = [[10, -6], [10, 6], [-10, 6], [-10, -6]]
        #expect(zip(corners, slotEnds).allSatisfy { near($0, $1) })
        let made = render(Extruded(o, h: 2))
        #expect(made.issues.isEmpty)
        let slot: Double = (20 * 12 + Double.pi * 36) * 2
        #expect(near(made.solids.first?.volume ?? 0, slot, 1e-2))
    }

    @Test func roundedCornersFollowTheirSides() {
        // an equilateral triangle with 2 mm fillets, from its sides' lengths and one heading
        let o = Outline {
            let a = Line(), f1 = Arc(r: 2), b = Line(), f2 = Arc(r: 2), c = Line(), f3 = Arc(r: 2)
            a.start == [0, 0]; a.heading == 0; a.length == 20
            f1.tangent(to: a); b.tangent(to: f1); f2.tangent(to: b); c.tangent(to: f2); f3.tangent(to: c); a.tangent(to: f3)
            b.length == 20; c.length == 20
        }
        #expect(o.notes.isEmpty)
        #expect(o.segments.count == 6)
    }

    // MARK: - The fahlo housing

    @Test func theHousingSectionKeepsItsTangents() throws {
        for (collarR, tubeR) in [(21.5, 19.0), (22.0, 17.5), (20.0, 15.0)] {
            for r in [collarR, (collarR + tubeR) / 2, tubeR] {
                let top = straight(collarR: collarR, tubeR: tubeR)
                let o = housingSection(r: r, halfW: halfW, straight: top)
                #expect(o.solved && o.notes.isEmpty, "r = \(r): \(o.notes)")
                // tube, bend, lid, then the mirror image: lid, bend, tube
                #expect(o.segments.count == 6)
                #expect(near(o.start, [0, -r]))
                guard case .arc(let m, let tubeEnd) = o.segments[0] else {
                    Issue.record("the tube is an arc")
                    continue
                }
                #expect(near((m * m).sum().squareRoot(), r) && near((tubeEnd * tubeEnd).sum().squareRoot(), r))
                #expect(near(o.segments[1].end, [halfW, top]))
                #expect(near(o.segments[2].end, [0, top]))
                // the bend leaves the tube square to its radius, and reaches the corner going straight up
                let bend = o.segments[1]
                switch bend {
                case .arc(let middle, let end):
                    let c = center(tubeEnd, middle, end)
                    #expect(abs(cross(tubeEnd, c - tubeEnd)) < 1e-6 * r * r)  // the bend's centre is on the tube's radius
                    #expect(near(c.y, end.y))  // and level with the corner, so it arrives vertical
                case .line(let end):
                    #expect(near(r, halfW, 1e-6) && near(end, [halfW, top]))  // straight only when the tube is as wide as the saddle
                default:
                    Issue.record("the bend is an arc or a line")
                }
            }
        }
    }

    @Test func theHousingSectionIsCloseToTheHandMadeOne() {
        // both are tangent at the tube and vertical at the corner; in between the B-spline's 0.45 is a guess
        var report: [String] = []
        for r in [17.0, 19.0, 21.5] {
            let top = straight(collarR: 21.5, tubeR: 19)
            let solved = housingSection(r: r, halfW: halfW, straight: top).points
            let hand = handSection(r: r, halfW: halfW, straight: top)
            let below = solved.filter { $0.y < top - 1e-9 }
            let apart = max(gap(below, hand), gap(hand, solved + [solved[0]]))
            report.append("r \(r): \(String(format: "%.2f", apart)) mm")
            #expect(apart < 0.5, "r = \(r): \(apart) mm apart")
        }
        print("Housing section, solved against hand-made: " + report.joined(separator: ", "))
    }

    @Test func theHousingLoftsThroughSolvedSections() throws {
        // as `Outside` does, from the cap's collar to the tube: the same segments at every radius
        let (collarR, tubeR) = (21.5, 18.5)
        let top = straight(collarR: collarR, tubeR: tubeR)
        let sections = (0...6).map { i -> (z: Double, outline: Outline) in
            let t = Double(i) / 6
            let ease = t * t * t * (10 - 15 * t + 6 * t * t)
            return (z: 12 * t, outline: housingSection(r: collarR + (tubeR - collarR) * ease, halfW: halfW, straight: top))
        }
        let made = render(Loft(sections))
        #expect(made.issues.isEmpty, "\(made.issues)")
        let volume = try #require(made.solids.first?.volume)
        let least: Double = 12 * Double.pi * tubeR * tubeR, most: Double = 24 * collarR * (top + collarR)
        #expect(volume > least && volume < most)
        #expect(render(Extruded(sections[0].outline, h: 6.5)).issues.isEmpty)
    }

    @Test func aSketchSolvesFastEnoughToDragASlider() {
        // the quickest of a few rounds, so other tests sharing the machine don't count; about 0.2 ms optimised
        // and 3 to 11 ms in a debug build on CI, so the bound only catches a solver that got far slower
        let rounds = (0..<5).map { _ -> Double in
            let start = Date()
            for i in 0..<20 { _ = housingSection(r: 17 + Double(i) / 4, halfW: halfW, straight: 18) }
            return Date().timeIntervalSince(start) / 20
        }
        let each = rounds.min() ?? .infinity
        #if DEBUG
        let bound = 0.05
        #else
        let bound = 0.005
        #endif
        #expect(each < bound, "\(each * 1000) ms each")
    }

    // MARK: - Saying what is wrong

    @Test func whatIsLeftFreeIsNamed() {
        let o = Outline {
            let bottom = Line("bottom"), right = Line("right"), top = Line("top"), left = Line("left")
            bottom.horizontal; top.horizontal; right.vertical; left.vertical
            bottom.length == 30
        }
        #expect(o.solved)  // still drawn, near where it started
        #expect(o.notes.count == 1)
        #expect(o.notes[0].contains("slide in any direction") && o.notes[0].contains("1 more rule"))
        #expect(o.notes[0].contains("right length") || o.notes[0].contains("left length"))
        #expect(render(Extruded(o, h: 1)).issues.contains { $0.hasPrefix("Outline: Not fully decided") })
    }

    @Test func aRuleDecidedTwiceIsNamed() {
        let o = Outline {
            let bottom = Line(), right = Line(), top = Line("top"), left = Line()
            bottom.horizontal; top.horizontal; right.vertical; left.vertical
            bottom.start == [0, 0]
            bottom.length == 30; right.length == 20; top.length == 30
        }
        #expect(o.solved)
        #expect(o.notes == ["Decided more than once, remove one: top length = 30"])
    }

    @Test func rulesThatCantHoldMakeNothing() {
        let o = Outline {
            let bottom = Line(), right = Line(), top = Line("top"), left = Line()
            bottom.horizontal; top.horizontal; right.vertical; left.vertical
            bottom.start == [0, 0]
            bottom.length == 30; right.length == 20; top.length == 25
        }
        #expect(!o.solved && o.segments.isEmpty)
        #expect(o.notes == ["top length = 25 can't hold together with the rules before it"])
        let made = render(Extruded(o, h: 1))
        #expect(made.solids.isEmpty && made.issues.contains("Outline: top length = 25 can't hold together with the rules before it"))
    }

    @Test func onlyNeighboursCanBeTangent() {
        let o = Outline {
            let a = Line("a"), b = Line(), c = Arc(), d = Line("d")
            a.tangent(to: c)
            b.length == 1
            d.length == 1
        }
        #expect(!o.solved && o.notes[0].contains("a tangent to arc 3"))
    }

    @Test func aMirroredHalfStartsAndEndsOnTheAxis() {
        let o = Outline(mirroredAcross: .y) {
            let side = Line(), lid = Line()
            side.start == [5, 0]; side.vertical; side.length == 10
            lid.horizontal; lid.end.x == 1
        }
        #expect(o.notes.contains { $0.contains("starts and ends on it") })
    }
}

private func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.y - a.y * b.x }

// the centre of the circle through three points
private func center(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> SIMD2<Double> {
    let d = 2 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y))
    let (aa, bb, cc) = ((a * a).sum(), (b * b).sum(), (c * c).sum())
    return SIMD2((aa * (b.y - c.y) + bb * (c.y - a.y) + cc * (a.y - b.y)) / d, (aa * (c.x - b.x) + bb * (a.x - c.x) + cc * (b.x - a.x)) / d)
}
