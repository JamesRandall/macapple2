import A2Kit
import Foundation
import Testing
@testable import A2Agent

/// At BASIC's prompt, as macapple2-mcp starts. (With no disc, it'd wait for one.)
private func tools() -> A2Tools {
    let machine = HeadlessMachine()
    _ = try! machine.use { try $0.command("power_cycle", ["basic": true]) }
    return A2Tools(machine: machine)
}
private func text(_ r: [String: Any]) -> String {
    (r["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
}

@Test func everyToolHasAGoodSchema() {
    let l = tools().toolList
    #expect(Set(l.map { $0["name"] as! String }).count == l.count)
    #expect(JSONSerialization.isValidJSONObject(l))
    for t in l {
        let s = t["inputSchema"] as! [String: Any], p = s["properties"] as! [String: Any]
        for r in s["required"] as! [String] { #expect(p[r] != nil, "\(t["name"]!) requires \(r)") }
    }
}

@Test func debugsAProgram() {
    let t = tools()
    #expect(text(t.call("run", ["seconds": 2])).contains("frame"))
    let code = "main: ldx #0\nloop: inx\n jmp loop"
    #expect(t.call("assemble", ["address": "$6000", "source": code, "write": true])["isError"] == nil)
    _ = t.call("add_symbol", ["name": "loop", "address": 0x6002])
    _ = t.call("set_register", ["name": "pc", "value": "$6000"])
    _ = t.call("add_breakpoint", ["address": "loop", "condition": "x == 9"])
    #expect(text(t.call("continue", [:])).contains("Reached loop"))
    #expect(text(t.call("evaluate", ["expression": "x"])).contains("\"value\" : 9"))
    #expect(text(t.call("disassemble", ["count": 1])).contains("→ 6002"))
    #expect(t.call("step_back", ["count": 2])["isError"] == nil)
    #expect(text(t.call("evaluate", ["expression": "x"])).contains("\"value\" : 8"))
    let shot = (t.call("screenshot", [:])["content"] as! [[String: Any]])[0]
    #expect(Data(base64Encoded: shot["data"] as! String)!.starts(with: [0x89, 0x50, 0x4E, 0x47]))
}

@Test func typesAndWritesBASIC() {
    let t = tools()
    _ = t.call("run", ["seconds": 3])
    #expect(text(t.call("type_text", ["text": "PRINT 6*7\n"])).contains("\n42"))
    #expect(t.call("set_listing", ["text": "10 sc = 99\n20 print \"over\": goto 20", "run": true])["isError"] == nil)
    _ = t.call("run", ["seconds": 1])
    #expect(text(t.call("read_screen", [:])).contains("over"))
    #expect(text(t.call("basic_listing", [:])).contains("PRINT \"over\": GOTO 20"))
    #expect(text(t.call("basic_variables", [:])).contains("\"SC\""))
    #expect(t.call("press_keys", ["keys": ["control", "c"]])["isError"] == nil)
}

@Test func mistakesAreExplained() {
    let t = tools()
    for (n, a) in [("nope", [:]), ("press_keys", ["keys": ["triangle"]]), ("open", [:]), ("open", ["path": "/nowhere.dsk"]), ("evaluate", ["expression": "1 +"])] as [(String, [String: Any])] {
        let r = t.call(n, a)
        #expect(r["isError"] as? Bool == true && !text(r).isEmpty, "\(n)")
    }
}

@Test func discsAreMadeAndRead() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let words = folder.appendingPathComponent("words.txt")
    try "SHINY THINGS\n".write(to: words, atomically: true, encoding: .utf8)
    for (name, drive) in [("one.dsk", 1), ("two.po", 2), ("three.hdv", 3)] {
        let disc = folder.appendingPathComponent(name), t = tools()
        try A2.command("new_disc", ["path": disc.path, "name": "TEST"])
        #expect(t.call("open", ["path": disc.path, "drive": drive, "start": false])["isError"] == nil)
        #expect(t.call("disc", ["drive": drive, "do": "add", "from": words.path, "file": "WORDS"])["isError"] == nil)
        let list = text(t.call("disc", ["drive": drive]))
        #expect(list.contains("\"WORDS\"") && list.contains("\"text\" : true"), "\(name): \(list)")
        #expect(text(t.call("disc", ["drive": drive, "do": "extract", "file": "WORDS", "text": true])).contains("SHINY THINGS"))
        #expect(t.call("disc", ["drive": drive, "do": "delete", "file": "WORDS"])["isError"] == nil)
        #expect(!text(t.call("disc", ["drive": drive])).contains("\"WORDS\""))
    }
}
