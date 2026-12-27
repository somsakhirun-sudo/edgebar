// When the image read from the display chip is refused (logo not found, unknown layout…): keeps it on the Mac with a
// text report saying what the detector saw, instead of throwing it away. Read-only: nothing here accepts an image, makes
// it a base, or allows a write.
import Foundation

enum DiagnosticLogo {
    /// Compressed blocks of any size and layout, and why BootLogo.detecterProfil does not take each one as a logo.
    /// Every condition is reported, so that a logo of another size or with other row codes shows up.
    static func rapport(_ img: [UInt8]) -> String {
        var out: [String] = [], decodables = 0, cartes = 0, a = 0
        while a + 10 <= img.count {
            var masque = 0
            for k in 0..<8 { masque |= 1 << Int(img[a + k] >> 4); masque |= 1 << Int(img[a + k] & 15) }
            guard masque == 0xFFFF else { a += 1; continue }
            let L = Int(img[a + 8]) << 8 | Int(img[a + 9])
            let tete = String(format: "0x%05X  L=%d", a, L)
            guard L > 0, a + 10 + L <= img.count else { out.append(tete + "  length goes outside the image"); a += 1; continue }
            let d: BootLogo.Bloque
            do { d = try BootLogo.decode(img, a) } catch { out.append(tete + "  not decodable: \(error)"); a += 1; continue }
            decodables += 1
            let (texte, carte) = decrire(img, d)
            if carte { cartes += 1 }
            out.append(tete + "  " + texte)
            a = d.fin
        }
        let banques = stride(from: 0, to: img.count, by: 0x10000).map { (b: Int) -> String in
            let t = img[b..<min(b + 0x10000, img.count)]
            let pleins: Int = t.filter { $0 != 0xFF }.count
            return "\(b >> 16):\(pleins * 100 / t.count)%"
        }
        let tete = ["bytes: \(img.count)", "used per 64 KB bank: " + banques.joined(separator: " "),
                    "block headers: \(out.count), decodable: \(decodables), with a character map: \(cartes)", ""]
        return (tete + out).joined(separator: "\n") + "\n"
    }

    /// One decoded block: row codes, width of the rows, line table; or its first bytes if it holds no map.
    private static func decrire(_ img: [UInt8], _ d: BootLogo.Bloque) -> (String, Bool) {
        let nib: [UInt8] = d.nibbles
        let by: [UInt8] = (0..<nib.count / 2).map { (i: Int) -> UInt8 in nib[2 * i] << 4 | nib[2 * i + 1] }
        let debut = "\(by.count) bytes, starts " + hex(Array(by.prefix(12)), " ")
        var p = 0, codes = Set<UInt8>(), n: [Int] = []
        while p + 3 <= by.count, by[p] == 0x80 { codes.insert(by[p + 1]); n.append(Int(by[p + 2])); p += 3 }
        guard !n.isEmpty else { return (debut + "  no row list", false) }
        var r = debut + "  rows=\(n.count) code=" + hex(codes.sorted(), ",")
        guard p + 3 <= by.count, by[p..<p + 3].allSatisfy({ $0 == 0 }) else { return (r + "  row list not ended by 00 00 00", false) }
        p += 3
        var largeurs = Set<Int>(), types = Set<UInt8>(), table: [UInt8] = [], s = 0
        for k in n {
            guard p + 3 * k <= by.count else { return (r + "  truncated map", false) }
            table += [UInt8(s >> 8 & 255), UInt8(s & 255)]; s += k
            var w = 0
            for c in 0..<k { let t = by[p + 3 * c]; types.insert(t); w += t == 0x4C ? 12 : Int(by[p + 3 * c + 1]) }
            largeurs.insert(w); p += 3 * k
        }
        let larg = largeurs.sorted().prefix(6).map { "\($0)" }.joined(separator: ",")
        r += "  width=\(larg) cells=" + hex(Array(types.sorted().prefix(8)), ",")
        let suit = d.fin + table.count <= img.count && Array(img[d.fin..<d.fin + table.count]) == table
        r += suit ? " line table=yes" : " line table=no"
        let paysage: Bool = n.count == 19 && largeurs == Set([672])
        let portrait: Bool = n.count == 37 && largeurs == Set([348])
        let attendu: Bool = suit && codes == Set([UInt8(0x11)]) && (paysage || portrait)
        return (r + (attendu ? "  <- known logo shape" : ""), true)
    }

    private static func hex(_ d: [UInt8], _ entre: String) -> String { d.map { String(format: "%02x", $0) }.joined(separator: entre) }

    /// Adds a section at the end of the report in `dossier`.
    static func completer(_ dossier: URL, _ texte: String) throws {
        let u = dossier.appendingPathComponent("report.txt")
        let avant = try String(contentsOf: u, encoding: .utf8)
        try (avant + "\n" + texte + "\n").write(to: u, atomically: true, encoding: .utf8)
    }

    /// Writes the refused image and its report in a new folder of `parent`; returns the folder.
    static func enregistrer(_ img: [UInt8], affichage: String, mcu: String?, erreur: String, sha: String, parent: URL,
                            date: Date = Date()) throws -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let d = parent.appendingPathComponent("logo-diagnostic_" + f.string(from: date))
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try Data(img).write(to: d.appendingPathComponent("display-chip.bin"))
        let tete = "EdgeBar boot logo diagnostic\ndisplay chip: \(affichage)\nmicrocontroller: \(mcu ?? "unknown")\n"
            + "refused because: \(erreur)\nSHA-256: \(sha)\n"
            + "report.txt can be shared. display-chip.bin holds Corsair's firmware and may hold this screen's serial number: do not post it publicly.\n\n"
        try (tete + rapport(img)).write(to: d.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        return d
    }
}
