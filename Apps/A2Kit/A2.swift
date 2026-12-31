import CA2
import Foundation

public struct A2Error: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct Picture: Sendable {
    public static let width = Int(A2_WIDTH), height = Int(A2_HEIGHT)
    /// RGBA, a byte each.
    public var pixels = [UInt32](repeating: 0xFF00_0000, count: width * height)
    public var number: UInt64 = 0
    public var rows: Range<Int> { 0..<Self.height }
    /// Its shape on a monitor: a pixel's half of one of the 280 across, so about half as wide as it's tall.
    public var aspect: Double { Self.aspect }
    public static let aspect = 521.0 / 432
    public init() {}
}

/// What's held down: seven bytes of keys, then buttons and the joystick (a bit set is one down), the paddles, and where the mouse is.
public struct Keys: Sendable, Equatable {
    public static let held = 0..<10, paddles = 12..<16
    /// (A joystick at rest has its paddles in the middle.)
    public static let middle: UInt8 = 127
    public var rows = [UInt8](repeating: 0, count: 12) + [UInt8](repeating: middle, count: 4) + [0, 0, 0, 0]
    public init() {}
    public init(_ codes: some Sequence<UInt8>) { for c in codes { press(c) } }
    /// A key's code is its byte times 16, and its bit.
    public mutating func press(_ code: UInt8) { rows[Int(code >> 4)] |= 1 << (code & 7) }
    public func holds(_ code: UInt8) -> Bool { rows[Int(code >> 4)] >> (code & 7) & 1 != 0 }
    /// Both at once. Whichever paddle isn't in the middle is the one that's being turned.
    public func union(_ o: Keys) -> Keys {
        var k = self
        for i in Self.held { k.rows[i] |= o.rows[i] }
        for i in Self.paddles where k.rows[i] == Self.middle { k.rows[i] = o.rows[i] }
        for i in stride(from: 16, to: 20, by: 2) {
            let sum = (UInt16(k.rows[i]) | UInt16(k.rows[i + 1]) << 8) &+ (UInt16(o.rows[i]) | UInt16(o.rows[i + 1]) << 8)
            (k.rows[i], k.rows[i + 1]) = (UInt8(truncatingIfNeeded: sum), UInt8(sum >> 8))
        }
        return k
    }
    public mutating func setPaddle(_ i: Int, _ v: UInt8) { rows[12 + i] = v }
    /// Where the mouse has got to: it's how far that moves that counts, and it can go round.
    public mutating func setMouse(x: Int, y: Int) {
        for (i, v) in [x, y].enumerated() {
            rows[16 + i * 2] = UInt8(truncatingIfNeeded: v)
            rows[17 + i * 2] = UInt8(truncatingIfNeeded: v >> 8)
        }
    }

    /// Every key's name and code, as the core has them.
    public static let named: [(name: String, code: UInt8)] = ((try? A2.command("keys")) as? [[String: Any]] ?? []).map { ($0["name"] as? String ?? "", UInt8($0["code"] as? Int ?? 0)) }
    private static let byName = Dictionary(named.map { ($0.name.lowercased(), $0.code) }, uniquingKeysWith: { a, _ in a })
    public static func code(_ name: String) -> UInt8? { byName[name.lowercased()] }

    public struct Stroke: Sendable { public let code: UInt8, shift: Bool }
    private static func strokes(old: Bool) -> [Character: Stroke] {
        let all = (32..<127).map { Character(UnicodeScalar($0)) }
        let l = (try? A2.command("character", ["text": String(all), "old": old])) as? [Any] ?? []
        var d: [Character: Stroke] = [:]
        for (c, s) in zip(all, l) {
            guard let s = s as? [String: Any], let code = s["code"] as? Int else { continue }
            d[c] = Stroke(code: UInt8(code), shift: s["shift"] is Int)
        }
        return d
    }
    private static let characters = strokes(old: false), oldCharacters = strokes(old: true)
    /// The keys that type a character: a II and a II+ have some of them elsewhere.
    public static func stroke(_ c: Character, old: Bool = false) -> Stroke? { (old ? oldCharacters : characters)[c] }
}

public struct Lights: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let drive1 = Lights(rawValue: 1), drive2 = Lights(rawValue: 2), hardDisc = Lights(rawValue: 4)
    public static let writing = Lights(rawValue: 16), typing = Lights(rawValue: 32), discMotor = Lights(rawValue: 64), loading = Lights(rawValue: 128)
}

/// An Apple II: the Rust core's session. Not thread-safe: use it from one thread at a time.
public final class A2: @unchecked Sendable {
    public enum Stop: Int32 { case ran, frame, debugger }
    public static let thumbnailSize = (width: Int(A2_THUMB_WIDTH), height: Int(A2_THUMB_HEIGHT))

    private let s: OpaquePointer

    /// An Enhanced IIe, with MacApple2's own ROMs.
    public init() { s = a2_new() }

    deinit { a2_free(s) }

    private static func take(_ p: UnsafeMutablePointer<CChar>?) -> String? {
        guard let p else { return nil }
        defer { a2_string_free(p) }
        return String(cString: p)
    }

    public func run(cycles: UInt64) -> Stop { Stop(rawValue: a2_run(s, cycles)) ?? .ran }
    public var now: UInt64 { a2_now(s) }
    /// Cycles a second, and in a frame: a European one's and an American one's are different.
    public var hz: Double { Double(a2_hz(s)) }
    public var frameCycles: UInt64 { UInt64(a2_frame_cycles(s)) }

    public func picture() -> Picture {
        var p = Picture()
        if let px = a2_frame(s, &p.number) { p.pixels = Array(UnsafeBufferPointer(start: px, count: Picture.width * Picture.height)) }
        return p
    }

    public func takeAudio(_ buffer: inout [Int16]) -> Int {
        buffer.withUnsafeMutableBufferPointer { a2_audio(s, $0.baseAddress!, $0.count) }
    }
    /// What makes sounds: the speaker, and a Mockingboard's two chips of three voices.
    public static let voices = ["Speaker", "A", "B", "C", "D", "E", "F"]
    /// How loud each voice has been since last asked, 0 to 1.
    public func levels() -> [Float] {
        var l = [Float](repeating: 0, count: Self.voices.count)
        a2_levels(s, &l)
        return l
    }

    public func input(_ k: Keys) { a2_keys(s, k.rows) }
    public var lights: Lights { Lights(rawValue: a2_lights(s)) }
    /// Goes up when a disc's written to: 0 and 1 are the disc drives, 2 and 3 the hard discs.
    public func discWrites(_ drive: Int) -> UInt64 { a2_disc_writes(s, UInt32(drive)) }
    public var printed: UInt64 { a2_printed(s) }
    public var screenText: String { Self.take(a2_screen_text(s)) ?? "" }

    // MARK: Commands

    private static func command(_ s: OpaquePointer?, _ name: String, _ arguments: [String: Any]) throws -> Any {
        let json = try JSONSerialization.data(withJSONObject: arguments)
        let reply = take(a2_command(s, name, String(decoding: json, as: UTF8.self))) ?? "{}"
        let r = try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any] ?? [:]
        if let e = r["error"] as? String { throw A2Error(e) }
        return r["ok"] ?? NSNull()
    }

    @discardableResult
    public func command(_ name: String, _ arguments: [String: Any] = [:]) throws -> Any { try Self.command(s, name, arguments) }
    public func object(_ name: String, _ arguments: [String: Any] = [:]) -> [String: Any] {
        (try? command(name, arguments)) as? [String: Any] ?? [:]
    }
    public func list(_ name: String, _ arguments: [String: Any] = [:]) -> [[String: Any]] {
        (try? command(name, arguments)) as? [[String: Any]] ?? []
    }
    /// The few commands that don't need a machine: "look", "new_disc", "extract", "add", "delete", "rom", "add_roms", "keys", "character", "colours".
    @discardableResult
    public static func command(_ name: String, _ arguments: [String: Any] = [:]) throws -> Any { try command(nil, name, arguments) }

    /// 0 to FFFF is memory as the processor sees it; from 10000 it's the main RAM, 20000 the auxiliary, 30000 the ROM, and 34000 the characters.
    public func peek(_ address: UInt32, _ count: Int) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: count)
        a2_peek(s, address, &b, count)
        return b
    }
    @discardableResult
    public func poke(_ address: UInt32, _ bytes: [UInt8]) -> Bool { a2_poke(s, address, bytes, bytes.count) }

    // MARK: States

    public func saveState() -> Data {
        var n = 0
        guard let p = a2_save_state(s, &n) else { return Data() }
        defer { a2_bytes_free(p, n) }
        return Data(bytes: p, count: n)
    }
    public func loadState(_ d: Data) throws {
        let e = d.withUnsafeBytes { a2_load_state(s, $0.bindMemory(to: UInt8.self).baseAddress!, $0.count) }
        if let e = Self.take(e) { throw A2Error(e) }
    }

    public func thumbnail(_ index: Int) -> (at: UInt64, pixels: [UInt32]) {
        var p = [UInt32](repeating: 0, count: Self.thumbnailSize.width * Self.thumbnailSize.height)
        return (a2_thumbnail(s, index, &p), p)
    }
}

/// The Apple II's sixteen colours.
public struct Ink: Sendable, Identifiable {
    public let id: Int, name: String, rgb: UInt32
    public static let all: [Ink] = ((try? A2.command("colours")) as? [[String: Any]] ?? []).map {
        Ink(id: $0["number"] as? Int ?? 0, name: $0["name"] as? String ?? "", rgb: UInt32($0["rgb"] as? Int ?? 0))
    }
}
