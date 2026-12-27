// Intel HEX files (text) → raw touch panel image starting at 0x1000, as TouchFlasher expects it.
// Panel firmware files are often shared in this format. Strict: any damaged line, overlap
// or start address other than the panel's is refused. No access to the device.
import Foundation

enum IntelHex {
    struct Erreur: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }

    /// The file looks like Intel HEX (first character ":").
    static func reconnu(_ d: [UInt8]) -> Bool { d.first == UInt8(ascii: ":") }

    /// Raw image of the file. `debut`: address the data must start at. `tailleMax`: largest image accepted.
    /// Gaps between records are filled with 0xFF (erased flash).
    static func image(_ d: [UInt8], debut: Int, tailleMax: Int) throws -> [UInt8] {
        var img = [UInt8](), ecrit = [Bool]()
        var base = 0, fini = false, n = 0
        for ligne in d.split(whereSeparator: { $0 == 0x0A || $0 == 0x0D }) {
            n += 1
            var l = ligne
            while let c = l.last, c == 0x20 || c == 0x09 { l = l.dropLast() }
            if l.isEmpty { continue }
            guard !fini else { throw Erreur("line \(n): data after the end-of-file record") }
            guard l.first == UInt8(ascii: ":"), l.count >= 11, l.count % 2 == 1 else { throw Erreur("line \(n): not an Intel HEX record") }
            let car = Array(l.dropFirst())
            var o = [UInt8]()
            for i in stride(from: 0, to: car.count, by: 2) {
                guard let h = chiffre(car[i]), let b = chiffre(car[i + 1]) else { throw Erreur("line \(n): invalid character") }
                o.append(h << 4 | b)
            }
            guard o.count == Int(o[0]) + 5 else { throw Erreur("line \(n): wrong length") }
            guard o.reduce(UInt8(0), { $0 &+ $1 }) == 0 else { throw Erreur("line \(n): wrong checksum (damaged file)") }
            let adr = Int(o[1]) << 8 | Int(o[2]), donnees = o[4..<(o.count - 1)]
            switch o[3] {
            case 0x00:
                for (i, v) in donnees.enumerated() {
                    let p = base + adr + i - debut
                    guard p >= 0, p < tailleMax else {
                        throw Erreur(String(format: "line %d: address 0x%X is outside the touch panel firmware area", n, base + adr + i))
                    }
                    if p >= img.count {
                        ecrit += [Bool](repeating: false, count: p + 1 - img.count)
                        img += [UInt8](repeating: 0xFF, count: p + 1 - img.count)
                    }
                    guard !ecrit[p] else { throw Erreur(String(format: "line %d: address 0x%X is given twice", n, base + adr + i)) }
                    img[p] = v; ecrit[p] = true
                }
            case 0x01: fini = true
            case 0x02, 0x04:
                guard donnees.count == 2 else { throw Erreur("line \(n): wrong address record") }
                base = donnees.reduce(0) { $0 << 8 | Int($1) } << (o[3] == 0x02 ? 4 : 16)
            case 0x03, 0x05: break                       // start address of the program: not part of the image
            default: throw Erreur("line \(n): unknown record type \(o[3])")
            }
        }
        guard fini else { throw Erreur("no end-of-file record (truncated file)") }
        guard ecrit.first == true else { throw Erreur(String(format: "the data does not start at address 0x%X", debut)) }
        return img
    }

    private static func chiffre(_ c: UInt8) -> UInt8? {
        switch c {
        case 0x30...0x39: return c - 0x30
        case 0x41...0x46: return c - 0x41 + 10
        case 0x61...0x66: return c - 0x61 + 10
        default: return nil
        }
    }
}
