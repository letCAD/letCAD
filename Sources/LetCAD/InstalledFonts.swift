#if !canImport(CoreText)
import Foundation

// The fonts installed on this computer, by name. Each file is read once, the first time a model has text
final class InstalledFonts: @unchecked Sendable {
    static let shared = InstalledFonts()

    private let lock = NSLock()
    private var places: [String: (file: String, offset: Int)]?
    private var read: [String: FontFile] = [:]

    /// The font with this PostScript name, such as "DejaVuSans-Bold". Helvetica, Arial, Times and Courier are rarely
    /// installed here: the free fonts drawn to their sizes take their place. Another name that isn't found gives a plain
    /// sans, as it does on a Mac. nil when no font is installed.
    func font(_ name: String) -> FontFile? {
        lock.withLock {
            if let done = read[name] { return done }
            let all = places ?? InstalledFonts.search()
            places = all
            for candidate in InstalledFonts.candidates(name) {
                guard let place = all[InstalledFonts.key(candidate)], let data = Bytes(file: place.file),
                      let font = FontFile(data, at: place.offset) else { continue }
                read[name] = font
                return font
            }
            return nil
        }
    }

    private static func key(_ name: String) -> String { name.lowercased().filter { !" -_".contains($0) } }

    private static func candidates(_ name: String) -> [String] {
        let words = name.lowercased()
        let bold = words.contains("bold"), slanted = words.contains("oblique") || words.contains("italic")
        let style = bold ? (slanted ? "BoldItalic" : "Bold") : (slanted ? "Italic" : "Regular")
        let plain = style == "Regular" ? "" : style
        let kind = words.hasPrefix("times") ? "Serif" : words.hasPrefix("courier") || words.hasPrefix("menlo") ? "Mono" : "Sans"
        let oblique = style.replacingOccurrences(of: "Italic", with: "Oblique")
        return [name, "Liberation\(kind)\(plain)", kind == "Sans" ? "Arimo\(style)" : kind == "Serif" ? "Tinos\(style)" : "Cousine\(style)",
                "NimbusSans\(style)", "FreeSans\(oblique)", "DejaVuSans\(oblique)", "DejaVuSans\(bold ? "Bold" : "")", "NotoSans\(style)"]
    }

    private static func search() -> [String: (file: String, offset: Int)] {
        let environment = ProcessInfo.processInfo.environment, home = NSHomeDirectory()
        let data = environment["XDG_DATA_HOME"] ?? home + "/.local/share"
        let system = (environment["XDG_DATA_DIRS"] ?? "/usr/local/share:/usr/share").components(separatedBy: ":").map { $0 + "/fonts" }
        var all: [String: (file: String, offset: Int)] = [:]
        let folders: [String] = [data + "/fonts", home + "/.fonts"] + system  // the person's own first
        for folder in folders {
            let files = (try? FileManager.default.subpathsOfDirectory(atPath: folder)) ?? []
            for file in files.sorted() where ["ttf", "otf", "ttc", "otc"].contains((file as NSString).pathExtension.lowercased()) {
                let path = folder + "/" + file
                guard let data = Bytes(file: path) else { continue }
                for offset in FontFile.fonts(in: data) {
                    for name in FontFile.names(data, at: offset) where all[key(name)] == nil { all[key(name)] = (path, offset) }
                }
            }
        }
        return all
    }
}
#endif
