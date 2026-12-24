import Foundation
import OCCTSwift
import Testing
@testable import LetCAD

private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-3) -> Bool { abs(a - b) < tolerance }
private func volume(_ solid: some Solid) -> Double { render(solid).solids.first?.volume ?? -1 }

extension LetCADTests {
    // Sketches: what they are made into, combined, and stood up. In the same serialized suite, as OpenCascade isn't safe from
    // several threads at once
    @Suite struct Sketches {
        // MARK: - Twist and scale

        @Test func twistKeepsTheVolume() {
            let star = Outline((0..<12).map { i in
                let a = Double(i) * .pi / 6, r = i % 2 == 0 ? 10.0 : 6.0
                return SIMD2(r * cos(a), r * sin(a))
            })
            let profiles: [(any Profile, Double)] = [
                (Rectangle(20, 20), 400), (Outline.regular(6, acrossFlats: 20), 200 * 3.0.squareRoot()), (star, 180),
                (Slot(20, 6), 14 * 6 + .pi * 9), (Circle(d: 6).at(x: 10), .pi * 9),
                (Rectangle(20, 20).subtracting { Circle(d: 8) }, 400 - .pi * 16), (Rectangle(20, 20).fillet(3), 400 - (4 - .pi) * 9),
            ]
            for (profile, area) in profiles {
                for twist in [1.0, 90, -45, 720] {
                    let made = render(Extruded(any: profile, 30, twist, 1, false))
                    #expect(made.issues.isEmpty && made.solids.count == 1, "\(profile) \(twist)° \(made.issues)")
                    #expect(near((made.solids.first?.volume ?? 0) / (area * 30), 1), "\(profile) \(twist)°")
                }
            }
        }

        @Test func twistTurnsCounterclockwise() throws {
            // a thin bar along x: a quarter turn puts its top along y
            let bar = Extruded(Rectangle(20, 2).at(x: 10), h: 40, twist: 90)
            let top = try #require(render(bar.intersecting { Box(100, 100, 0.1).offset(z: 39.9) }).bounds)
            #expect(top.max.y > 19 && top.min.y > -2 && top.max.x < 2)
            let back = try #require(render(Extruded(Rectangle(20, 2).at(x: 10), h: 40, twist: -90).intersecting { Box(100, 100, 0.1).offset(z: 39.9) }).bounds)
            #expect(back.min.y < -19 && back.max.y < 2)
        }

        @Test func scaleNarrowsTheTop() throws {
            let part = { (s: Double) in (1 + s + s * s) / 3 }
            for twist in [0.0, 90, -200] {
                #expect(near(volume(Extruded(Rectangle(20, 20), h: 30, twist: twist, scale: 0.5)) / (12000 * part(0.5)), 1))
                #expect(near(volume(Extruded(Rectangle(20, 20).subtracting { Circle(d: 8) }, h: 30, twist: twist, scale: 1.5))
                        / ((400 - .pi * 16) * 30 * part(1.5)), 1))
            }
            #expect(render(Extruded(Rectangle(20, 20), h: 30, scale: 0)).issues.count == 1)
        }

        @Test func bothWaysIsCentred() throws {
            for twist in [0.0, 60] {
                let made = render(Extruded(Rectangle(20, 10), h: 30, twist: twist, both: true))
                let b = try #require(made.bounds)
                #expect(made.issues.isEmpty && near(b.min.z, -15) && near(b.max.z, 15))
            }
        }

        @Test func aPostStopsAtTheSolidAbove() throws {
            let dome = Sphere(r: 20).offset(z: 30)
            let post = render(Circle(d: 6).extruded(upTo: dome))
            #expect(post.issues.isEmpty && post.solids.count == 1)
            let top = 30 - (400.0 - 9).squareRoot()  // where the post's rim meets the sphere
            #expect(near(post.bounds?.max.z ?? 0, top, 0.01))
            #expect(near(Circle(d: 6).extruded(upTo: dome).overlap(with: dome) ?? 0, 0, 0.01))
            #expect(render(Rectangle(60, 6).extruded(upTo: dome)).issues.count == 1)  // sticks out past it
            #expect(render(Circle(d: 6).extruded(upTo: Box(10).offset(z: -20))).issues.count == 1)  // below the sketch
            #expect(render(Circle(d: 6).extruded(upTo: Box(10))).issues.count == 1)  // standing on it
        }

        @Test func aChainEndsInASolid() {
            #expect(near(volume(Slot(20, 6).extruded(h: 3)), volume(Extruded(Slot(20, 6), h: 3))))
            #expect(near(volume(Outline.regular(4, acrossFlats: 10).extruded(h: 3)), 300))
        }

        // MARK: - Combining

        @Test func sketchesAreCombined() {
            let plate = Rectangle(60, 40).subtracting { Circle(d: 5).at(x: 20); Circle(d: 5).at(x: -20) }
            #expect(plate.flat.issues.isEmpty && plate.flat.faces.count == 1 && near(plate.flat.area, 2400 - 2 * .pi * 6.25))
            #expect(plate.contours.first?.holes.count == 2)
            #expect(near(volume(plate.extruded(h: 4)), 4 * (2400 - 2 * .pi * 6.25), 0.01))
            // two that overlap count once, and their shared side is gone
            let cross = Rectangle(20, 4).adding { Rectangle(4, 20) }
            #expect(cross.flat.faces.count == 1 && near(cross.flat.area, 144) && cross.contours.first?.outer.count == 12)
            let bar = Rectangle(20, 4).adding { Rectangle(20, 4).at(x: 10) }
            #expect(bar.contours.first?.outer.count == 4 && near(bar.flat.area, 120))
            #expect(near(Circle(d: 10).intersecting { Rectangle(10, 10).at(x: 5) }.flat.area, .pi * 12.5))
            // cut into two pieces, and one apart from the other
            #expect(Rectangle(20, 4).subtracting { Rectangle(2, 10) }.flat.faces.count == 2)
            #expect(Rectangle(4, 4).adding { Rectangle(4, 4).at(x: 10) }.flat.faces.count == 2)
            #expect(near(volume(Extruded(Rectangle(4, 4).at(x: -9).adding { Rectangle(4, 4).at(x: 9) }, h: 10, twist: 90)), 320, 0.3))
        }

        @Test func aCombinationSaysWhatWentWrong() {
            #expect(Rectangle(10, 10).subtracting { Circle(d: 2).at(x: 50) }.flat.issues.count == 1)
            #expect(Rectangle(10, 10).subtracting { Rectangle(20, 20) }.flat.issues.count == 1)
            #expect(Rectangle(10, 10).adding { Circle(d: 0) }.flat.issues.count == 1)
            #expect(render(Rectangle(10, 10).subtracting { Circle(d: 2).at(x: 50) }.extruded(h: 2)).issues.count == 1)
        }

        @Test func aCombinationCutsThroughASide() {
            let ring = Circle(d: 10).subtracting { Circle(d: 6) }
            let made = render(Box(20).cut(on: .front, depth: 5) { ring.at(x: 2) })
            #expect(made.issues.isEmpty && near(made.solids.first?.volume ?? 0, 8000 - .pi * 16 * 5, 0.01))
        }

        // MARK: - Corners and offsets

        @Test func cornersAreRoundedAndCut() {
            #expect(near(Rectangle(20, 10).fillet(2).flat.area, 200 - (4 - .pi) * 4))
            #expect(near(Rectangle(20, 10).chamfer(2).flat.area, 200 - 4 * 2))
            // an inside corner is filled
            let l = Outline([[0, 0], [20, 0], [20, 10], [10, 10], [10, 20], [0, 20]])
            #expect(near(l.fillet(1).flat.area, 300 - (1 - .pi / 4) * 4))
            // the hole's corners too, and not where a line runs into an arc
            let frame = Rectangle(20, 20).subtracting { Rectangle(10, 10) }
            #expect(near(frame.fillet(1).flat.area, 300))
            #expect(near(Slot(20, 6).fillet(1).flat.area, Slot(20, 6).flat.area))
            #expect(Circle(d: 5).fillet(1).flat.issues.isEmpty)
            let big = Rectangle(20, 10).fillet(6).flat
            #expect(big.issues.count == 1 && near(big.area, 200 - (4 - .pi) * 20.25))
            // all the way: a slot
            let slot = Rectangle(20, 10).fillet(5).flat
            #expect(slot.issues.isEmpty && near(slot.area, 100 + .pi * 25, 0.01), "\(slot.issues) \(slot.area)")
        }

        @Test func sidesMoveOutAndIn() {
            #expect(near(Rectangle(20, 10).offset(by: -2).flat.area, 16 * 6))
            #expect(near(Rectangle(20, 10).offset(by: 2, sharp: true).flat.area, 24 * 14))
            #expect(near(Rectangle(20, 10).offset(by: 2).flat.area, 200 + 60 * 2 + .pi * 4))
            #expect(near(Circle(d: 10).offset(by: -1).flat.area, .pi * 16))
            let ring = Circle(d: 20).subtracting { Circle(d: 10) }
            let thin = ring.offset(by: -1), thick = ring.offset(by: 1)
            #expect(near(thin.flat.area, .pi * (81 - 36)) && near(thick.flat.area, .pi * (121 - 16)))
            #expect(near(ring.offset(by: 6).flat.area, .pi * 256))  // the hole closes
            let frame = Rectangle(20, 20).subtracting { Rectangle(10, 10) }
            #expect(near(frame.offset(by: 1, sharp: true).flat.area, 22 * 22 - 64) && near(frame.offset(by: -1, sharp: true).flat.area, 18 * 18 - 144))
            #expect(Rectangle(20, 10).offset(by: -6).flat.issues.count == 1)
            // a neck narrower than the offset parts, and pieces that grow into each other join
            let dumbbell = Rectangle(10, 10).at(x: -10).adding { Rectangle(10, 10).at(x: 10); Rectangle(20, 2) }
            #expect(dumbbell.flat.faces.count == 1 && dumbbell.offset(by: -2).flat.faces.count == 2)
            #expect(Rectangle(4, 4).at(x: -3).adding { Rectangle(4, 4).at(x: 3) }.offset(by: 2).flat.faces.count == 1)
        }

        // MARK: - Any sketch, revolved, swept and lofted

        @Test func anySketchTurnsAroundTheAxis() throws {
            let torus = render(Revolved(Circle(d: 4).at(x: 20)))
            #expect(torus.issues.isEmpty && near(torus.solids.first?.volume ?? 0, 2 * .pi * 20 * .pi * 4, 0.01))
            let pipe = render(Revolved(Circle(d: 4).subtracting { Circle(d: 2) }.at(x: 20), degrees: 90))
            #expect(pipe.issues.isEmpty && near(pipe.solids.first?.volume ?? 0, .pi / 2 * 20 * .pi * 3, 0.01))
            let b = try #require(pipe.bounds)
            #expect(near(b.min.z, -2) && near(b.max.z, 2) && near(b.max.x, 22) && near(b.min.x, 0))
            #expect(render(Revolved(Circle(d: 4))).issues.count == 1)  // across the axis
        }

        @Test func anySketchSweepsAlongAPath() throws {
            let tube = render(Swept(Circle(d: 8).subtracting { Circle(d: 6) }, along: .lines([[0, 0, 0], [30, 0, 0]])))
            #expect(tube.issues.isEmpty && near(tube.solids.first?.volume ?? 0, .pi * 7 * 30, 0.01))
            // the same way round as an outline: x to the side, y up
            let corner = Outline([[0, 0], [4, 0], [0, 2]])
            let path = Path.smooth([[0, 0, 0], [10, 5, 0], [20, 0, 5]])
            let (one, other) = (render(Swept(corner, along: path)), render(Swept(corner.at(), along: path)))
            let (a, b) = (try #require(one.bounds), try #require(other.bounds))
            #expect(length(a.min - b.min) < 0.01 && length(a.max - b.max) < 0.01)
        }

        @Test func aLoftGoesFromASquareToACircle() throws {
            let made = render(Loft([(z: 0, profile: Rectangle(20, 20)), (z: 15, profile: Circle(d: 12))]))
            let size = made.solids.first?.volume ?? 0
            #expect(made.issues.isEmpty && size > 15 * .pi * 36 && size < 15 * 400)
            let b = try #require(made.bounds)
            #expect(near(b.max.x, 10, 0.05) && near(b.max.z, 15, 0.01))
            let ring = Circle(d: 20).subtracting { Circle(d: 10) }
            #expect(near(volume(Loft([(z: 0, profile: ring), (z: 10, profile: ring)])), .pi * 75 * 10, 0.1))
            #expect(render(Loft([(z: 0, profile: ring), (z: 10, profile: Circle(d: 20))])).issues.count == 1)
        }

        // MARK: - On a side, a plane and a face

        @Test func sketchesAreRaisedFromASide() throws {
            let made = render(Box(60, 40, 25).extrude(on: .front, from: .bottom, h: 3) { Rectangle(10, 4).at(x: 20, y: 6) })
            #expect(made.issues.isEmpty && near(made.solids.first?.volume ?? 0, 60000 + 120, 0.01))
            let b = try #require(made.bounds)
            #expect(near(b.min.y, -23) && near(b.max.y, 20))
            // where the matching cut goes: x to the right as you look at each side
            for side in Side.allCases {
                let pad = Rectangle(4, 2).at(x: 5, y: 3)
                let up = render(Box(30).extrude(on: side, h: 2) { pad }), down = render(Box(30).cut(on: side, depth: 2) { pad })
                #expect(up.issues.isEmpty && near(up.solids[0].volume ?? 0, 27000 + 16, 0.01), "\(side)")
                let box = try #require(Box(30).shape)
                let gained = up.solids[0].subtracting(box), lost = box.subtracting(down.solids[0])
                let plug = try #require(gained), hole = try #require(lost)
                let (p, h) = (Extent(plug.tightBounds!), Extent(hole.tightBounds!))
                #expect(near(length(p.center - h.center), 2, 0.01) && length(p.size - h.size) < 0.01, "\(side)")
                let shown = try #require(sketched(Box(30).extrude(on: side, h: 2) { pad }).bounds), exact = try #require(up.bounds)
                #expect(length(shown.min - exact.min) < 0.01 && length(shown.max - exact.max) < 0.01, "\(side)")
            }
            #expect(render(Box(10).extrude(on: .top, h: 5) { Circle(d: 2).at(x: 30) }).issues.count == 1)  // apart from it
            #expect(render(Box(20).extrude(on: .top, h: 5, twist: 90, scale: 0.5) { Rectangle(10, 10) }).issues.isEmpty)
        }

        @Test func planesFaceTheirWay() throws {
            for side in Side.allCases {
                let plane = Plane(facing: side), (u, v) = SideFrame.axes(side)
                #expect(length(plane.right - u) < 1e-9 && length(plane.up - v) < 1e-9, "\(side)")
            }
            let tilted = Plane(at: [5, 0, 10], facing: [1, 0, 1])
            #expect(length(tilted.rigid.inverse.apply(tilted.rigid.apply([1, 2, 3])) - [1, 2, 3]) < 1e-9)
            let post = render(Cylinder(d: 2, h: 10).placed(on: tilted))
            let b = try #require(post.bounds), half = 0.5.squareRoot()
            #expect(near(b.max.x, 5 + 11 * half, 0.01) && near(b.max.z, 10 + 11 * half, 0.01) && near(b.min.y, -1, 0.01))
            let shown = try #require(sketched(Cylinder(d: 2, h: 10).placed(on: tilted)).bounds)
            #expect(length(shown.min - b.min) < 0.01 && length(shown.max - b.max) < 0.01)
            #expect(length(Plane(facing: [0, 0, 1], up: [1, 0, 0]).up - [1, 0, 0]) < 1e-9)
        }

        // a wedge, its slope facing right and up
        private var wedge: Extruded { Extruded(Outline([[0, 0], [30, 0], [0, 30]]), h: 20, both: true) }
        private var ramp: Modified { wedge.rotated(90, around: .x) }

        @Test func sketchesGoOnASlope() throws {
            let whole = 450.0 * 20
            let raised = render(ramp.extrude(onFace: .sloped, h: 3) { Circle(d: 6) })
            #expect(raised.issues.isEmpty && near(raised.solids.first?.volume ?? 0, whole + .pi * 27, 0.01))
            let cut = render(ramp.cut(onFace: .facing([1, 0, 1]), depth: 2) { Rectangle(8, 4) })
            #expect(cut.issues.isEmpty && near(cut.solids.first?.volume ?? 0, whole - 64, 0.01))
            // drawn from its middle
            let gained = raised.solids[0].subtracting(try #require(ramp.shape))
            let boss = Extent(try #require(gained?.tightBounds))
            let out = 1.5 * 0.5.squareRoot()
            #expect(length(boss.center - [15 + out, 0, 15 + out]) < 0.01)
            #expect(render(Box(10).cut(onFace: .sloped) { Circle(d: 2) }).issues.count == 1)  // it has none
            #expect(render(Box(10).cut(onFace: Faces { _ in true }, depth: 1) { Circle(d: 2) }).issues.count == 1)  // six
        }

        @Test func facesArePickedByWhatTheyAre() throws {
            let part = Box(40, 40, 10).adding { Box(10, 10, 5).offset(x: 8, z: 10).tagged("boss") }
            let before = volume(part)
            let made = render(part.cut(onFace: .of("boss").at(.top), depth: 3) { Circle(d: 4) })
            #expect(made.issues.isEmpty && near(before - (made.solids.first?.volume ?? 0), .pi * 12, 0.01))
            #expect(near(before - volume(part.cut(onFace: .on(.top), depth: 3) { Circle(d: 4) }), .pi * 12, 0.01))
            let level = render(part.cut(onFace: .facing(.top), depth: 3) { Circle(d: 4).at(x: -15) })
            #expect(level.issues.count == 1 && near(before - (level.solids.first?.volume ?? 0), .pi * 12, 0.01))  // the box's top and the boss's
        }

        @Test func solidsGiveSketches() throws {
            let cup = Cylinder(d: 20, h: 30).subtracting { Cylinder(d: 16, h: 30).offset(z: 2) }
            #expect(near(cup.section(z: 10).flat.area, .pi * (100 - 64)) && near(cup.section(z: 1).flat.area, .pi * 100))
            #expect(cup.section(z: 50).flat.issues.count == 1)
            #expect(near(Box(20, 10, 30).section(on: Plane(at: [0, 0, 15], facing: .front)).flat.area, 600))
            // a gasket for a box with a hole in its lid
            let lid = Box(40, 30, 3).subtracting { Cylinder(d: 6, h: 3) }.offset(x: 100)
            let gasket = lid.outline(ofFace: .on(.top))
            #expect(gasket.flat.issues.isEmpty && near(gasket.flat.area, 1200 - .pi * 9))
            #expect(near(gasket.offset(by: -1).flat.area, 38 * 28 - .pi * 16))
            let b = try #require(render(gasket.extruded(h: 1)).bounds)
            #expect(near(b.min.x, -20) && near(b.max.y, 15) && near(b.min.z, 0))
        }

        #if canImport(CoreText)
        @Test func letteringIsASketchToo() throws {
            let letters = Text("AO", size: 10)
            #expect(letters.flat.faces.count == 2 && letters.contours.allSatisfy { $0.holes.count == 1 })
            let straight = render(letters.extruded(h: 5)), turned = render(letters.extruded(h: 5, twist: 20))
            #expect(turned.issues.isEmpty && near(turned.solids.first?.volume ?? 0, straight.solids.first?.volume ?? -1, 0.1))
            let slope = render(ramp.extrude(onFace: .sloped, h: 1) { letters })
            #expect(slope.issues.isEmpty && slope.solids.first?.solidCount == 1)
            #expect(Rectangle(30, 14).subtracting { letters }.flat.issues.isEmpty)
        }
        #endif

        // MARK: - Arch

        @Test func anArchStandsOnItsBase() throws {
            for (w, h) in [(17.0, 8.5), (10, 30), (20, 2), (8, 0)] {
                let solid = Arch(w, h: h).extruded(h: 3), r = render(solid), b = try #require(r.bounds)
                #expect(r.issues.isEmpty && near(volume(solid), (w * h + .pi * w * w / 8) * 3, 0.01))
                #expect(near(b.min.x, -w / 2) && near(b.max.x, w / 2) && near(b.min.y, 0) && near(b.max.y, h + w / 2))
            }
            #expect(render(Arch(0, h: 4).extruded(h: 3)).issues.count == 1)
            #expect(render(Arch(5, h: -1).extruded(h: 3)).issues.count == 1)
        }

        @Test func anArchIsCutAndChangedLikeTheOthers() {
            let cut = Box(30, 10, 20).cut(on: .front, from: .bottom) { Arch(10, h: 8) }
            #expect(render(cut).issues.isEmpty && near(volume(cut), 6000 - (80 + .pi * 12.5) * 10, 0.01))
            #expect(near(Arch(10, h: 8).offset(by: 1).flat.area, 80 + .pi * 12.5 + 26 + 5 * .pi + .pi, 0.05))
            #expect(near(Arch(10, h: 8).subtracting { Circle(d: 4).at(y: 8) }.flat.area, 80 + .pi * 12.5 - .pi * 4, 0.01))
        }

        // MARK: - Preview

        @Test func theSketchsPreviewIsTheSameSize() throws {
            let solids: [any Solid] = [
                Extruded(.regular(6, acrossFlats: 20), h: 40, twist: 90), Extruded(Slot(20, 6).at(x: 5), h: 10, twist: -200, scale: 0.5),
                Rectangle(20, 10).fillet(2).extruded(h: 4), Rectangle(20, 10).offset(by: 2).extruded(h: 4, both: true),
                Rectangle(20, 10).subtracting { Circle(d: 4) }.extruded(h: 4, scale: 1.5),
                Arch(17, h: 8.5).extruded(h: 20), Arch(8, h: 0).extruded(h: 2), Arch(10, h: 5).extruded(h: 9, twist: 40),
            ]
            for solid in solids {
                let exact = try #require(render(solid).bounds), preview = try #require(sketched(solid).bounds)
                #expect((0..<3).allSatisfy { near(exact.min[$0], preview.min[$0], 0.02) && near(exact.max[$0], preview.max[$0], 0.02) },
                        "exact \(exact.min) \(exact.max), preview \(preview.min) \(preview.max)")
                #expect(sketched(solid).issues.isEmpty)
            }
        }
    }
}
