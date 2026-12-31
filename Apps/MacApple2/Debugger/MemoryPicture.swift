import A2Kit
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Memory as the video would draw it: what the Graphics window shows, on either system.
struct MemoryPicture: Equatable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case text = "Text", text80 = "Text, 80 columns", lores = "Lo-res", hires = "Hi-res", dhires = "Double hi-res", characters = "Characters", shapes = "Shapes"
        var id: Self { self }
        /// A whole screen, in the order that the video reads it.
        var isScreen: Bool { self != .characters && self != .shapes }
        /// How wide a dot is, when it's 1 high.
        var shape: Double { self == .text80 || self == .dhires ? 0.4286 : 0.857 }
        /// Whether there's a choice of dots or colours.
        var canColour: Bool { self == .hires || self == .dhires || self == .shapes }
    }
    var kind = Kind.text
    /// In the main memory, for a screen: the double ones have the same place in the auxiliary's as well.
    var address: UInt32 = 0x400
    var colour = false
    /// For what isn't a screen: how many across and down; and for shapes, how big each is.
    var across = 16, down = 16, bytes = 2, lines = 16
    /// The alternate characters are on.
    var alternate = false

    /// How big a piece is in dots, with any gap after it, and in memory.
    private var cell: (width: Int, height: Int, gap: Int, bytes: Int) {
        kind == .characters ? (7, 8, 1, 8) : (bytes * 7, lines, 2, bytes * lines)
    }
    /// How far it is to the next lot, and to the next piece.
    var page: Int { switch kind { case .text, .text80, .lores: 0x400; case .hires, .dhires: 0x2000; default: across * down * cell.bytes } }
    var one: Int { switch kind { case .text, .text80, .lores, .hires, .dhires: 1; default: cell.bytes } }

    /// What the video's showing now; or how it'd show another sort of thing, from where it looks for those.
    static func now(_ s: A2, _ wanted: Kind?) -> MemoryPicture {
        let h = s.object("hardware"), v = h["video"] as? JSON ?? [:]
        let kinds: [Kind] = [.text, .text80, .lores, .lores, .hires, .dhires, .hires], mode = v["modeNumber"] as? Int ?? 0
        var p = MemoryPicture()
        p.kind = wanted ?? (kinds.indices.contains(mode) ? kinds[mode] : .text)
        p.alternate = (h["switches"] as? [JSON] ?? []).contains { $0["name"] as? String == "ALTCHARSET" && $0["on"] as? Bool == true }
        switch p.kind {
        case .text, .text80, .lores: p.address = u32(v["text"])
        case .hires, .dhires: (p.address, p.colour) = (u32(v["graphics"]), true)
        // (The letters as they're shown, and then wherever a game might keep its own.)
        case .characters: p.address = p.alternate ? 0x34000 + 0x1000 : 0x34000
        case .shapes: p.address = 0x6000
        }
        return p
    }

    /// Where a line of a screen starts, from the top of it: Woz's order, which saved a chip.
    private func row(_ y: Int) -> Int {
        switch kind {
        case .hires, .dhires: (y & 7) << 10 | (y >> 3 & 7) << 7 | (y >> 6) * 40
        default: (y & 7) << 7 | (y >> 3) * 40
        }
    }
    /// What's at a dot.
    func address(x: Int, y: Int) -> UInt32? {
        switch kind {
        case .text: address + UInt32(row(y / 8) + x / 7)
        case .lores: address + UInt32(row(y / 8) + x / 7)
        // (Each byte of the auxiliary's comes before the one in the main memory.)
        case .text80: address + UInt32(row(y / 8) + x / 14) + (x / 7 & 1 == 0 ? 0x20000 : 0)
        case .hires: address + UInt32(row(y) + x / 7)
        case .dhires: address + UInt32(row(y) + x / 14) + (x / 7 & 1 == 0 ? 0x20000 : 0)
        case .characters, .shapes:
            {
                let c = cell, (i, j) = (x / (c.width + c.gap), y / (c.height + c.gap)), (dx, dy) = (x % (c.width + c.gap), y % (c.height + c.gap))
                guard i < across, j < down else { return nil }
                return address &+ UInt32((j * across + i) * c.bytes + (kind == .shapes && dx < c.width && dy < c.height ? dy * bytes + dx / 7 : 0))
            }()
        }
    }

    /// The core's colours as pixels, and hi-res's of those.
    private static let inks = A2Kit.Ink.all.map { 0xFF00_0000 | ($0.rgb & 0xFF) << 16 | $0.rgb & 0xFF00 | $0.rgb >> 16 & 0xFF }
    private static let white: UInt32 = 0xFFFF_FFFF, black: UInt32 = 0xFF00_0000, gap: UInt32 = 0xFF20_2020

    /// A row of hi-res's bytes as dots. In colour, one by itself is whichever its place and its byte's top bit make it, and two together are white.
    private func dots(_ b: ArraySlice<UInt8>) -> [UInt32] {
        let l = Array(b), n = l.count * 7
        func on(_ x: Int) -> Bool { x >= 0 && x < n && l[x / 7] >> (x % 7) & 1 != 0 }
        return (0..<n).map { x in
            guard colour else { return on(x) ? Self.white : Self.black }
            let high = l[x / 7] & 0x80 != 0, tint = Self.inks[x & 1 == 0 ? (high ? 6 : 3) : (high ? 9 : 12)]
            if on(x) { return on(x - 1) || on(x + 1) ? Self.white : tint }
            // (Between two of the same colour, it's filled in.)
            return on(x - 1) && on(x + 1) ? Self.inks[(x - 1) & 1 == 0 ? (high ? 6 : 3) : (high ? 9 : 12)] : Self.black
        }
    }

    /// (On the emulation thread. It's the memory itself that it sees, whatever's switched in.)
    func image(_ s: A2) -> CGImage? {
        guard Self.inks.count == 16 else { return nil }
        let main = { (n: Int) in s.peek(address < 0x10000 ? 0x10000 + address : address, n) }, aux = { (n: Int) in s.peek(address < 0x10000 ? 0x20000 + address : address, n) }
        var px: [UInt32], w: Int, h: Int
        switch kind {
        case .text, .text80:
            let glyphs = s.peek(alternate ? 0x35000 : 0x34000, 2048), a = main(0x400), b = kind == .text80 ? aux(0x400) : [], n = kind == .text80 ? 80 : 40
            (w, h) = (n * 7, 192)
            px = [UInt32](repeating: Self.black, count: w * h)
            for y in 0..<24 { for x in 0..<n {
                let c = n == 80 ? (x & 1 == 0 ? b : a)[row(y) + x / 2] : a[row(y) + x]
                for l in 0..<8 { let g = glyphs[Int(c) * 8 + l]; for i in 0..<7 where g >> i & 1 != 0 { px[(y * 8 + l) * w + x * 7 + i] = Self.white } }
            } }
        case .lores:
            let a = main(0x400)
            (w, h) = (280, 192)
            px = (0..<h).flatMap { y in (0..<w).map { x in let c = a[row(y / 8) + x / 7]; return Self.inks[Int(y & 4 == 0 ? c & 15 : c >> 4)] } }
        case .hires:
            let a = main(0x2000)
            (w, h) = (280, 192)
            px = (0..<h).flatMap { y in dots(a[row(y)..<(row(y) + 40)]) }
        case .dhires:
            let a = main(0x2000), b = aux(0x2000)
            (w, h) = (560, 192)
            px = (0..<h).flatMap { y -> [UInt32] in
                let r = row(y), on = (0..<w).map { x in (x / 7 & 1 == 0 ? b : a)[r + x / 14] >> (x % 7) & 1 }
                if !colour { return on.map { $0 != 0 ? Self.white : Self.black } }
                // Four dots to a colour, which starts a dot sooner than they do.
                return (0..<w).map { x in let g = x & ~3, v = (0..<4).reduce(0) { $0 | Int(on[g + $1]) << $1 }; return Self.inks[(v << 1 | v >> 3) & 15] }
            }
        case .characters, .shapes:
            let c = cell, n = across * down, data = s.peek(address, n * c.bytes)
            (w, h) = (across * (c.width + c.gap), down * (c.height + c.gap))
            px = [UInt32](repeating: Self.gap, count: w * h)
            for i in 0..<n { for y in 0..<c.height {
                let from = i * c.bytes + y * (c.width / 7), to = (i / across * (c.height + c.gap) + y) * w + i % across * (c.width + c.gap)
                for (x, p) in dots(data[from..<(from + c.width / 7)]).enumerated() { px[to + x] = p }
            } }
        }
        return CGImage.pixels(px, width: w, height: h)
    }
}
