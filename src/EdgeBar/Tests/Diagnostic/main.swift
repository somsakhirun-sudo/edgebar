import Foundation

var echecs = 0, total = 0
func test(_ nom: String, _ ok: Bool) { total += 1; if !ok { echecs += 1; print("FAILED: \(nom)") } }
func refuse(_ nom: String, _ texte: String, _ mot: String) {
    do { _ = try IntelHex.image(Array(texte.utf8), debut: 0x1000, tailleMax: 0x3F000); test(nom, false) }
    catch { test("\(nom): \(error)", "\(error)".contains(mot)) }
}
func ligne(_ type: UInt8, _ adr: Int, _ d: [UInt8]) -> String {
    let o = [UInt8(d.count), UInt8(adr >> 8 & 255), UInt8(adr & 255), type] + d
    return ":" + (o + [0 &- o.reduce(0, &+)]).map { String(format: "%02X", $0) }.joined() + "\r\n"
}

// MARK: Intel HEX
let fin = ligne(1, 0, [])
let source = (0..<70_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 7) }
for (nom, type, decalage) in [("segment", UInt8(2), 4), ("linear", UInt8(4), 16)] {
    var t = "", base = -1
    for i in stride(from: 0, to: source.count, by: 16) {
        let a = 0x1000 + i
        if a >> 16 != base { base = a >> 16; let v = (base << 16) >> decalage; t += ligne(type, 0, [UInt8(v >> 8), UInt8(v & 255)]) }
        t += ligne(0, a & 0xFFFF, Array(source[i..<min(i + 16, source.count)]))
    }
    let r = try? IntelHex.image(Array((t + fin).utf8), debut: 0x1000, tailleMax: 0x3F000)
    test("\(nom) addresses past 64 KB", r == source)
}
test("gap filled with FF", (try? IntelHex.image(Array((ligne(0, 0x1000, [1]) + ligne(0, 0x1003, [2]) + fin).utf8), debut: 0x1000, tailleMax: 16)) == [1, 0xFF, 0xFF, 2])
refuse("checksum", ":0110000001EF\n" + fin, "checksum")
refuse("truncated", ligne(0, 0x1000, [1]), "end-of-file")
refuse("bootloader area", ligne(0, 0x0FFF, [1]) + fin, "outside")
refuse("too far", ligne(4, 0, [0, 4]) + ligne(0, 0, [1]) + fin, "outside")
refuse("wrong start", ligne(0, 0x1004, [1]) + fin, "start")
refuse("overlap", ligne(0, 0x1000, [1, 2]) + ligne(0, 0x1001, [3]) + fin, "twice")
refuse("no data", fin, "start")
refuse("not HEX", ":zz10000001EE\n" + fin, "invalid")

// MARK: Diagnostic
/// Synthetic logo block (a disc) of `w` × `h`, with its line table.
func bloc(_ w: Int, _ h: Int) throws -> [UInt8] {
    var px = [[UInt8]](repeating: [UInt8](repeating: 0, count: w), count: h)
    for y in 0..<h { for x in 0..<w { let dx = x - w / 2, dy = y - h / 2; if dx * dx + dy * dy < 3600 { px[y][x] = 1 } } }
    let lg = BootLogo.versLogo(px)
    let carte = lg.rows.count * 3 + 3 + lg.cells.joined().count * 3
    let nib = try BootLogo.nibbles(lg, debutTuiles: (carte + 26) / 27 * 27)
    return BootLogo.encode(nib, table: BootLogo.tableParFrequence(nib)) + BootLogo.tableLignes(lg.cells)
}
var img = [UInt8](repeating: 0xFF, count: 0x80000)
test("empty image", DiagnosticLogo.rapport(img).contains("block headers: 0"))
let connu = try bloc(672, 342), autre = try bloc(600, 306)
img.replaceSubrange(0x62973..<0x62973 + connu.count, with: connu)
img.replaceSubrange(0x70000..<0x70000 + autre.count, with: autre)
let r = DiagnosticLogo.rapport(img), l = r.split(separator: "\n")
test("known shape", l.contains { $0.hasPrefix("0x62973") && $0.contains("rows=19 code=11  width=672") && $0.contains("line table=yes") && $0.contains("known logo shape") })
test("logo of another size, unseen by the detector", l.contains { $0.hasPrefix("0x70000") && $0.contains("rows=17 code=11  width=600") && !$0.contains("known") })
do { _ = try BootLogo.detecterProfil(img, version: "test"); test("detector still refuses", false) }
catch { test("detector still refuses", "\(error)".contains("1 landscape block(s), 0 portrait")) }
// damaged data must never crash the report: random bytes, and headers up to the very end of the image
var g = SystemRandomNumberGenerator()
for _ in 0..<40 {
    var b = (0..<4096).map { _ in UInt8.random(in: 0...255, using: &g) }
    for p in [0, 700, 2000, 4086] { b.replaceSubrange(p..<p + 10, with: [0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF, 0, UInt8.random(in: 0...255, using: &g)]) }
    _ = DiagnosticLogo.rapport(b)
    var c = Array(img[0x62973..<0x62973 + connu.count])
    for _ in 0..<3 { c[Int.random(in: 10..<c.count, using: &g)] = UInt8.random(in: 0...255, using: &g) }
    _ = DiagnosticLogo.rapport(c)
}
test("damaged data", true)
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let d = try DiagnosticLogo.enregistrer(img, affichage: "20250714V1", mcu: "V1.00.20", erreur: "logo not found", sha: "abc", parent: tmp)
test("image kept", (try? Data(contentsOf: d.appendingPathComponent("display-chip.bin"))) == Data(img))
test("report kept", (try? String(contentsOf: d.appendingPathComponent("report.txt"), encoding: .utf8))?.contains("display chip: 20250714V1") == true)
try DiagnosticLogo.completer(d, "added section")
let complet = try String(contentsOf: d.appendingPathComponent("report.txt"), encoding: .utf8)
test("section added", complet.contains("0x62973") && complet.hasSuffix("added section\n"))
try? FileManager.default.removeItem(at: tmp)

// Optional: a real touch firmware file, converted
if CommandLine.arguments.count > 1, let f = FileManager.default.contents(atPath: CommandLine.arguments[1]) {
    let i = try IntelHex.image([UInt8](f), debut: 0x1000, tailleMax: 0x3F000)
    print("converted: \(i.count) bytes"); if CommandLine.arguments.count > 2 { try Data(i).write(to: URL(fileURLWithPath: CommandLine.arguments[2])) }
}
print(echecs == 0 ? "\(total) tests passed" : "\(echecs) of \(total) FAILED")
exit(echecs == 0 ? 0 : 1)
