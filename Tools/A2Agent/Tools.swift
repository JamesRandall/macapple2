#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import A2Kit

public protocol ToolProvider: AnyObject {
    var toolList: [[String: Any]] { get }
    func call(_ name: String, _ arguments: [String: Any]) -> [String: Any]
}

public func textResult(_ s: String) -> [String: Any] { ["content": [["type": "text", "text": s]]] }
public func errorResult(_ s: String) -> [String: Any] { ["content": [["type": "text", "text": s]], "isError": true] }
func imageResult(_ png: Data, _ text: String) -> [String: Any] {
    ["content": [["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"], ["type": "text", "text": text]]]
}

public let agentInstructions = """
MacApple2 is an Apple II (an Enhanced IIe with a 65C02, 128K, 80 columns, a Mockingboard, a mouse, two Disk II drives and two hard discs, unless it's been changed) \
with a full debugger. Type at it with type_text, hold keys with press_keys, load discs, hard discs, BASIC and 6502 source with open, let it run with run, \
and look at it with read_screen (the text) or screenshot. \
Write whole programs with set_listing (BASIC) or open on an .asm file (machine code, with source-level debugging). \
Everything is exact and repeatable: keep and restore take instant snapshots, and rewind, step_back and reverse_continue go back in time. \
Addresses can be numbers, hex strings ("$C000", "0xC000"), symbols, or expressions ("[$FB] + y"); the Monitor's routines are named already (COUT is $FDED). \
Memory from $10000 up is the main RAM whatever's switched in, from $20000 the auxiliary RAM, and from $30000 the ROM. \
Its BASIC and Monitor are free ones, not Apple's, unless its owner has fitted their own: BASIC's prompt is ] and it speaks Applesoft's language. \
There's no DOS or ProDOS until a disc with one on it has been started. A joystick is the paddles and joy left, joy fire and so on. \
A stopped Apple II stays stopped until continue, step or run.
"""

/// The tools agents get. Most are the core's own commands, described.
public final class A2Tools: ToolProvider {
    typealias Args = [String: Any]
    struct Tool {
        let name: String
        let about: String
        var properties: [String: [String: Any]] = [:]
        var required: [String] = []
        let run: (A2Tools, Args) throws -> [String: Any]
    }

    let machine: AgentMachine

    public init(machine: AgentMachine) { self.machine = machine }

    public var toolList: [[String: Any]] {
        Self.tools.map { ["name": $0.name, "description": $0.about,
                          "inputSchema": ["type": "object", "properties": $0.properties, "required": $0.required] as [String: Any]] }
    }

    public func call(_ name: String, _ arguments: [String: Any]) -> [String: Any] {
        guard let t = Self.tools.first(where: { $0.name == name }) else { return errorResult("There's no tool called \(name).") }
        if let missing = t.required.first(where: { arguments[$0] == nil || arguments[$0] is NSNull }) { return errorResult("\(name) needs “\(missing)”.") }
        do { return try t.run(self, arguments) } catch { return errorResult(error.localizedDescription) }
    }

    // MARK: Helpers

    static func text(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    static func number(_ d: String) -> [String: Any] { ["type": "number", "description": d] }
    static func flag(_ d: String) -> [String: Any] { ["type": "boolean", "description": d] }
    static func address(_ d: String) -> [String: Any] { ["type": ["string", "integer"], "description": d + " A number, hex, a symbol or an expression."] }
    static func choice(_ d: String, _ c: [String]) -> [String: Any] { ["type": "string", "enum": c, "description": d] }
    static let keyNames: [String: Any] = ["type": "array", "items": ["type": "string", "enum": Keys.named.map(\.name)], "description": "Keys to hold, together"]

    static func hex(_ v: Any?) -> String { String(format: "$%04X", UInt32(truncatingIfNeeded: (v as? NSNumber)?.int64Value ?? 0)) }
    static func byte(_ v: Any?) -> String { String(format: "$%02X", UInt32(truncatingIfNeeded: (v as? NSNumber)?.int64Value ?? 0)) }

    /// JSON, with addresses as people write them.
    static func pretty(_ v: Any) -> [String: Any] {
        let keys: Set = ["address", "pc", "function", "target", "load", "entry"], video: Set = ["text", "graphics", "reading"]
        // (A file's “text” is whether it is some, and the video's is where its page is.)
        func tidy(_ v: Any, _ key: String?, _ parent: String? = nil) -> Any {
            if let d = v as? [String: Any] { return Dictionary(uniqueKeysWithValues: d.map { ($0.key, tidy($0.value, $0.key, key)) }) }
            if let a = v as? [Any] { return a.map { tidy($0, key == "addresses" ? "address" : nil) } }
            if let key, keys.contains(key) || parent == "video" && video.contains(key), let n = v as? NSNumber { return hex(n) }
            return v
        }
        let t = tidy(v, nil)
        guard JSONSerialization.isValidJSONObject(t), let d = try? JSONSerialization.data(withJSONObject: t, options: [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted]) else {
            return textResult(t is NSNull ? "Done." : "\(t)")
        }
        return textResult(String(decoding: d, as: UTF8.self))
    }

    func command(_ name: String, _ a: Args = [:]) throws -> Any { try machine.use { try $0.command(name, a) } }

    /// Where it is now, in a line or two.
    func place(_ why: [String: Any]?) throws -> [String: Any] {
        let s = try machine.use { s -> String in
            let st = s.object("status")
            let d = s.list("disassemble", ["count": 1]).first ?? [:]
            let place = (st["place"] as? String).map { " (\($0))" } ?? ""
            return "\(Self.hex(st["pc"]))\(place): \(d["text"] as? String ?? "")\nframe \(st["frame"] ?? 0), \(String(format: "%.3f", st["seconds"] as? Double ?? 0)) s"
        }
        let head = (why?["text"] as? String).map { $0 + "\n" } ?? ""
        return textResult(head + s)
    }

    func run(_ seconds: Double, keys: [String]? = nil) throws -> [String: Any]? {
        let input = try keys.map { l in Keys(try l.map { n in
            guard let k = Keys.code(n) else { throw A2Error("“\(n)” isn’t a key. They’re: \(Keys.named.map(\.name).joined(separator: ", ")).") }
            return k
        }) }
        return try machine.advance(seconds: min(max(seconds, 0), 600), input: input)
    }

    /// Sets a step going, and waits for it.
    func step(_ a: Args) throws -> [String: Any] {
        _ = try command("step", a)
        let why = try machine.advance(seconds: a["timeout"] as? Double ?? 10, input: nil)
        if why == nil {
            _ = try command("cancel_step")
            return try place(["text": "It hasn’t got there yet, and has been left where it is."])
        }
        return try place(why)
    }

    static func passes(_ name: String, _ about: String, _ properties: [String: [String: Any]] = [:], required: [String] = [], command: String? = nil) -> Tool {
        Tool(name: name, about: about, properties: properties, required: required) { t, a in pretty(try t.command(command ?? name, a)) }
    }

    // MARK: The tools

    static let tools: [Tool] = [
        passes("status", "What the Apple II's doing: where the program is, time, screen mode, model, discs, and which line of BASIC is running."),
        Tool(name: "open", about: "Load and start a file: a disc (woz, dsk, do, po, nib, 2mg), hard disc (hdv, or a big po or 2mg), BASIC (bas, as text or tokens), 6502 source (asm, assembled with its symbols), program (bin, or AppleSingle) or save state, or a zip of one. A disc is started as if the Apple II had been switched on with it in, which takes a while: run on, then read_screen.",
             properties: ["path": text("The file"), "start": flag("Restart the Apple II and start it (the default); false only puts a disc in"), "drive": number("For a disc: 1 or 2, and for a hard disc 3 or 4"), "member": text("For a zip: which file in it"),
                          "address": address("For a program that doesn't say: where it goes."), "protected": flag("For a disc: that it can't be written to"), "stopAtStart": flag("For source: stop at its first instruction")], required: ["path"]) { t, a in
            pretty(try t.machine.open(a["path"] as? String ?? "", a))
        },
        Tool(name: "power_cycle", about: "Switch the Apple II off and on again, which starts whatever disc is in it. With no disc it waits for one, as a real one does: use basic to go straight to BASIC's ] prompt.",
             properties: ["basic": flag("Don't start a disc: go to BASIC")]) { t, a in
            _ = try t.command("power_cycle", a); return textResult("Switched off and on again.")
        },
        passes("reset", "Press CONTROL and RESET. It usually stops a program and goes back to BASIC, keeping what's in memory. (CONTROL and C, with press_keys, is gentler, and stops a BASIC program.)"),
        Tool(name: "run", about: "Let the Apple II run for some emulated seconds. Says so if a breakpoint stops it first.",
             properties: ["seconds": number("How long (1)")]) { t, a in
            try t.place(try t.run(a["seconds"] as? Double ?? 1))
        },
        Tool(name: "type_text", about: "Type at the keyboard, then run on until it's all been typed and for a moment after, and give the screen's text. End a line with \\n for RETURN. A II+ has only capitals, and gets those.",
             properties: ["text": text("What to type"), "after": number("Emulated seconds to run on afterwards (0.5)")], required: ["text"]) { t, a in
            _ = try t.command("type", ["text": a["text"] as? String ?? ""])
            for _ in 0..<600 {
                if let why = try t.run(0.1) { return try t.place(why) }
                if try t.machine.use({ !$0.lights.contains(.typing) }) { break }
            }
            if let why = try t.run(a["after"] as? Double ?? 0.5) { return try t.place(why) }
            return textResult(try t.machine.use { $0.screenText.trimmingCharacters(in: .newlines) })
        },
        Tool(name: "press_keys", about: "Hold keys (or the joystick: joy up, joy fire…) for a time, let go, then run on for a moment. For games.",
             properties: ["keys": keyNames, "seconds": number("How long to hold them (0.1)"), "after": number("How long to run on afterwards (0.1)")], required: ["keys"]) { t, a in
            let why = try t.run(a["seconds"] as? Double ?? 0.1, keys: a["keys"] as? [String] ?? [])
            return try t.place(try why ?? t.run(a["after"] as? Double ?? 0.1))
        },
        Tool(name: "play", about: "A sequence of keys in one go, for menus and games.",
             properties: ["steps": ["type": "array", "items": ["type": "object", "properties": ["keys": keyNames, "seconds": number("How long (0.1)")]] as [String: Any],
                                    "description": "In order; no keys is a wait"]], required: ["steps"]) { t, a in
            for s in a["steps"] as? [[String: Any]] ?? [] {
                if let why = try t.run(s["seconds"] as? Double ?? 0.1, keys: s["keys"] as? [String] ?? []) { return try t.place(why) }
            }
            return try t.place(try t.run(0.1))
        },
        Tool(name: "read_screen", about: "The text on the screen, 40 or 80 columns of it, whichever's showing. In a graphics mode, it's what's in the text page behind the picture.") { t, _ in textResult(try t.machine.use { $0.screenText.trimmingCharacters(in: .newlines) }) },
        Tool(name: "screenshot", about: "The picture on the monitor now.") { t, _ in
            let p = try t.machine.use { $0.picture() }
            guard let png = p.monitor?.png else { return errorResult("There’s no picture.") }
            return imageResult(png, "Frame \(p.number)")
        },
        Tool(name: "basic_listing", about: "The BASIC program in memory, as text, and the line it's running.") { t, _ in
            let r = try t.command("listing") as? [String: Any] ?? [:], now = r["current"] as? Int ?? 0
            let l = (r["lines"] as? [[String: Any]] ?? []).map { "\($0["number"] as? Int == now && now > 0 ? "→" : "")\($0["number"] ?? "") \($0["text"] ?? "")" }
            return textResult(l.isEmpty ? "There’s no program." : l.joined(separator: "\n"))
        },
        passes("set_listing", "Make some text the Apple II's BASIC program, all at once, and run it if asked.", ["text": text("Numbered lines of Applesoft BASIC"), "run": flag("Restart the Apple II and RUN it"), "restart": flag("Restart the Apple II, but don't RUN it")], required: ["text"]),
        passes("basic_variables", "The BASIC program's variables and arrays.", command: "variables"),
        Tool(name: "disc", about: "What's on a disc, or do something with it: copy files out or in, or start a blank one. (DOS 3.3 and ProDOS discs' files can be read and written, but neither system comes with MacApple2.)",
             properties: ["drive": number("1 or 2, or for the hard discs 3 or 4"), "do": choice("What to do", ["eject", "blank", "protect", "save", "add", "extract", "delete"]), "file": text("The file's name on the disc"), "path": text("For save: a file of the disc's own sort, such as a DSK"), "name": text("For blank: a ProDOS disc's name"), "format": choice("For blank: what sort", ["dsk", "po", "nib", "woz", "2mg", "hdv"]),
                "system": choice("For blank: what it's laid out for", ["dos", "prodos", "none"]), "size": number("For a blank hard disc: K"), "on": flag("For protect: on or off"),
                "from": text("For add: the file on the computer"), "to": text("For extract: where on the computer; without it, the contents are given"), "text": flag("For extract: BASIC, or a text file, as text"), "kind": text("For add: what sort of file, as the disc's own catalogue has it, such as B or BIN (a .bas text file becomes a program)"), "load": number("For add: where a binary file loads")]) { t, a in
            if ["eject", "blank"].contains(a["do"] as? String), case let d = a["drive"] as? Int ?? 1, (1...4).contains(d) { try t.machine.discGoing(d - 1) }
            return pretty(try t.command("disc", a))
        },
        passes("printer_output", "What the Apple II has printed (PR#1 sends what follows to it, and PR#0 stops).", ["since": number("Only after this many bytes")], command: "printer"),
        passes("machine", "Which Apple II it is, what's in each of its slots, and whose ROMs it has."),
        passes("set_machine", "Change the hardware, which restarts the Apple II.",
               ["model": choice("Which: the ii needs the user's own ROM", ["ii", "ii+", "iie", "enhanced"]), "standard": choice("Its picture: 60 frames a second or 50", ["NTSC", "PAL"]), "mockingboard": flag("A Mockingboard, in slot 4"), "mouse": flag("A mouse card, in slot 2"), "printer": flag("A printer, in slot 1"), "clock": flag("A clock, in slot 5"),
                "roms": ["type": "array", "items": ["type": "string"], "description": "The user's own ROM files to use, instead of the free ones. Empty for the free ones again"]]),
        passes("keep", "Take an instant snapshot of the whole Apple II, under a name.", ["name": text("What to call it")]),
        Tool(name: "restore", about: "Go back to a kept snapshot, exactly.", properties: ["name": text("Which")]) { t, a in
            _ = try t.command("restore", a); return try t.place(["text": "Restored."])
        },
        passes("snapshots", "The snapshots that have been kept."),
        Tool(name: "save_state", about: "Save the Apple II to a file: its memory and everything in it, but not its discs.", properties: ["path": text("Where")], required: ["path"]) { t, a in
            try t.machine.use { $0.saveState() }.write(to: URL(fileURLWithPath: a["path"] as? String ?? ""))
            return textResult("Saved.")
        },
        Tool(name: "load_state", about: "Load a saved Apple II from a file. Put its discs in first.", properties: ["path": text("Which")], required: ["path"]) { t, a in
            let d = try Data(contentsOf: URL(fileURLWithPath: a["path"] as? String ?? ""))
            try t.machine.use { try $0.loadState(d) }
            return try t.place(["text": "Loaded."])
        },
        passes("options", "How the Apple II behaves.", ["discSound": flag("Hear the drives"), "monitor": choice("What it's plugged into", ["colour", "rgb", "white", "green", "amber"]), "mutedChannels": number("A mask of voices to silence: bit 0 is the speaker, then the Mockingboard's six")]),
        Tool(name: "pause", about: "Hold the Apple II still (in the app).") { t, _ in try t.machine.setRunning(false); return try t.place(["text": "Paused."]) },
        Tool(name: "continue", about: "Carry on after a breakpoint. In the app it then runs by itself; without a window, for up to `seconds`.",
             properties: ["seconds": number("How long to wait for the next breakpoint (5)")]) { t, a in
            let why = try t.machine.advance(seconds: a["seconds"] as? Double ?? 5, input: nil)
            if why == nil { try? t.machine.setRunning(true) }
            return try t.place(why ?? ["text": "Still running: nothing stopped it."])
        },
        Tool(name: "step", about: "Step the CPU: into (one instruction, or `count`), over calls, out of the subroutine, by source line, to the next frame, line of the picture or interrupt, or by a statement of BASIC.",
             properties: ["kind": choice("What to step", ["into", "over", "out", "line", "line_over", "frame", "scanline", "interrupt", "basic"]),
                          "count": number("How many (1)"), "line": number("The scanline to stop at")]) { t, a in try t.step(a) },
        Tool(name: "run_to", about: "Run until the program reaches an address.",
             properties: ["address": address("Where to stop."), "timeout": number("Emulated seconds to wait (10)")], required: ["address"]) { t, a in
            var a = a; a["kind"] = "to"; return try t.step(a)
        },
        Tool(name: "step_back", about: "Undo instructions: the Apple II goes back in time.", properties: ["count": number("How many (1)")]) { t, a in
            _ = try t.command("back", a); return try t.place(nil)
        },
        Tool(name: "reverse_continue", about: "Run backwards to the last time a breakpoint or watchpoint would have stopped it: who wrote this value?") { t, _ in
            let r = try t.command("reverse_continue") as? [String: Any]
            return try t.place(r?["reason"] as? [String: Any])
        },
        Tool(name: "rewind", about: "Go back some seconds (up to about a minute).", properties: ["seconds": number("How far (1)")]) { t, a in
            _ = try t.command("rewind", a); return try t.place(nil)
        },
        Tool(name: "registers", about: "The processor's registers.") { t, _ in
            let r = try t.command("registers") as? [String: Any] ?? [:]
            return textResult("pc=\(hex(r["pc"])) " + ["a", "x", "y", "sp"].map { "\($0)=\(byte(r[$0]))" }.joined(separator: " ") + "\nflags=\(r["flags"] ?? "") chip=\(r["chip"] ?? "")\((r["jammed"] as? Bool ?? false) ? " jammed" : "")")
        },
        passes("set_register", "Change a register.", ["name": text("Such as a, x, sp or pc"), "value": address("Its new value.")], required: ["name", "value"]),
        Tool(name: "read_memory", about: "Memory, as hex and text.", properties: ["address": address("Where."), "length": number("How many bytes (128)")], required: ["address"]) { t, a in
            var a = a; a["length"] = min((a["length"] as? NSNumber)?.intValue ?? 128, 16384)
            let r = try t.command("peek", a) as? [String: Any] ?? [:]
            let at = UInt32(truncatingIfNeeded: (r["address"] as? NSNumber)?.int64Value ?? 0)
            let b = Array((r["hex"] as? String ?? "").utf8)
            let bytes = stride(from: 0, to: b.count, by: 2).compactMap { UInt8(String(decoding: b[$0..<$0 + 2], as: UTF8.self), radix: 16) }
            return textResult(stride(from: 0, to: bytes.count, by: 16).map { i in
                let row = bytes[i..<min(i + 16, bytes.count)]
                let h = row.map { String(format: "%02X", $0) }.joined(separator: " ").padding(toLength: 47, withPad: " ", startingAt: 0)
                return String(format: "%04X  ", at &+ UInt32(i)) + h + "  " + String(row.map { (32..<127).contains($0) ? Character(UnicodeScalar($0)) : "." })
            }.joined(separator: "\n"))
        },
        passes("write_memory", "Change memory: hex bytes, text, or a value of 1 or 2 bytes.",
               ["address": address("Where."), "hex": text("Bytes, such as \"0A 00\""), "text": text("Text, in ASCII"), "value": address("A number."), "size": number("Its size: 1 or 2 bytes")],
               required: ["address"], command: "poke"),
        passes("search_memory", "Find bytes, text or a value in RAM. Give an earlier search's addresses as `within` to narrow it down as the value changes.",
               ["hex": text("Bytes"), "text": text("Text"), "value": address("A number."), "size": number("1 or 2 bytes"),
                "within": ["type": "array", "items": ["type": "integer"], "description": "Addresses to look at again"], "max": number("How many to list (100)")], command: "search"),
        Tool(name: "disassemble", about: "The code at an address (or where the program is).",
             properties: ["address": address("Where (PC)."), "count": number("Instructions (24)"), "before": number("Instructions before it to show too")]) { t, a in
            var a = a; if a["count"] == nil { a["count"] = 24 }
            let l = try t.command("disassemble", a) as? [[String: Any]] ?? []
            return textResult(l.map { d in
                let head = (d["symbol"] as? String).map { "\($0):\n" } ?? ""
                let mark = d["current"] as? Bool == true ? "→" : d["breakpoint"] != nil ? "●" : " "
                let note = (d["note"] as? String).map { "   ; \($0)" } ?? ""
                return "\(head)\(mark) \(hex(d["address"]).dropFirst())  \((d["hex"] as? String ?? "").padding(toLength: 8, withPad: " ", startingAt: 0))  \(d["text"] ?? "")\(note)"
            }.joined(separator: "\n"))
        },
        passes("assemble", "Assemble 6502 code at an address, and with write put it in memory. (For whole programs, use open with an .asm file.)",
               ["address": address("Where it goes."), "source": text("One instruction, label or directive to a line"), "write": flag("Put it in memory")], required: ["address", "source"]),
        passes("add_breakpoint", "Stop when code runs (execute), memory is read or written (read, write, access), there's an interrupt, the program crashes, the beam gets to a line of the picture (scanline), or BASIC gets to a line.",
               ["kind": choice("What sort (execute)", ["execute", "read", "write", "access", "interrupt", "crash", "scanline", "basic"]),
                "address": address("Where."), "length": number("Bytes to watch (1)"), "source": choice("For interrupt: which", ["any", "irq", "nmi"]),
                "file": text("Or a source file…"), "line": number("…and line; or for basic and scanline, the line's number"),
                "condition": text("Only when this is true, such as a == 5 && [$FB + x] > 100"), "log": text("Don't stop: log this, with {expressions}"),
                "ignore": number("Let it pass this many times first")]),
        passes("breakpoints", "The breakpoints, and how often each has been met."),
        passes("update_breakpoint", "Change a breakpoint.", ["id": number("Which"), "enabled": flag("On or off"), "condition": text("A condition"), "log": text("Text to log"), "ignore": number("Times to ignore")], required: ["id"]),
        passes("delete_breakpoint", "Delete a breakpoint, or all of them.", ["id": number("Which"), "all": flag("All of them")]),
        passes("call_stack", "Who called whom to get here."),
        passes("evaluate", "Work out an expression: registers, symbols, [a byte], w[a word], and C's operators.", ["expression": text("Such as w[$FB] + y")], required: ["expression"]),
        passes("hardware", "The hardware's state: what the video's showing and from where, the soft switches, which memory's switched in, the speaker, the Mockingboard, mouse, keyboard, paddles and drives."),
        passes("trace", "Record every instruction. Turn it on, run, then read the last of them with the values they made.", ["on": flag("Start or stop"), "count": number("How many to list (100)")]),
        passes("profile", "Find where the time goes, by function. Turn it on, run, then read it.", ["on": flag("Start or stop"), "clear": flag("Start again from nothing"), "max": number("How many functions (40)")]),
        passes("debug_log", "What log points have written.", ["since": number("Only lines after this number")], command: "log"),
        passes("load_symbols", "Names for addresses, from Merlin, ACME, 64tass or ca65, or lines of \"name = address\".",
               ["path": text("The file"), "replace": flag("Forget the others")], required: ["path"]),
        passes("find_symbols", "Look symbols up by name.", ["text": text("Part of the name"), "max": number("How many (100)")]),
        passes("add_symbol", "Name an address.", ["name": text("Its name"), "address": address("Where.")], required: ["name", "address"]),
    ]
}
