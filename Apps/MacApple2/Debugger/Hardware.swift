import A2Kit
import Foundation

/// Names and what they are, in groups.
struct Facts: Identifiable {
    let title: String, rows: [(String, String)]
    var id: String { title }
    init(_ title: String, _ rows: [(String, String)?]) { (self.title, self.rows) = (title, rows.compactMap { $0 }) }
}

/// The core's account of the hardware, in words: for the debugger's side, on either system.
enum Hardware {
    private static func part(_ h: JSON, _ k: String) -> JSON { h[k] as? JSON ?? [:] }
    private static func yes(_ v: Any?) -> Bool { v as? Bool ?? false }
    private static func hex2(_ v: Any?) -> String { String(format: "%02X", u32(v)) }

    static func video(_ v: JSON) -> [Facts] {
        [Facts("", [
            ("Mode", "\(v["mode"] ?? "")"),
            ("Beam", "line \(v["line"] ?? 0) of \(v["lines"] ?? 0), cycle \(v["cycle"] ?? 0)\(yes(v["blanking"]) ? ", blanked" : "")"),
            ("Text page", "$" + hex4(u32(v["text"]))),
            ("Hi-res page", "$" + hex4(u32(v["graphics"]))),
            ("Reading from", "$" + hex4(u32(v["reading"]))),
        ])]
    }
    /// What a voice's tone is, from nought.
    static func hertz(_ h: JSON, _ n: Int) -> String {
        let chips = part(h, "mockingboard")["chips"] as? [JSON] ?? []
        guard chips.indices.contains(n / 3), let l = chips[n / 3]["voices"] as? [JSON], l.indices.contains(n % 3) else { return "" }
        let v = l[n % 3], f = v["hertz"] as? Double ?? 0
        guard yes(v["envelope"]) || v["volume"] as? Int ?? 0 > 0 else { return "–" }
        return yes(v["tone"]) ? f < 10000 ? "\(Int(f))" : "\(Int(f / 1000))k" : yes(v["noise"]) ? "noise" : "–"
    }
    static func sound(_ h: JSON) -> [Facts] {
        let vias = part(h, "mockingboard")["vias"] as? [JSON] ?? []
        return vias.enumerated().map { n, v in
            func timer(_ k: String) -> String { let t = part(v, k); return "\(t["value"] ?? 0) of \(t["latch"] ?? 0)\(yes(t["repeats"]) ? ", repeating" : "")" }
            return Facts("Mockingboard 6522 \(n + 1)\(yes(v["interrupt"]) ? " (interrupting)" : "")", [("Timer 1", timer("timer1")), ("Timer 2", timer("timer2")), ("Ports", "A \(hex2(v["portA"]))  B \(hex2(v["portB"]))")])
        }
    }
    static func rest(_ h: JSON) -> [Facts] {
        let k = part(h, "keyboard"), key = k["key"] as? Int ?? 0, m = h["mouse"] as? JSON
        let drives = (h["drives"] as? [JSON] ?? []).map { v in
            ("Drive \(v["number"] ?? 1)", [yes(v["disc"]) ? "a disc in it" : "empty", "track \((v["track"] as? Double ?? 0).formatted())", yes(v["motor"]) ? yes(v["writing"]) ? "writing" : "going round" : nil].compactMap(\.self).joined(separator: ", "))
        }
        let hard = (h["hardDiscs"] as? [JSON] ?? []).filter { yes($0["disc"]) }.map { ("Hard disc \($0["number"] ?? 1)", yes($0["light"]) ? yes($0["writing"]) ? "writing" : "reading" : "ready") }
        return [
            Facts("Controls", [
                ("Keyboard", "$" + hex2(key) + ((33..<127).contains(key) ? " (\(Character(UnicodeScalar(UInt8(key)))))" : "") + (yes(k["waiting"]) ? ", not read yet" : "")),
                ("Paddles", (h["paddles"] as? [Int] ?? []).map(String.init).joined(separator: ", ")),
                m.map { ("Mouse", yes($0["on"]) ? "\($0["x"] ?? 0), \($0["y"] ?? 0)\(yes($0["button"]) ? ", pressed" : "")" : "not in use") },
                ("Clock", (h["time"] as? String ?? "").replacingOccurrences(of: "T", with: " ")),
            ]),
            Facts("Discs", drives + hard),
        ]
    }
}
