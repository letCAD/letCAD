import Foundation
import OCCTSwift

extension Solid {
    /// A right-handed screw thread with 45 degree flanks, joined to a round core standing around the Z axis.
    /// `depth` is how far it sticks out of the core, `crest` how wide its outer edge is. The turns are fixed to
    /// z = 0, so a screw and a hole drawn from the same height always line up.
    ///
    /// ```swift
    /// Cylinder(r: 10, h: 12).threaded(core: 10, depth: 1, pitch: 2.5, from: 2, to: 10)
    /// ```
    public func threaded(core radius: Double, depth: Double, pitch: Double, crest: Double = 0.2, from low: Double, to high: Double) -> Modified {
        let thread = Thread(radius: radius, depth: depth, pitch: pitch, crest: crest, low: low, high: high)
        return Modified(self, { input in
            var r = input
            guard !Building.isDraft, let core = r.fused() else { return r }
            switch thread.joined(to: core) {
            case .success(let done): r.solids = [done]
            case .failure(let failed): r.issues.append("The thread failed, left smooth. \(failed.tries)")
            }
            return r
        }, preview: { input in
            var r = input
            r.issues.append("The thread is not in the instant preview")
            r.unsure = true
            return r
        })
    }
}

// OpenCascade can drop or misplace a thread and still report success, so each try is measured
private struct Thread {
    let radius, depth, pitch, crest, low, high: Double
    var outer: Double { radius + depth }

    struct Failed: Error { let tries: String }

    func joined(to core: Shape) -> Result<Shape, Failed> {
        guard depth > 0, pitch > 0, high > low, let before = core.volume else { return .failure(Failed(tries: "Its sizes don't make a thread")) }
        let expected = depth * (crest + depth) * .pi * (radius + outer) * (high - low) / pitch
        var tries: [String] = []
        for (inside, start, perTurn) in [(0.2, 0.0, 8), (0.15, 0.3, 8), (0.2, 0.3, 8), (0.2, 0.3, 12), (0.15, 0.5, 16)] {
            guard let ridge = ridge(base: radius - inside, start: start, perTurn: perTurn) else {
                tries.append("no ridge")
                continue
            }
            for fuzzy in [0, 1e-4] {
                guard let result = core.union(ridge, fuzzyValue: fuzzy), result.isValid, result.solidCount == 1 else {
                    tries.append("no join")
                    continue
                }
                let ratio = ((result.volume ?? 0) - before) / expected
                guard abs(ratio - 1) < 0.05 else {
                    tries.append(String(format: "volume %.2f", ratio))
                    continue
                }
                let match = match(result)  // slow, so after the volume
                if match == 1 { return .success(result) }
                tries.append(String(format: "shape %.2f", match))
            }
        }
        return .failure(Failed(tries: "Tries: " + tries.joined(separator: ", ")))
    }

    // height of the thread's centre at an angle, before adding whole turns
    private func height(_ angle: Double) -> Double { pitch * (angle / (2 * .pi) - 0.5) }

    // a loft along the helix, from a little inside the core, cut flat at both ends
    private func ridge(base: Double, start: Double, perTurn: Int) -> Shape? {
        let half = crest / 2 + outer - base
        let turns = Int(((high - low) / pitch).rounded(.up)) + 2
        let first = ((low / pitch).rounded(.down) - 1) * pitch
        let sections = (0...turns * perTurn).map { i -> Wire? in
            let a = start + Double(i) * 2 * .pi / Double(perTurn)
            let z = height(a) + first
            let corners = [(base, -half), (outer, -crest / 2), (outer, crest / 2), (base, half)]
            return Wire.polygon3D(corners.map { SIMD3($0.0 * cos(a), $0.0 * sin(a), z + $0.1) })
        }
        guard let long = loft(sections, precision: 1e-5),
              let room = Shape.cylinder(at: SIMD2(0, 0), bottomZ: low, radius: outer + 2, height: high - low),
              let trimmed = long & room, trimmed.solidCount == 1 else { return nil }
        return trimmed
    }

    // share of test points that are solid on the thread and empty between turns, away from its ends
    private func match(_ shape: Shape) -> Double {
        let r = radius + depth / 2, margin = min(1, (high - low) / 4)
        var (right, total) = (0, 0)
        for i in 0..<24 {
            let a = Double(i) * .pi / 12 + 0.05
            for (shift, solid) in [(0.0, true), (pitch / 2, false)] {
                let base = height(a) + shift
                var z = base + ((low + margin - base) / pitch).rounded(.up) * pitch
                while z < high - margin {
                    total += 1
                    if (shape.classify(point: SIMD3(r * cos(a), r * sin(a), z)) == .inside) == solid { right += 1 }
                    z += pitch
                }
            }
        }
        return total == 0 ? 0 : Double(right) / Double(total)
    }
}
