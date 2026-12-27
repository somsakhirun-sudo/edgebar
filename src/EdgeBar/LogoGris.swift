// Boot logo of the older display chip version 20250714V1 (microcontroller V1.00.20): another format than 0501V_RC21.
// Worked out on an image read from such a screen (27 Dec 2026).
//   - ONE block, 348×342, at the center of the screen (no copy per orientation), same compression (BootLogo.decode);
//   - map: 19 rows "80 11 n", 00 00 00, then the cells: "00 w c" = w pixels of color c; "C0 i 00" = 4-bit tile i;
//     "4C i fb" = 1-bit tile i, colors f and b; "9F i .." = 2-bit tile (the last two only in the original);
//   - tiles from byte 783 (29 × 27): 1-bit tile i at 27 × i, 4-bit tile i at 108 × i: four 1-bit planes, lowest bit first;
//     the original keeps the first 16 units (432 bytes) for its 1-bit and 2-bit tiles, so its 4-bit tiles are 4…159;
//   - colors: 16-color palette right after the row table. The original uses 0 black, 7 gray, 8 light gray, 15 white.
// A new logo uses only what the original has: blank runs and 4-bit tiles 4…159, the same decompressed size, the same
// compressed length. The palette and everything else in the flash are never changed.
import Foundation

extension BootLogo.Bloc {
    /// Block in the 16-color format of 20250714V1.
    var gris: Bool { w == LogoGris.largeur && h == LogoGris.hauteur }
}

enum LogoGris {
    static let largeur = 348, hauteur = 342
    static let profil = BootLogo.Profil(version: "20250714V1", blocs: [
        BootLogo.Bloc(adr: 0x529D7, nom: "centre", deg: 0, dx: 0, dy: 0, w: largeur, h: hauteur, debutTuiles: 783, L: 10457, tuilesMax: 156, lignes: 19),
    ])
    /// Decompressed size (nibbles), first 4-bit tile, most cells the map can hold.
    static let taille = 36126, premiere = 4, cellulesMax = (783 - 19 * 3 - 3) / 3
    /// Palette colors used, with their brightness.
    static let niveaux: [(c: UInt8, v: UInt8)] = [(0, 0), (7, 0x80), (8, 0xC0), (15, 0xFF)]
    static func luminosite(_ c: UInt8) -> UInt8 { niveaux.first { $0.c == c }?.v ?? c * 17 }

    // MARK: Tiles

    /// 4-bit tile (18 rows of 12 colors) → 216 nibbles.
    static func versTuile(_ px: [[UInt8]]) -> [UInt8] {
        var t: [UInt8] = []
        for plan in 0..<4 { t += BootLogo.lignesVersTuile(px.map { r in r.map { ($0 >> UInt8(plan)) & 1 } }) }
        return t
    }
    /// Tile starting at nibble `a`, of `plans` planes → 18 rows of 12 values.
    static func depuisTuile(_ n: [UInt8], _ a: Int, plans: Int) -> [[UInt8]] {
        var px = [[UInt8]](repeating: [UInt8](repeating: 0, count: 12), count: 18)
        for plan in 0..<plans {
            let l = BootLogo.tuileVersLignes(Array(n[a + plan * 54..<a + plan * 54 + 54]))
            for y in 0..<18 { for x in 0..<12 { px[y][x] |= l[y][x] << UInt8(plan) } }
        }
        return px
    }

    // MARK: Decoding

    /// The drawing of a block (colors 0–15). Throws on anything the original format does not allow.
    static func rendu(_ img: [UInt8], _ b: BootLogo.Bloc) throws -> (BootLogo.Pixels, BootLogo.Bloque, BootLogo.Logo) {
        let d = try BootLogo.decode(img, b.adr)
        guard d.nibbles.count == taille else { throw BootLogo.Erreur("unexpected decompressed size") }
        let n = d.nibbles, t0 = b.debutTuiles
        func octet(_ i: Int) -> UInt8 { n[2 * i] << 4 | n[2 * i + 1] }
        var rows: [BootLogo.Cell] = []
        for r in 0..<b.lignes {
            let l: BootLogo.Cell = [octet(3 * r), octet(3 * r + 1), octet(3 * r + 2)]
            guard l[0] == 0x80, l[1] == 0x11 else { throw BootLogo.Erreur("unreadable map") }
            rows.append(l)
        }
        var p = 3 * b.lignes
        guard octet(p) == 0, octet(p + 1) == 0, octet(p + 2) == 0 else { throw BootLogo.Erreur("unreadable map") }
        p += 3
        var cells: [[BootLogo.Cell]] = [], px: BootLogo.Pixels = []
        for r in rows {
            var bande = [[UInt8]](repeating: [], count: 18), rc: [BootLogo.Cell] = []
            for _ in 0..<Int(r[2]) {
                guard p + 3 <= t0 else { throw BootLogo.Erreur("map longer than the space before the tiles") }
                let c: BootLogo.Cell = [octet(p), octet(p + 1), octet(p + 2)]
                p += 3; rc.append(c)
                let i = Int(c[1]), motif: [[UInt8]]
                switch c[0] {
                case 0x00: motif = [[UInt8]](repeating: [UInt8](repeating: c[2] & 15, count: i), count: 18)
                case 0x4C where 2 * (t0 + 27 * i) + 54 <= n.count:
                    motif = depuisTuile(n, 2 * (t0 + 27 * i), plans: 1).map { $0.map { $0 != 0 ? c[2] >> 4 : c[2] & 15 } }
                case 0xC0 where 2 * (t0 + 108 * i) + 216 <= n.count:
                    motif = depuisTuile(n, 2 * (t0 + 108 * i), plans: 4)
                case 0x9F:   // single 2-bit tile of the original, on the edge of the white area: drawn plain gray
                    motif = [[UInt8]](repeating: [UInt8](repeating: 7, count: 12), count: 18)
                default: throw BootLogo.Erreur("unknown cell in the map")
                }
                for y in 0..<18 { bande[y] += motif[y] }
            }
            guard bande[0].count == b.w else { throw BootLogo.Erreur("row of an unexpected width") }
            cells.append(rc); px += bande
        }
        guard d.fin + 2 * b.lignes <= img.count, Array(img[d.fin..<d.fin + 2 * b.lignes]) == BootLogo.tableLignes(cells) else {
            throw BootLogo.Erreur("the row table does not match the map")
        }
        return (px, d, BootLogo.Logo(rows: rows, cells: cells, tiles: [], trailer: []))
    }

    // MARK: Building

    /// App drawing (672×342, 0/1) → 348×342 in the logo's four colors: cut around its center if it fits, otherwise
    /// scaled down with smooth edges. A drawing already in the logo's format is kept as is.
    static func adapter(_ src: BootLogo.Pixels) -> BootLogo.Pixels {
        let H = src.count, W = src.first?.count ?? 0
        if W == largeur && H == hauteur { return src }
        var x0 = W, x1 = -1, y0 = H, y1 = -1
        for y in 0..<H { for x in 0..<W where src[y][x] != 0 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        var out = [[UInt8]](repeating: [UInt8](repeating: 0, count: largeur), count: hauteur)
        guard x1 >= x0, y1 >= y0 else { return out }
        let marge = (W - largeur) / 2
        if H == hauteur, x0 >= marge, x1 < marge + largeur {
            for y in 0..<H { for x in 0..<largeur where src[y][x + marge] != 0 { out[y][x] = 15 } }
            return out
        }
        // average over 4 × 4 points per pixel, the drawing's box centered in the logo
        let bw = Double(x1 - x0 + 1), bh = Double(y1 - y0 + 1)
        let e = max(bw / Double(largeur - 12), bh / Double(hauteur - 6))
        let cx = Double(x0) + bw / 2, cy = Double(y0) + bh / 2
        for y in 0..<hauteur {
            for x in 0..<largeur {
                var n = 0
                for j in 0..<4 {
                    let sy = Int((cy + (Double(y) + (Double(j) + 0.5) / 4 - Double(hauteur) / 2) * e).rounded(.down))
                    guard sy >= 0, sy < H else { continue }
                    for i in 0..<4 {
                        let sx = Int((cx + (Double(x) + (Double(i) + 0.5) / 4 - Double(largeur) / 2) * e).rounded(.down))
                        if sx >= 0, sx < W, src[sy][sx] != 0 { n += 1 }
                    }
                }
                let v = n * 255 / 16
                out[y][x] = niveaux.min { abs(Int($0.v) - v) < abs(Int($1.v) - v) }!.c
            }
        }
        return out
    }

    /// `n` values from `table` whose codes take exactly `bits` bits in total, or nil.
    static func remplissage(_ n: Int, bits: Int, table: [UInt8]) -> [UInt8]? {
        guard n > 0, bits >= n, bits <= 8 * n else { return bits == 0 && n == 0 ? [] : nil }
        let rangs: [Int: Int] = [1: 0, 3: 1, 4: 2, 5: 5, 6: 8, 7: 12, 8: 15]
        var out: [UInt8] = [], reste = bits
        for i in 0..<n {
            let apres = n - i - 1
            // the longest code that leaves something possible (no code is 2 bits long)
            guard let l = [8, 7, 6, 5, 4, 3, 1].first(where: { l in
                let r = reste - l
                return r >= apres && r <= 8 * apres && !(apres == 1 && r == 2) && !(r == apres + 1 && apres > 0)
            }) else { return nil }
            out.append(table[rangs[l]!]); reste -= l
        }
        return reste == 0 ? out : nil
    }

    /// `base` with the drawing `src` in its logo block: same address, same lengths; refused if it does not fit.
    static func fabriquer(base: [UInt8], dessin src: BootLogo.Pixels, profil: BootLogo.Profil) throws -> BootLogo.Resultat {
        guard let b = profil.blocs.first, b.gris, profil.blocs.count == 1 else { throw BootLogo.Erreur("unexpected profile") }
        let px = adapter(src)
        guard px.count == b.h, px.allSatisfy({ $0.count == b.w && $0.allSatisfy { $0 < 16 } }) else { throw BootLogo.Erreur("drawing of an unexpected size") }
        if let (px0, _, _) = try? rendu(base, b), px0 == px {
            return BootLogo.Resultat(image: base, rapports: [], modifies: 0)
        }
        var cells: [[BootLogo.Cell]] = [], tuiles: [[UInt8]] = [], index: [[UInt8]: Int] = [:]
        for ty in 0..<b.lignes {
            var rc: [BootLogo.Cell] = []
            for tx in 0..<b.w / 12 {
                let motif = (0..<18).map { Array(px[ty * 18 + $0][tx * 12..<tx * 12 + 12]) }
                let c = motif[0][0]
                if motif.allSatisfy({ $0.allSatisfy { $0 == c } }) {
                    if let d = rc.last, d[0] == 0, d[2] == c, d[1] <= 240 { rc[rc.count - 1][1] += 12 } else { rc.append([0, 12, c]) }
                } else {
                    let t = versTuile(motif), i = index[t] ?? tuiles.count
                    if i == tuiles.count { index[t] = i; tuiles.append(t) }
                    // an index too large is refused just below
                    rc.append([0xC0, UInt8(truncatingIfNeeded: i + premiere), 0])
                }
            }
            cells.append(rc)
        }
        let nCellules = cells.reduce(0) { $0 + $1.count }
        // one tile at least stays free: it absorbs the difference in compressed length
        guard tuiles.count < b.tuilesMax else {
            throw BootLogo.Erreur("\(tuiles.count) different tiles, the space only allows \(b.tuilesMax - 1). Simplify the image.")
        }
        guard nCellules <= cellulesMax else {
            throw BootLogo.Erreur("the map exceeds the available space (\(nCellules) cells for \(cellulesMax)). Simplify the image.")
        }
        var octets: [UInt8] = []
        for rc in cells { octets += [0x80, 0x11, UInt8(rc.count)] }
        octets += [0, 0, 0]
        for rc in cells { for c in rc { octets += c } }
        octets += [UInt8](repeating: 0, count: b.debutTuiles + 108 * premiere - octets.count)
        var nib: [UInt8] = []
        nib.reserveCapacity(taille)
        for o in octets { nib += [o >> 4, o & 15] }
        for t in tuiles { nib += t }
        let table = BootLogo.tableParFrequence(nib)
        var longueur = [Int](repeating: 0, count: 16)
        for (i, v) in table.enumerated() { longueur[Int(v)] = BootLogo.lengths[i] }
        let bits = nib.reduce(0) { $0 + longueur[Int($1)] }
        // the stream ends like the original: 8 bits at 1 at least, so 8 × (L − 1) bits of codes
        let libres = 8 * (b.L - 1) - bits
        guard let fin = remplissage(taille - nib.count, bits: libres, table: table) else {
            throw BootLogo.Erreur("the compressed drawing exceeds the available space (\(bits / 8) bytes for \(b.L)). Simplify the image.")
        }
        let blob = BootLogo.encode(nib + fin, table: table), lignes = BootLogo.tableLignes(cells)
        guard blob.count == 10 + b.L, b.adr + blob.count + lignes.count == b.finZone else { throw BootLogo.Erreur("unexpected length") }
        var img = base
        img.replaceSubrange(b.adr..<b.finZone, with: blob + lignes)
        // read-back: the written block gives back exactly the intended drawing
        guard try rendu(img, b).0 == px else { throw BootLogo.Erreur("read-back differs") }
        let rapport = BootLogo.Rapport(nom: b.nom, tuiles: tuiles.count, tuilesMax: b.tuilesMax, octets: blob.count, inchange: false)
        return BootLogo.Resultat(image: img, rapports: [rapport], modifies: (b.adr..<b.finZone).filter { img[$0] != base[$0] }.count)
    }
}
