/// What a part is made of, for letCAD Studio's tests of how far parts bend. It changes nothing in the shape:
///
/// ```swift
/// struct Lid: Solid {
///     let material = Material.petg
///     var body: some Solid { Box(60, 40, 3) }
/// }
///
/// Battery().material(.custom(stiffness: 2000)).ghost()
/// ```
///
/// The ready ones have round, typical figures for a solid part. A printed one is weaker across its layers, and one
/// with infill gives more.
///
/// OCCTSwift has a `Material` too, for how a shape looks: in a file that imports both, write `LetCAD.Material.petg`.
public struct Material: Sendable, Equatable {
    public let name: String
    /// How little it gives: Young's modulus, in MPa (N/mm²).
    public let stiffness: Double
    /// Where it breaks or stays bent, in MPa; nil when that isn't known.
    public let strength: Double?
    /// How much it swells sideways when squeezed: Poisson's ratio, from 0 up to 0.5 for rubber.
    public let poisson: Double
    let preset: String?

    init(_ name: String, stiffness: Double, strength: Double?, poisson: Double, preset: String? = nil) {
        (self.name, self.stiffness, self.strength, self.poisson, self.preset) = (name, stiffness, strength, poisson, preset)
    }

    /// Not said, as every solid's is until its code gives one.
    public static let unknown = Material("Unknown", stiffness: 0, strength: nil, poisson: 0, preset: "unknown")

    public static let pla = Material("PLA", stiffness: 3000, strength: 50, poisson: 0.35, preset: "pla")
    public static let petg = Material("PETG", stiffness: 1900, strength: 45, poisson: 0.38, preset: "petg")
    public static let abs = Material("ABS", stiffness: 2000, strength: 35, poisson: 0.37, preset: "abs")
    public static let asa = Material("ASA", stiffness: 2000, strength: 40, poisson: 0.37, preset: "asa")
    /// Laser sintered.
    public static let nylonPA12 = Material("Nylon PA12, laser sintered", stiffness: 1650, strength: 45, poisson: 0.4, preset: "nylonPA12")
    public static let polycarbonate = Material("Polycarbonate", stiffness: 2200, strength: 60, poisson: 0.38, preset: "polycarbonate")
    public static let aluminium6061 = Material("Aluminium 6061-T6", stiffness: 69000, strength: 275, poisson: 0.33, preset: "aluminium6061")
    public static let stainlessSteel304 = Material("Stainless steel 304", stiffness: 193000, strength: 205, poisson: 0.29, preset: "stainlessSteel304")

    /// The ready ones.
    public static let presets = [pla, petg, abs, asa, nylonPA12, polycarbonate, aluminium6061, stainlessSteel304]

    /// One of your own, in MPa. For something bought that is made of several materials, such as a battery, the stiffness
    /// is that of the whole: squeeze it and see how far it gives, or ask its maker.
    public static func custom(_ name: String = "Custom", stiffness: Double, strength: Double? = nil, poisson: Double = 0.35) -> Material {
        Material(name, stiffness: stiffness, strength: strength, poisson: poisson)
    }

    /// How it is written in the code, such as `petg` or `custom(stiffness: 2000)`.
    public var code: String {
        if let preset { return preset }
        func short(_ v: Double) -> String { v == v.rounded() && Swift.abs(v) < 1e15 ? String(Int(v)) : String(v) }
        let quoted = name.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
        return "custom(" + [name == "Custom" ? nil : "\"\(quoted)\"", "stiffness: \(short(stiffness))", strength.map { "strength: \(short($0))" },
                            poisson == 0.35 ? nil : "poisson: \(short(poisson))"].compactMap { $0 }.joined(separator: ", ") + ")"
    }

    var issue: String? {
        guard self != .unknown else { return nil }
        if !(stiffness > 0 && stiffness.isFinite) { return "The material \(name): its stiffness has to be more than 0 MPa" }
        if let strength, !(strength > 0 && strength.isFinite) { return "The material \(name): its strength has to be more than 0 MPa" }
        return (0..<0.5).contains(poisson) ? nil : "The material \(name): poisson has to be from 0 to less than 0.5"
    }
}

extension Solid {
    public var material: Material { .unknown }
}

// a material given in the code, and by what: a struct's `material` or a `.material(…)` call
struct Made: Equatable {
    var material: Material
    var owner: String? = nil  // the struct
    var at: CodeLine? = nil  // the call
}

// The same rules as for a colour: a struct's is for everything in its body that isn't a part of its own. Only the
// instant preview carries it, as no shape depends on it; a build only says what is wrong with it
extension Sketched {
    func made(by solid: any Solid) -> Sketched {
        let material = solid.material
        guard material != .unknown else { return self }
        var s = self
        if let issue = material.issue { s.issues.append(issue); return s }
        let made = Made(material: material, owner: typeName(of: solid))
        if !s.solids.isEmpty { s.made = made }
        for i in s.parts.indices where !s.parts[i].ghost && !s.parts[i].isApart && s.parts[i].made == nil { s.parts[i].made = made }
        return s
    }
}

extension Rendered {
    func made(by solid: any Solid) -> Rendered {
        guard let issue = solid.material.issue else { return self }
        var r = self
        r.issues.append(issue)
        return r
    }
}

extension Solid {
    /// What the part this becomes is made of, and the parts in it that have no material yet, so one written further in
    /// wins. The `material` of a struct is over the ones in its body.
    ///
    /// ```swift
    /// Cylinder(d: 30, h: 5).material(.pla).part("cap")
    /// ```
    public func material(_ material: Material, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        let issue = material.issue, made = material == .unknown || issue != nil ? nil : Made(material: material, at: CodeLine(file: file, line: line, column: column))
        return Modified(self, { input in
            var r = input
            if let issue { r.issues.append(issue) }
            return r
        }, preview: { input in
            var s = input
            if let issue { s.issues.append(issue) }
            guard let made else { return s }
            if !s.solids.isEmpty { s.made = s.made ?? made }
            for i in s.parts.indices where s.parts[i].made == nil { s.parts[i].made = made }
            return s
        })
    }
}

/// What a part is made of, and what in the code says so: the struct whose `material` it is or the `.material(…)` call.
public struct PartMaterial: Sendable, Equatable {
    public let name: String
    public let material: Material
    public let owner: String?
    public let at: CodeLine?
}

extension Solid {
    /// The material of each part that has one, "body" for what isn't a named part. Read from the instant preview, so
    /// nothing is built.
    public func partMaterials() -> [PartMaterial] {
        sketched(self).allParts.compactMap { part in part.made.map { PartMaterial(name: part.name, material: $0.material, owner: $0.owner, at: $0.at) } }
    }
}
