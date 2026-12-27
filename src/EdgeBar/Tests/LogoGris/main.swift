import Foundation

var echecs = 0, total = 0
func test(_ nom: String, _ ok: Bool, _ d: String = "") { total += 1; if !ok { echecs += 1 }; print(ok ? "OK     " : "FAILED ", nom, d) }

let p = LogoGris.profil, b = p.blocs[0]
let base = (0..<0x80000).map { UInt8(truncatingIfNeeded: $0 &* 7 ^ $0 >> 9) }
test("block and row table: 0x529D7–0x552E0, the palette starts right after", p.zones == [0x529D7..<0x552E0])

// Padding: every reachable total, and only those
let table = (0..<16).map { UInt8($0) }
var juste = true
for n in 1...12 {
    for t in 0...8 * n + 2 {
        guard let r = LogoGris.remplissage(n, bits: t, table: table) else { continue }
        if r.count != n || r.reduce(0, { $0 + BootLogo.lengths[Int($1)] }) != t { juste = false }
    }
}
test("padding: exact number of values and bits", juste)
test("padding of a whole tile: any total from 218 to 1728 bits", (218...1728).allSatisfy { LogoGris.remplissage(216, bits: $0, table: table) != nil })

func verifier(_ nom: String, _ src: BootLogo.Pixels) {
    do {
        let r = try BootLogo.fabriquer(base: base, dessin: src, profil: p)
        let (px, d, _) = try BootLogo.rendu(r.image, b)
        let dehors = (0..<base.count).contains { r.image[$0] != base[$0] && !(b.adr..<b.finZone).contains($0) }
        let encore = try BootLogo.fabriquer(base: r.image, dessin: px, profil: p)
        test(nom, px == LogoGris.adapter(src) && !dehors && d.L == b.L && d.padFF && encore.image == r.image,
             "\(r.rapports.first?.tuiles ?? 0) tiles of \(b.tuilesMax - 1)")
    } catch { test(nom, false, "\(error)") }
}
let vide = [[UInt8]](repeating: [UInt8](repeating: 0, count: 672), count: 342)
verifier("none", vide)
verifier("all white (wider than the logo: scaled)", vide.map { $0.map { _ in 1 } })
var barre = vide
for y in 100..<200 { for x in 20..<650 { barre[y][x] = 1 } }
verifier("wide drawing, scaled", barre)
var g = SystemRandomNumberGenerator()
for k in 0..<30 {
    var px = vide
    for _ in 0..<4 {
        let x0 = Int.random(in: 170..<440, using: &g), y0 = Int.random(in: 0..<270, using: &g)
        for y in y0..<y0 + Int.random(in: 1...70, using: &g) { for x in x0..<x0 + Int.random(in: 1...60, using: &g) { px[y][x] = 1 } }
    }
    verifier("random rectangles \(k)", px)
}
do {
    let bruit = vide.map { $0.map { _ in UInt8.random(in: 0...1, using: &g) } }
    _ = try BootLogo.fabriquer(base: base, dessin: bruit, profil: p); test("noise refused", false)
} catch { test("noise refused", "\(error)".contains("different tiles")) }
var abime = (try? BootLogo.fabriquer(base: base, dessin: barre, profil: p).image) ?? base
abime[b.finZone - 1] ^= 1
test("damaged row table refused", (try? BootLogo.rendu(abime, b)) == nil)

#if canImport(CoreGraphics)
for (nom, px) in [("heart", coeur()), ("star", etoile()), ("skull", teteDeMort()), ("moon", lune()), ("bolt", eclair()), ("flame", flamme()),
                  ("crown", couronne()), ("cat", chat()), ("paw", patte()), ("rocket", fusee())] { verifier(nom, px) }
if let cg = BootLogo.chargerImage(URL(fileURLWithPath: CommandLine.arguments[1])) { verifier("smiley", BootLogo.dessin(depuis: cg)) } else { test("smiley", false) }
#endif
print(echecs == 0 ? "\(total) checks, all passed" : "\(echecs) FAILED out of \(total)")
exit(echecs == 0 ? 0 : 1)
