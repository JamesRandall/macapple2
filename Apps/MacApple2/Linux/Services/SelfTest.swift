import A2Kit
import CGtk
import Foundation

/// With MACAPPLE2_SELFTEST set to a folder, the app goes through its own
/// windows with the programs that come with it, saves a picture of each
/// there, writes results.txt, and quits. Its settings and files are its own.
@MainActor
enum SelfTest {
    private static var lines: [String] = []
    private static var folder: URL { AppSettings.selfTestFolder! }

    private static func check(_ what: String, _ ok: Bool, _ detail: String = "") {
        lines.append("\(ok ? "pass" : "FAIL")  \(what)\(detail.isEmpty ? "" : "  (\(detail))")")
        try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("results.txt"), atomically: true, encoding: .utf8)
    }
    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private static func until(_ s: Double, _ f: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(s)
        while Date() < end { if f() { return true }; await wait(0.05) }
        return f()
    }
    private static func screen() -> String { (try? Machine.shared.host?.ask { $0.screenText }) ?? "" }

    /// It's waiting to be told something.
    private static func atPrompt() -> Bool { screen().trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("]") }
    private static func files(_ u: URL) -> [String] { (((try? A2.command("look", ["path": u.path])) as? JSON)?["files"] as? [JSON] ?? []).compactMap { $0["name"] as? String } }

    private static func shoot(_ id: Windows.ID, as name: String? = nil) async {
        guard let w = Windows.existing(id) else { return check("window \(id.rawValue)", false) }
        await shoot(w, as: name ?? id.rawValue)
    }
    private static func shoot(_ w: Widget, as name: String) async {
        let u = folder.appendingPathComponent("\(name).png")
        await Capture.writeAfterPaint(w, to: u.path)
        let size = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0
        check("window \(name)", size > 2000, "\(w.width)x\(w.height), \(size) bytes")
    }

    static func start() {
        // (Its windows may well be behind somebody's.)
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Testing")
        Task {
            await run()
            Updates.test { check($0, $1) }
            ProcessInfo.processInfo.endActivity(activity)
            check("finished", true)
            Application.shared.quit()
        }
    }

    /// A key in a window, as from the keyboard: the window's own shortcut for it, whatever that does.
    private static func press(_ key: String, in id: Windows.ID) {
        guard let w = Windows.existing(id) else { return check("there's a window for the key", false, id.rawValue) }
        let all = gtk_widget_observe_controllers(w.widget)!, want = String(gBorrowed: gtk_shortcut_trigger_to_string(gtk_shortcut_trigger_parse_string(key)))
        defer { g_object_unref(gpointer(all)) }
        for i in 0..<g_list_model_get_n_items(all) {
            guard let c = g_list_model_get_item(all, i) else { continue }
            defer { g_object_unref(c) }
            guard g_type_check_instance_is_a(c.assumingMemoryBound(to: GTypeInstance.self), gtk_shortcut_controller_get_type()) != 0 else { continue }
            let list = OpaquePointer(c)
            for j in 0..<g_list_model_get_n_items(list) {
                guard let s = g_list_model_get_item(list, j) else { continue }
                defer { g_object_unref(s) }
                guard let t = gtk_shortcut_get_trigger(OpaquePointer(s)), String(gBorrowed: gtk_shortcut_trigger_to_string(t)) == want else { continue }
                check("\(key) does something", gtk_shortcut_action_activate(gtk_shortcut_get_action(OpaquePointer(s)), GtkShortcutActionFlags(rawValue: 1), w.widget, nil) != 0)
                return
            }
        }
        check("\(key) is a shortcut", false)
    }

    /// The first three are the Apple keys and the third button, and the rest do nothing: none is a menu's.
    private static func functionKeysWork() async {
        Windows.open(.console)
        await wait(0.5)
        var wrong: [String] = []
        for i in 0..<8 {
            // (By way of what the window's screen does with one.)
            let hardware = 67 + UInt32(i)
            _ = InputCenter.shared.press(value: UInt32(GDK_KEY_F1) + UInt32(i), hardware: hardware, state: GdkModifierType(rawValue: 0))
            let want = i < 3 ? Keys([Keys.code(["open apple", "closed apple", "button 2"][i])!]) : Keys()
            if InputCenter.shared.pressed != want { wrong.append("F\(i + 1)") }
            InputCenter.shared.release(hardware: hardware)
        }
        check("F1 to F3 are the Apple II's", wrong.isEmpty && Machine.shared.stopReason == nil, "wrong \(wrong)")
        let taken = Commands.all.filter { $0.keys.contains { $0 != "F11" && !$0.contains("<Alt>") } }.map(\.id)
        check("no menu takes a key without Alt", taken.isEmpty, "\(taken)")
    }

    /// What's in the window now.
    private static func shown() -> [UInt32]? { Machine.shared.renderer?.image(width: 521, height: 432)?.pixels }
    /// (A picture can be asked for even when the window's stopped drawing them.)
    private static func isDrawing() async -> (ok: Bool, detail: String) {
        guard let r = Machine.shared.renderer else { return (false, "no screen") }
        let n = r.draws
        await wait(1)
        return (r === Machine.shared.renderer && r.draws - n > 20, "\(r.draws - n) a second")
    }
    /// Closing the window and starting something else: it's the new machine that's to be seen.
    private static func reopens(_ u: URL) async {
        let m = Machine.shared
        for turn in 1...3 {
            m.open(u)
            await wait(4)
            let a = shown()
            m.reset(); await wait(0.6)
            m.type("HOME\n"); await wait(0.5)
            let d = await isDrawing()
            check("the window's drawn, opening \(turn)", d.ok, d.detail)
            check("with what's running, opening \(turn)", a != nil && shown() != a)
            Windows.dismiss(.console)
            check("closing the window switches off", await until(3) { !m.isOn })
            await wait(0.5)
        }
        let states = (try? FileManager.default.subpathsOfDirectory(atPath: AppSettings.folder("States").path)) ?? []
        check("nothing's saved unasked", !states.contains { $0.contains("Resume") }, "\(states)")
    }

    private static func run() async {
        await wait(1.5)
        let m = Machine.shared
        check("opens", Windows.existing(.welcome)?.isVisible == true)
        await shoot(.welcome)

        // BASIC, typed as a person would.
        Windows.open(.console)
        check("switched on", await until(3) { m.isOn })
        guard let h = m.host else { return }
        check("gets to BASIC", await until(8) { atPrompt() })
        check("at the right speed", await until(3) { abs(h.published.speed - 1) < 0.05 }, "\(h.published.speed)")
        let keys = InputCenter.shared
        for c in "?\"Hi*\"" { _ = keys.keyDown(200, characters: String(c), plain: String(c)); await wait(0.07); keys.keyUp(200); await wait(0.07) }
        _ = keys.keyDown(36, characters: "\r", plain: "\r"); await wait(0.07); keys.keyUp(36)
        check("the keyboard types", await until(2) { screen().components(separatedBy: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "Hi*" } }, screen().suffix(60).description)
        AppSettings.shared.keyboardJoystick = true
        _ = keys.keyDown(126, characters: nil, plain: nil)
        check("the keyboard's joystick", keys.pressed == Keys([Keys.code("joy up")!]))
        keys.releaseKeys()
        AppSettings.shared.keyboardJoystick = false

        m.type("10 FOR I = 1 TO 9: PRINT \"MACAPPLE2 \";: NEXT\n20 PR#1: PRINT \"PRINTED BY AN APPLE II\": PR#0\n30 A$ = \"DONE\":N = 42: PRINT A$;N\nRUN\n")
        check("types and runs a program", await until(8) { screen().contains("DONE42") }, screen().suffix(80).description)
        check("prints", await until(2) { PrintCentre.shared.pages.text(page: 0).contains("PRINTED BY AN APPLE II") }, PrintCentre.shared.pages.text(page: 0))
        for w in [Windows.ID.basic, .printer] { Windows.open(w); await wait(1.2); await shoot(w) }

        await functionKeysWork()

        // A disc of its own, with a file put on it while it's in the drive, as an agent would.
        let program = folder.appendingPathComponent("hello.bas")
        try? "10 PRINT \"FROM A DISC\"\n".write(to: program, atomically: true, encoding: .utf8)
        var discs: [URL] = []
        for (drive, name, format) in [(0, "My Disc.dsk", "DOS"), (1, "My Other Disc.po", "ProDOS"), (2, "My Hard Disc.hdv", "ProDOS")] {
            let u = folder.appendingPathComponent(name)
            discs.append(u)
            do {
                try A2.command("new_disc", ["path": u.path, "name": "MINE", "now": Int(Machine.wallClock)])
                m.insert(u, drive: drive)
                _ = try h.ask { try $0.command("disc", ["drive": drive + 1, "do": "add", "from": program.path, "file": "HELLO"]) }
            } catch { check("a new \(format) disc in \(Machine.driveNames[drive].lowercased())", false, error.localizedDescription) }
            check("what's written to \(name) is saved to its file", await until(5) { files(u).contains("HELLO") }, "\(files(u)) \(m.error ?? "")")
        }
        Windows.open(.disc); await wait(1)
        // More on it, dropped on the window, and run from there with no system on the disc: straight into memory.
        let binary = folder.appendingPathComponent("STORE#060300")
        // (lda #$2A, sta $06, rts.)
        try? Data([0xA9, 0x2A, 0x85, 0x06, 0x60]).write(to: binary)
        check("files can be dropped on a disc", DiscWindow.drop([binary]) && files(discs[0]).count == 1)
        check("and go in its file", await until(5) { files(discs[0]).contains("STORE") }, "\(files(discs[0]))")
        await wait(0.5)
        await shoot(.disc)
        _ = DiscWindow.run("STORE")
        check("runs machine code from the disc window", await until(8) { (try? h.ask { $0.peek(0x10006, 1).first == 0x2A && $0.peek(0x10300, 1).first == 0xA9 }) == true }, m.told.last ?? "")
        _ = DiscWindow.run("HELLO")
        check("runs BASIC from the disc window", await until(8) { screen().contains("FROM A DISC") }, m.told.last ?? "")

        // A state has what was in the drives, and gives it back.
        m.quickSave(3)
        m.ejectDisc(0)
        check("ejects", m.discs[0] == nil)
        m.quickLoad(3); await wait(0.3)
        let kept: Any? = try? h.ask { s -> Any in try s.command("disc", ["drive": 1, "do": "extract", "file": "HELLO", "text": true, "to": folder.appendingPathComponent("back.bas").path]) }
        check("a state has its discs", kept != nil && m.discs[0] != nil && (try? String(contentsOf: folder.appendingPathComponent("back.bas"), encoding: .utf8))?.contains("FROM A DISC") == true, m.error ?? "")
        for d in 0..<3 { m.ejectDisc(d) }
        var expected = 0
        for (d, hard) in [(discs[0], false), (discs[2], true)] {
            // (With no ROM on its card, it says so. There's no system on either to start.)
            let before = m.told.count, why = ROMs.shared.whyNoStart(hard: hard)
            m.open(d)
            check("opening \(d.lastPathComponent) says if it can't start", Array(m.told.dropFirst(before)) == (why.map { [$0] } ?? []), m.told.last ?? "")
            expected += why == nil ? 0 : 1
            await wait(0.8)
            // (Over whichever window's in front.)
            for w in Windows.ID.allCases.compactMap(Windows.existing) {
                guard let d = adw_application_window_get_visible_dialog(cast(w.widget)) else { continue }
                if !hard { await shoot(w, as: "cannot-start") }
                adw_dialog_force_close(d)
                await wait(0.4)
            }
            m.ejectDisc(hard ? 2 : 0)
        }
        m.open(program)
        check("runs a program from a file", await until(8) { screen().contains("FROM A DISC") }, m.error ?? "")
        check("the library has it", GameLibrary.shared.games.contains { $0.path == program.path })

        // Every model that needs no ROM of the user's.
        let settings = AppSettings.shared
        for model in Model.allCases where model != .original {
            settings.model = model
            m.hardwareChanged()
            check("the \(model.name) gets to BASIC", await until(8) { atPrompt() }, screen().trimmingCharacters(in: .whitespacesAndNewlines))
            await shoot(.console, as: "model-\(model.rawValue)")
        }

        // A program from the shelf.
        guard let demo = Included.all.first(where: { $0.file.hasSuffix(".asm") })?.url else { return check("included programs", false) }
        for p in Included.all { check("included: \(p.title)", p.url.flatMap { try? A2.command("look", ["path": $0.path]) } != nil) }
        m.open(demo)
        await wait(4)
        check("the demo's a picture", Set(h.published.picture.pixels).count > 5, "\(Set(h.published.picture.pixels).count) colours")
        await shoot(.console)
        for k in Monitor.allCases where k != .colour { settings.monitor = k; m.optionsChanged(); await wait(0.3); await shoot(.console, as: "monitor-\(k.rawValue)") }
        settings.monitor = .colour; m.optionsChanged()
        m.toggleSpeed(); await wait(1.5)
        check("full speed is faster", h.published.speed > 5, "\(h.published.speed)")
        m.toggleSpeed()

        m.pause()
        await wait(0.1)
        let at = h.published.now
        await wait(0.3)
        check("pauses", h.published.now == at)
        m.quickSave()
        check("saves a state", FileManager.default.fileExists(atPath: m.quickURL(1).path), m.error ?? "")
        m.resume(); await wait(1); m.pause()
        m.quickLoad()
        await wait(0.2)
        check("loads a state", h.published.now == at, "\(h.published.now) and \(at)")
        // One from much later in time, which must carry on straight away and at the right speed.
        m.toggleSpeed(); m.resume(); await wait(2); m.toggleSpeed(); m.pause(); await wait(0.1)
        m.quickSave(2)
        let later = h.published.now
        m.quickLoad(); await wait(0.2)
        check("goes back to the first", h.published.now == at && later > at + UInt64(5 * h.published.hz), "\(Double(later &- at) / h.published.hz) seconds between them")
        m.resume(); await wait(1)
        m.quickLoad(2); m.resume(); await wait(0.5)
        let (jumped, clock) = (h.published.now, ProcessInfo.processInfo.systemUptime)
        await wait(1.5)
        let pace = Double(h.published.now &- jumped) / h.published.hz / (ProcessInfo.processInfo.systemUptime - clock)
        check("runs at the right speed after a state from later", jumped >= later && abs(pace - 1) < 0.1 && abs(h.published.speed - 1) < 0.1, "\(pace) and \(h.published.speed)")

        m.resume(); await wait(2)
        let before = h.published.now
        m.rewind(1)
        await wait(0.05)
        check("rewinds", h.published.now < before)

        m.toggleRecording()
        await wait(1.5)
        let movie = m.recording
        m.toggleRecording()
        await wait(1.5)
        let size = movie.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int } ?? 0
        check("records a movie", size > 10_000, "\(size) bytes")
        m.screenshot()
        check("no error so far", m.told.count == expected, "\(m.told)")

        m.debug(demo)
        let d = m.debugger
        check("stops at the start of a program", await until(4) { m.paused && d.lines.contains { $0.current } }, m.stopReason ?? "")
        await wait(0.5)
        check("the debugger has code and source", d.lines.count > 10 && d.lines.contains { $0.file != nil }, "\(d.lines.count) lines")
        let pc = d.pc
        Windows.open(.debugger)
        await wait(0.7)
        d.step("into")
        check("steps", await until(2) { m.paused && d.pc != pc }, hex4(d.pc))
        let next = d.pc
        await wait(0.3)
        d.goBack("back")
        check("steps back", await until(2) { d.pc == pc }, "\(hex4(d.pc)) and \(hex4(pc))")
        await wait(0.3)
        // By their keys, which only differ by Shift.
        press("F7", in: .debugger)
        check("F7 steps into", await until(2) { m.paused && d.pc == next }, "\(hex4(d.pc)) and \(hex4(next))")
        await wait(0.3)
        press("<Shift>F7", in: .debugger)
        check("and ⇧F7 back", await until(2) { m.paused && d.pc == pc }, "\(hex4(d.pc)) and \(hex4(pc))")
        await wait(0.3)
        d.run("add_breakpoint", ["kind": "access", "address": "PAGE1", "length": 2])
        m.resume()
        check("stops at a breakpoint", await until(3) { m.paused && d.breakpoints.first?.hits ?? 0 > 0 }, m.stopReason ?? "")
        await wait(0.3)
        await shoot(.debugger)
        for (name, group, n) in [("lower", DebuggerWindow.below, 4), ("side", DebuggerWindow.beside, 4)] {
            for i in 1..<n { group?.selected = i; await wait(0.6); await shoot(.debugger, as: "debugger-\(name)-\(i)") }
            group?.selected = 0
        }
        d.run("delete_breakpoint", ["all": true])
        await wait(0.3)
        check("no debugger errors", d.error == nil, d.error ?? "")
        m.resume()
        for w in [Windows.ID.graphics, .library, .hardware, .roms, .agentSetup, .agentLog, .whatsNew] {
            Windows.open(w)
            await wait(1.2)
            await shoot(w)
        }
        for (i, name) in [(1, "library-included"), (2, "library-classics")] {
            let w = LibraryWindow.make(shelf: i)
            w.present(); await wait(0.8); await shoot(w, as: name); w.close()
        }
        Windows.open(.console)
        await wait(0.5)
        SettingsWindow.show()
        for page in SettingsWindow.names {
            SettingsWindow.pages?.visible = page
            await wait(0.8)
            if let d = SettingsWindow.open { await shoot(d, as: "settings-\(page)") } else { check("window settings", false) }
        }
        SettingsWindow.open?.close()
        m.showingTimeline = true
        await wait(1)
        check("the timeline holds it still", m.paused)
        await shoot(.console, as: "timeline")
        m.showingTimeline = false
        m.resume()
        // What's printed goes to a file, as the print dialog would have it.
        let paper = folder.appendingPathComponent("Print.pdf")
        try? PrintCentre.shared.pdf.write(to: paper)
        check("prints to a PDF", (try? Data(contentsOf: paper))?.prefix(5) == Data("%PDF-".utf8))
        for w in [Windows.ID.debugger, .graphics, .disc, .basic, .printer, .library, .hardware, .roms] { Windows.dismiss(w) }
        m.toggleSpeed(); await wait(0.5); m.toggleSpeed()
        m.switchOff()
        check("switches off", !m.isOn)
        check("and no error since", m.told.count == expected, "\(m.told)")
        await reopens(demo)
    }
}
