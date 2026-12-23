import LetCADParts
import Testing

// The code beside the README's pictures, as it is written there. Each must still make the part in the picture:
// the volumes, in mm³, are the ones letCAD Studio's examples have, whose sizes are a little less round.
private struct Cube: Solid {
    var body: some Solid { Box(80) }
}

private struct Container: Solid {
    @PartsBuilder var content: Parts

    var body: some Solid {
        Box(content.size + 18)  // fits what is in it
            .hollow(wall: 8, open: .top)
        content.offset(z: 8)
    }
}

private enum Gallery {
    @SolidBuilder static var cube: some Solid {
        Box(60)
            .rounded(8)
    }

    @SolidBuilder static var cubeInBox: some Solid {
        Container { Cube() }
    }

    @SolidBuilder static var batteryCase: some Solid {
        Stack(.up) {
            Cylinder(r: 18.8, h: 6)  // slides into the cup
            Cylinder(r: 21, h: 20.9)
        }
        .subtracting {
            Cylinder(r: 17.6, h: 25.9).offset(z: -1)
        }
        .chamfered(0.8, edges: .top)
        .cut(on: .top, depth: 0.6) {
            Text("D CELL", size: 8.5)
        }
    }

    @SolidBuilder static var penCup: some Solid {
        let cup = Outline.regular(6, acrossFlats: 72)
            .rounded(9)

        cup.extruded(h: 95, twist: 60)
            .adding { cup.offset(by: 3).extruded(h: 3) }
            .subtracting {
                cup.offset(by: -2)
                    .extruded(h: 93, twist: 60 * 93 / 95)
                    .rotated(60 * 3 / 95)
                    .offset(z: 3)
            }
    }

    @SolidBuilder static var bottle: some Solid {
        let half = Outline(from: [0, 0],
            .line(to: [28, 0]), .line(to: [28, 102]),
            .curve([28, 117], [14, 113], to: [14, 124]),
            .line(to: [14, 140]), .line(to: [0, 140]))

        Revolved(half)
            .rounded(6, edges: .bottom.and(.circles))
            .hollow(wall: 1.6, open: .top)
            .rotated(75)
            .threaded(core: 14, depth: 1.2, pitch: 3,
                      from: 126, to: 138)
    }

    @SolidBuilder static var wrench: some Solid {
        let jaw = Circle(d: 23).at(x: -55)
        let ring = Circle(d: 19).at(x: 55)
        let nut = Outline.regular(6, acrossFlats: 10.2)

        Rectangle(110, 11)
            .adding { jaw; ring }
            .rounded(8)
            .extruded(h: 4.2, both: true)
            .adding {
                jaw.extruded(h: 7, both: true)
                ring.extruded(h: 7, both: true)
            }
            .subtracting {
                nut.adding { Rectangle(20, 10.2).at(x: -10) }
                    .extruded(h: 9, both: true)
                    .rotated(15).offset(x: -55)
                nut.extruded(h: 9, both: true).offset(x: 55)
            }
    }

    @SolidBuilder static var controller: some Solid {
        let posts = Pattern.corners(62.4, 42.4)

        Box(74, 54, 30)
            .rounded(3, edges: .vertical)
            .hollow(wall: 2, open: .top)
            .adding { Cylinder(d: 8.6, h: 30).at(posts) }
            .subtracting {
                Hole.insert(.m3).at(posts).offset(z: 30)
                Hole.clearance(.m5, depth: 2)
                    .at(Pattern.row(2, spacing: 42)).offset(z: 2)
            }
            .cut(on: .front, from: .bottom) {
                USBC.cutout().at(y: 8)
            }
            .cut(on: .back, from: .bottom) {
                JST(.xh, pins: 4).cutout().at(y: 10)
            }
    }

    @SolidBuilder static var phoneStand: some Solid {
        let front = Plane(at: [0, -16, 1],
                          facing: [0, -0.906, 0.423])
        let back = Rectangle(70, 95).rounded(12)
            .at(y: 47.5).extruded(h: 4).placed(on: front)

        back
            .extrude(onFace: .facing(front.normal), h: 15) {
                Rectangle(70, 4).at(y: -25.5)  // the shelf
            }
            .extrude(onFace: .facing(front.up).at(.front), h: 5) {
                Rectangle(70, 4).at(y: 5.5)  // and its lip
            }
            .adding {
                Rectangle(76, 80).rounded(12)
                    .extruded(h: 6, scale: 0.95)
                for x in [-17.5, 17.5] {
                    Circle(d: 9).at(x: x, y: 8).extruded(upTo: back)
                }
            }
    }

    static var all: [(name: String, volume: Double?, expected: Double)] {
        [
            ("cube", cube.volume, 206798),
            ("cube-in-box", cubeInBox.volume, 848032),
            ("battery-case", batteryCase.volume, 11113),
            ("pen-cup", penCup.volume, 59250),
            ("bottle", bottle.volume, 39193),
            ("wrench", wrench.volume, 7330),
            ("controller", controller.volume, 27212),
            ("phone-stand", phoneStand.volume, 70282),
        ]
    }
}

@Test func readmeGalleryBuilds() throws {
    for (name, volume, expected) in Gallery.all {
        let volume = try #require(volume, "\(name) builds nothing")
        #expect(abs(volume - expected) < expected * 0.03, "\(name): \(volume) instead of \(expected)")
    }
}
