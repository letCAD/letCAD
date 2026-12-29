import Foundation
import Kernel
import Testing
@testable import LetCAD

private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-3) -> Bool { abs(a - b) < tolerance }

extension LetCADTests {
    // In the same serialized suite, as OpenCascade isn't safe from several threads at once
    @Suite struct Gears {
        @Test func sizesFollowTheModule() {
            let gear = Gear(teeth: 28, module: 2), ring = Gear(teeth: 72, module: 1, inside: true)
            #expect(gear.pitch == 56 && gear.outer == 60 && gear.root == 51)
            #expect(ring.pitch == 72 && ring.outer == 74.5 && ring.root == 70)
            #expect(gear.distance(to: Gear(teeth: 14, module: 2)) == 42)
            #expect(ring.distance(to: Gear(teeth: 24, module: 1)) == 24 && Gear(teeth: 24, module: 1).distance(to: ring) == 24)
        }

        @Test func everyNumberOfTeethIsOneSolid() throws {
            for inside in [false, true] {
                for teeth in [8, 12, 17, 18, 28, 41, 42, 43, 72, 150] {
                    let gear = Gear(teeth: teeth, module: 1.5, inside: inside)
                    let made = render(gear.extruded(h: 5)), shape = try #require(made.solids.first)
                    #expect(made.issues.isEmpty && made.solids.count == 1 && shape.isValid, "\(gear) \(inside) \(made.issues)")
                    // about as large as its pitch circle, and what the preview draws
                    let area = (shape.volume ?? 0) / 5, circle = Double.pi / 4 * gear.pitch * gear.pitch
                    #expect(area > circle * 0.85 && area < circle * 1.15, "\(gear) \(inside)")
                    let drawn = try #require(gear.contour().first).outer
                    let shown = zip(drawn, drawn.dropFirst() + drawn.prefix(1)).map { ($0.x * $1.y - $1.x * $0.y) / 2 }.reduce(0, +)
                    #expect(near(shown / area, 1, 0.005), "\(gear) \(inside): \(shown) and \(area)")
                }
            }
        }

        // the same tooth joined to a circle one at a time, as three of letCAD Studio's examples drew it before
        @Test func itIsACircleWithATooth() {
            for (teeth, inside) in [(18, false), (28, false), (42, false), (30, true)] {
                let gear = Gear(teeth: teeth, module: 1, inside: inside)
                let joined = Circle(d: gear.root).adding { for i in 0..<teeth { Gear(teeth: teeth, module: 1, inside: inside, only: i...i) } }
                #expect(near(joined.flat.area, gear.flat.area, 0.01), "\(teeth) \(inside)")
            }
        }

        @Test(arguments: [(18, 36), (17, 60), (24, 24)]) func twoRunTogether(count: (Int, Int)) throws {
            // only the teeth around where they meet, which is quicker
            let a = Gear(teeth: count.0, module: 2, only: -4...4), b = Gear(teeth: count.1, module: 2, only: -4...4)
            let one = a.extruded(h: 5)
            for turn in [0.0, 3, 7.5] {  // of the first, in degrees
                func other(_ away: Double) -> Modified {
                    b.rotated(180 + 180 / Double(count.1) - turn * Double(count.0) / Double(count.1)).extruded(h: 5).offset(x: away)
                }
                let turned = one.rotated(turn), away = a.distance(to: b)
                #expect(near(turned.overlap(with: other(away)) ?? 1, 0, 0.02), "\(count) \(turn)")
                let gap = try #require(turned.gap(to: other(away)))
                #expect(gap > 0.02 && gap < 0.12, "\(count) \(turn): \(gap)")
                #expect((turned.overlap(with: other(away - 0.6)) ?? 0) > 0.1)
            }
        }

        @Test func oneTurnsInARing() {
            let ring = Gear(teeth: 48, module: 1, inside: true), planet = Gear(teeth: 18, module: 1)
            let around = Circle(d: 58).subtracting { ring }.extruded(h: 5)
            let turning = planet.extruded(h: 5).offset(x: ring.distance(to: planet))  // a tooth in a gap: both are along x
            #expect(around.build().issues.isEmpty)
            #expect(near(turning.overlap(with: around) ?? 1, 0, 0.02))
            #expect((turning.gap(to: around) ?? 1) < 0.12)
        }

        @Test func helicalOnesNeedOppositeAngles() {
            let a = Gear(teeth: 20, module: 2, only: -4...4)
            let right = a.extruded(h: 10, helix: 20), gap = a.rotated(180 + 9)
            func other(_ helix: Double) -> Modified {
                gap.extruded(h: 10, twist: 10 * tan(helix * .pi / 180) / (a.pitch / 2) * 180 / .pi).offset(x: a.pitch)
            }
            #expect(right.build().issues.isEmpty)
            #expect(near((right.volume ?? 0) / (a.flat.area * 10), 1))
            #expect(near(right.overlap(with: other(-20)) ?? 1, 0, 0.05))
            #expect((right.overlap(with: other(20)) ?? 0) > 1)
        }

        @Test func onlySomeOfTheTeeth() throws {
            let all = Gear(teeth: 24, module: 1.25), some = Gear(teeth: 24, module: 1.25, only: -2...2)
            let box = try #require(render(some.extruded(h: 2)).bounds)
            #expect(near(box.max.x, all.outer / 2, 0.01) && near(box.min.x, -all.root / 2, 0.01))
            #expect(some.flat.area < all.flat.area && some.flat.area > .pi / 4 * all.root * all.root)
            #expect(near(Gear(teeth: 24, module: 1.25, only: 0...30).flat.area, all.flat.area))
        }

        @Test func onesThatCantBeSaySo() {
            for gear in [Gear(teeth: 2, module: 1), Gear(teeth: 0, module: 1), Gear(teeth: -3, module: 1), Gear(teeth: 20, module: 0), Gear(teeth: 20, module: 1, play: 5)] {
                let made = render(gear.extruded(h: 5))
                #expect(!made.issues.isEmpty && made.solids.isEmpty, "\(gear)")
            }
        }

        @Test func thePreviewIsTheSameSize() throws {
            for solid in [Gear(teeth: 28, module: 2).extruded(h: 12, helix: 20), Gear(teeth: 72, module: 1, inside: true).extruded(h: 5), Gear(teeth: 24, module: 1.25, only: -6...2).extruded(h: 5)] {
                let exact = try #require(render(solid).bounds), shown = try #require(sketched(solid).bounds)
                #expect((0..<3).allSatisfy { near(exact.min[$0], shown.min[$0], 0.05) && near(exact.max[$0], shown.max[$0], 0.05) })
                #expect(sketched(solid).issues.isEmpty)
            }
        }
    }
}
