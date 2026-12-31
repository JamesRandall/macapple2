import A2Agent
import A2Kit
import Foundation
import Observation
#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers
#endif

/// The Apple II in the window: what the menus, toolbar, library and agents all
/// work.
@MainActor @Observable
final class Machine {
    static let shared = Machine()

    /// Something put in it: a disc, or a hard disc.
    struct Media: Equatable {
        var url: URL
        /// Where changes to it go, if that's not where it came from.
        var file: URL
        @MainActor var title: String { GameLibrary.shared.title(for: url) }
    }

    @ObservationIgnored private(set) var host: EmulatorHost?
    /// How many times it's been switched on.
    private(set) var timesOn = 0
    private(set) var isOn = false
    /// What was last started.
    private(set) var program: URL?
    /// Its two disc drives, then its two hard discs.
    private(set) var discs: [Media?] = [nil, nil, nil, nil]
    nonisolated static let driveNames = ["Drive 1", "Drive 2", "Hard Disc 1", "Hard Disc 2"]
    /// The Apple II has the computer's mouse.
    var mouseCaptured = false
    /// The ROMs it was switched on with, by their files.
    private(set) var fittedROMs: [String] = []
    private(set) var isPAL = false
    private(set) var paused = false
    private(set) var fullSpeed = false
    /// Why the debugger stopped it, while it's stopped.
    private(set) var stopReason: String?
    private(set) var stopNumber = 0
    private(set) var recording: URL?
    @ObservationIgnored private var recorder: VideoRecorder?
    var error: String? { didSet { if let error { told.append(error) } } }
    /// Every error there's been, for the self-test: a window forgets each as it shows it.
    @ObservationIgnored private(set) var told: [String] = []
    /// A passing message over the picture.
    private(set) var notice: String?
    var showingTimeline = false
    private(set) var lights: Lights = []
    private(set) var hurrying = false
    private(set) var speed = 0.0
    /// Goes up when a disc is changed, by anyone.
    private(set) var mediaNumber = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pausedByBackground = false
    @ObservationIgnored let debugger = DebuggerModel()
    #if os(Linux)
    /// The window's, for the self-test.
    @ObservationIgnored weak var renderer: Renderer?
    #endif

    nonisolated static let discTypes = ["woz", "dsk", "do", "po", "nib", "2mg", "img"], hardDiscTypes = ["hdv", "po", "2mg"], programTypes = ["bas", "bin", "sys", "asm", "s", "a65"]
    nonisolated static let stateType = "macapple2state"
    nonisolated static let mediaTypes = discTypes + ["hdv"] + programTypes + ["zip"]
    nonisolated static func canOpen(_ u: URL) -> Bool { (mediaTypes + [stateType]).contains(u.pathExtension.lowercased()) }

    var title: String { program.map { GameLibrary.shared.title(for: $0) } ?? "MacApple2" }

    // MARK: On and off

    /// Switches it on, if it isn't.
    @discardableResult
    func switchOn() -> EmulatorHost? {
        if let host { return host }
        do {
            let s = AppSettings.shared
            let a2 = A2()
            try a2.command("set_machine", s.machine)
            try a2.command("options", s.options)
            try a2.command("set_clock", ["seconds": Self.wallClock])
            // (With no disc in, a real one waits for one for ever.)
            try a2.command("power_cycle", ["basic": true])
            let h = EmulatorHost(a2: a2)
            h.onStop = { r, agent in Task { @MainActor in Machine.shared.stopped(r, byAgent: agent) } }
            h.onDiscSaved = { u, e in Task { @MainActor in if let e { Machine.shared.error = "“\(u.lastPathComponent)” couldn’t be saved: \(e.localizedDescription)" } else { Machine.shared.mediaNumber += 1 } } }
            h.onPrinted = { b in Task { @MainActor in PrintCentre.shared.print(b) } }
            h.setFastLoading(s.fastLoading)
            fittedROMs = ROMs.shared.fitted.map(\.id)
            host = h
            isOn = true
            timesOn += 1
            paused = false
            stopReason = nil
            applyVolume()
            InputCenter.shared.attach(h)
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { Machine.shared.tick() } }
            AppAgent.shared.start()
            return h
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    /// The window's closed. (What it was doing is lost, as on the real thing: states are only saved when asked.)
    func switchOff() {
        guard let h = host else { return }
        if recording != nil { toggleRecording() }
        h.shutDown()
        timer?.invalidate()
        host = nil
        InputCenter.shared.attach(nil)
        (isOn, program, discs, stopReason, notice, lights) = (false, nil, [nil, nil, nil, nil], nil, nil, [])
    }

    func optionsChanged() {
        let o = AppSettings.shared.options
        host?.send { _ = try? $0.command("options", o) }
        host?.setFastLoading(AppSettings.shared.fastLoading)
        InputCenter.shared.update()
    }
    /// Different hardware: it starts again.
    func hardwareChanged() {
        guard let h = host else { return }
        let m = AppSettings.shared.machine
        let basic = !hasDisc
        self.do { _ = try h.ask { try $0.command("set_machine", m); try $0.command("power_cycle", ["basic": basic]) } }
        fittedROMs = ROMs.shared.fitted.map(\.id)
        startedFromDisc()
        resume()
        debugger.changed()
    }
    /// The ROMs that would be in it if it were switched on now aren't the ones that are.
    var wantsNewROMs: Bool { isOn && fittedROMs != ROMs.shared.fitted.map(\.id) }
    func applyVolume() {
        let s = AppSettings.shared
        host?.audio.setVolume(s.muted ? 0 : Float(s.volume))
    }

    private func tick() {
        guard let p = host?.published else { return }
        let l = paused ? [] : p.lights.subtracting([.loading, .discMotor])
        if lights != l { lights = l }
        if hurrying != (p.hurrying && !paused) { hurrying = p.hurrying && !paused }
        let pal = p.hz < 1_018_000
        if isPAL != pal { isPAL = pal }
        let v = paused ? 0 : (p.speed * 20).rounded() / 20
        if speed != v { speed = v }
    }

    private func `do`(_ body: () throws -> Void) {
        do { try body() } catch { self.error = error.localizedDescription }
    }

    func say(_ s: String) {
        notice = s
        Task { try? await Task.sleep(for: .seconds(1.8)); if notice == s { notice = nil } }
    }

    // MARK: Discs and programs

    /// What its clock's to say: seconds since 1970, by the clock on the wall.
    static var wallClock: Double { let now = Date(); return now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now)) }

    /// Opens a file, as a double-click or a drop does.
    func open(_ u: URL) {
        Windows.open(.console)
        self.do {
            if u.pathExtension.lowercased() == Self.stateType { try loadState(u); return }
            if needsAddress(u) { return askAddress(u) }
            _ = try start(u)
        }
    }
    /// A program that doesn't say where in memory it goes.
    private func needsAddress(_ u: URL) -> Bool {
        u.pathExtension.lowercased() == "bin" && FileManager.default.isReadableFile(atPath: u.path) && (try? A2.command("look", ["path": u.path])) == nil
    }
    private func askAddress(_ u: URL) {
        var known = AppSettings.store.dictionary(forKey: "addresses") as? [String: String] ?? [:]
        Platform.ask("Where does “\(u.lastPathComponent)” go?", "It doesn’t say where in memory it belongs. Many programs are at $0803, $2000 or $6000.", known[u.path] ?? "$2000", "Start") { [self] a in
            self.do {
                _ = try start(u, more: ["address": a])
                known[u.path] = a
                AppSettings.store.set(known, forKey: "addresses")
            }
        }
    }

    /// Assembles it, and stops at its first instruction.
    func debug(_ u: URL) {
        Windows.open(.console)
        self.do { _ = try start(u, more: ["stopAtStart": true]) }
        Windows.open(.debugger)
    }

    /// Discs that can't be written where they are have a copy that can.
    private func workingFile(_ u: URL) -> URL {
        let e = u.pathExtension.lowercased()
        let kept = (Self.discTypes + Self.hardDiscTypes).contains(e) && FileManager.default.isWritableFile(atPath: u.path) && !Platform.isOurs(u)
        guard !kept, let r = try? A2.command("look", ["path": u.path]) as? [String: Any], (r["kind"] as? String)?.hasSuffix("disc") == true else { return u }
        // (What's in a ZIP says what the copy is.)
        return AppSettings.folder("Discs").appendingPathComponent(u.deletingPathExtension().lastPathComponent + "." + Self.ending(r["format"]))
    }
    /// The core's name for a disc's format, as its file's called.
    nonisolated static func ending(_ format: Any?) -> String { String((format as? String ?? "DSK").lowercased().prefix(3)) }

    /// Puts a file in and (unless told not to) starts it. Says what it was. Without a drive, it's the first of its sort.
    @discardableResult
    func start(_ u: URL, run: Bool = true, drive: Int? = nil, more: [String: Any] = [:]) throws -> Any {
        let e = u.pathExtension.lowercased()
        guard e != Self.stateType else { try loadState(u); return ["kind": "state", "name": u.lastPathComponent] }
        guard let h = switchOn() else { throw A2Error(error ?? "The Apple II couldn’t start.") }
        let file = workingFile(u)
        let from = file != u && FileManager.default.fileExists(atPath: file.path) ? file : u
        let locked = from == u && !FileManager.default.isReadableFile(atPath: u.path)
        if locked { throw A2Error("“\(u.lastPathComponent)” can’t be read.") }
        let hardware = run ? AppSettings.shared.machine : nil
        var a = more
        (a["path"], a["start"], a["drive"]) = (from.path, run, drive.map { $0 + 1 })
        let asked = a
        // (An editor has its breakpoints to set first, so it's paused before it can run at all.)
        let held = more["paused"] as? Bool ?? false
        let (r, place) = try h.ask { s -> ([String: Any], Int?) in
            // (A state can have changed everything. This does nothing if one hasn't.)
            if let hardware { try s.command("set_machine", hardware) }
            let r = try s.command("open", asked) as? [String: Any] ?? [:]
            if held { h.isPaused = true }
            let n = (r["drive"] as? Int ?? 1) - 1
            let place = switch r["kind"] as? String { case "disc": n & 1; case "hard disc": n | 2; default: nil as Int? }
            if let place { h.setFile(place, file) }
            return (r, place)
        }
        if let place {
            discs[place] = Media(url: u, file: file)
            // The first time a disc's used, it's kept as it was, in case what's written to it is regretted.
            if file == u {
                let b = AppSettings.folder("Original Discs").appendingPathComponent(u.lastPathComponent)
                if !FileManager.default.fileExists(atPath: b.path) { try? FileManager.default.copyItem(at: u, to: b) }
            }
        }
        if run {
            program = u
            GameLibrary.shared.played(u, kind: r["kind"] as? String ?? "")
            if held { sync() } else { resume() }
            if let place, let why = ROMs.shared.whyNoStart(hard: place > 1) { error = why }
        }
        AppSettings.shared.remember(u)
        Platform.noteRecent(u)
        mediaNumber += 1
        debugger.changed()
        return r
    }

    /// Runs a file that's been copied off a disc, which isn't one to remember.
    func run(_ u: URL, named name: String, at address: Int?) {
        guard let h = host else { return }
        self.do {
            var a: JSON = ["path": u.path, "start": true]
            if let address { a["address"] = address }
            let asked = a
            _ = try h.ask { try $0.command("open", asked) }
            resume()
            say("Running \(name)")
        }
    }
    /// Puts something in without starting it, for the next side or the save disc.
    func insert(_ u: URL, drive: Int? = nil) {
        Windows.open(.console)
        self.do { _ = try start(u, run: false, drive: drive); say("Put in \(GameLibrary.shared.title(for: u))") }
    }

    func openFile() { Platform.choose(Self.mediaTypes + [Self.stateType], "Choose a disc, hard disc or program") { [self] u in open(u) } }
    func insertDisc(_ drive: Int) {
        Platform.choose((drive < 2 ? Self.discTypes : Self.hardDiscTypes) + ["zip"], "Choose the disc for \(Self.driveNames[drive])") { [self] u in insert(u, drive: drive) }
    }
    var hasDisc: Bool { discs.contains { $0 != nil } }
    /// What's running after it's been off and on: whatever starts by itself.
    private func startedFromDisc() { program = (discs[2] ?? discs[3] ?? discs[0])?.url }

    /// The other sides of a game that has several, beside this one.
    func otherSides(_ m: Media?) -> [URL] {
        guard let u = m?.url else { return [] }
        let name = { (u: URL) in u.deletingPathExtension().lastPathComponent.replacingOccurrences(of: #"(side|part|disc|disk) ?([a-d]|\d)\b"#, with: "#", options: [.regularExpression, .caseInsensitive]) }
        guard name(u).contains("#") else { return [] }
        let l = (try? FileManager.default.contentsOfDirectory(at: u.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        return l.filter { $0.pathExtension.lowercased() == u.pathExtension.lowercased() && name($0) == name(u) }.sorted { $0.path < $1.path }
    }

    func ejectDisc(_ drive: Int) {
        guard let h = host else { return }
        self.do {
            _ = try h.ask { s in _ = try s.command("disc", ["drive": drive + 1, "do": "eject"]); h.setFile(drive, nil) }
            discs[drive] = nil
            mediaNumber += 1
        }
    }
    /// An agent's taking out what's there, or putting something else in its place: which isn't to be written over the user's file.
    func forget(_ drive: Int) { if discs.indices.contains(drive) { discs[drive] = nil; mediaNumber += 1 } }

    /// A new disc, laid out for files, in a file. What sort goes by its name.
    func newDisc(_ drive: Int) {
        let hard = drive >= 2
        Platform.save(as: hard ? "My Hard Disc.hdv" : "My Disc.dsk", types: hard ? ["hdv"] : ["dsk", "po", "nib", "woz"],
                      hard ? "Where the new hard disc’s kept. It’s 10 megabytes, laid out for ProDOS." : "Where the new disc’s kept. A .po’s laid out for ProDOS, and the others for DOS 3.3. Neither has the system itself on it.") { [self] u in
            self.do {
                // (ProDOS's names begin with a letter.)
                let name = u.deletingPathExtension().lastPathComponent, letter = name.first.map { $0.isASCII && $0.isLetter } ?? false
                try A2.command("new_disc", ["path": u.path, "format": u.pathExtension, "name": letter ? name : "DISC." + name, "now": Int(Self.wallClock)])
                _ = try start(u, run: false, drive: drive)
                say("A new disc’s in \(Self.driveNames[drive].lowercased())")
            }
        }
    }

    /// Gives the computer its mouse back.
    func releaseMouse() {
        #if os(Linux)
        ConsoleWindow.capture(false)
        #else
        func free(_ v: NSView) { (v as? ScreenMTKView)?.isCaptured = false; v.subviews.forEach(free) }
        for w in NSApp.windows { w.contentView.map(free) }
        #endif
        InputCenter.shared.releaseKeys()
    }
    /// CONTROL and RESET.
    func reset() { host?.send { _ = try? $0.command("reset") }; resume(); say("Reset") }
    func powerCycle() {
        let basic = !hasDisc
        host?.send { _ = try? $0.command("power_cycle", ["basic": basic]) }
        startedFromDisc()
        resume()
        say("Off and on again")
    }

    // MARK: Text

    /// Types what's on the clipboard.
    func paste() {
        Platform.readText { [self] s in if !s.isEmpty { type(s) } }
    }
    func type(_ s: String) { host?.send { _ = try? $0.command("type", ["text": s]) } }
    func stopTyping() { host?.send { _ = try? $0.command("stop_typing") } }
    /// Copies the words on the screen.
    func copyText() {
        guard let h = host, let t = try? h.ask({ $0.object("screen_text")["text"] as? String ?? "" }) else { return }
        Platform.copy(t)
        say("Copied the text")
    }

    // MARK: Running

    func togglePause() { if paused { resume() } else { pause() } }
    func pause() { host?.isPaused = true; paused = true; debugger.changed() }
    func resume() {
        paused = false
        stopReason = nil
        host?.isPaused = false
        debugger.changed()
    }
    func toggleSpeed() { fullSpeed.toggle(); host?.isUnlimited = fullSpeed }
    /// Debuggers attached from outside, which show where it stopped themselves.
    @ObservationIgnored var debuggers = 0
    private func stopped(_ r: [String: Any], byAgent: Bool) {
        paused = true
        stopReason = r["text"] as? String ?? "Stopped"
        stopNumber += 1
        debugger.changed(follow: true)
        if r["kind"] as? String == "breakpoint", !byAgent, debuggers == 0 { Windows.open(.debugger) }
    }
    /// It was stopped or set going by someone else (an agent).
    func sync() {
        paused = host?.isPaused ?? false
        if !paused { stopReason = nil }
        mediaNumber += 1
        debugger.changed(follow: paused)
    }

    func background(_ away: Bool) {
        guard AppSettings.shared.pauseInBackground, isOn else { return }
        if away, !paused { pausedByBackground = true; pause() } else if !away, pausedByBackground { pausedByBackground = false; resume() }
    }

    func rewind(_ seconds: Double) {
        guard let h = host else { return }
        self.do { _ = try h.ask { try $0.command("rewind", ["seconds": seconds]) }; say("Back \(Int(seconds)) second\(seconds == 1 ? "" : "s")"); debugger.changed(follow: true) }
    }

    // MARK: States

    private static func key(_ u: URL?) -> String { u?.deletingPathExtension().lastPathComponent ?? "BASIC" }
    private func stateFolder(_ key: String) -> URL { AppSettings.folder("States/\(key)") }
    /// The machine, and what's on its discs now: the core's own state hasn't got them.
    private func saveState(_ u: URL) throws {
        guard let h = host else { return }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let (state, kept) = try h.ask { s -> (Data, [(JSON, Data)?]) in
            (s.saveState(), try (1...4).map { d in
                let i = s.object("disc", ["drive": d])
                guard i["kind"] != nil else { return nil }
                try s.command("disc", ["drive": d, "do": "save", "path": scratch.path])
                return (["format": Self.ending(i["format"]), "protected": i["protected"] ?? false], try Data(contentsOf: scratch))
            })
        }
        var all = state
        let about = zip(kept, discs).map { k, m -> JSON in
            guard let k else { return [:] }
            all.append(k.1)
            return k.0.merging(["path": m?.url.path ?? "", "file": m?.file.path ?? "", "size": k.1.count]) { a, _ in a }
        }
        let info: JSON = ["program": program?.path ?? "", "discs": about, "title": title, "date": Date().timeIntervalSince1970,
                          "picture": h.published.picture.monitor?.png?.base64EncodedString() ?? "", "state": state.count]
        // A line of JSON about it, then the state and the discs.
        var d = try JSONSerialization.data(withJSONObject: info)
        d.append(0x0A)
        d.append(try (all as NSData).compressed(using: .lz4) as Data)
        try d.write(to: u, options: .atomic)
    }

    private func loadState(_ u: URL) throws {
        var d = try Data(contentsOf: u)
        // (The tools' own have only the machine in them.)
        var info: JSON = [:]
        if d.first == UInt8(ascii: "{"), let nl = d.firstIndex(of: 0x0A) {
            info = try JSONSerialization.jsonObject(with: d[..<nl]) as? JSON ?? [:]
            d = try (Data(d[(nl + 1)...]) as NSData).decompressed(using: .lz4) as Data
        }
        let size = info["state"] as? Int ?? d.count
        guard size > 0, d.count >= size else { throw A2Error("That state’s damaged.") }
        guard let h = switchOn() else { return }
        let state = Data(d.prefix(size))
        // What was in each drive, as it was: in a file of its own to be read from, and then belonging to the one it had.
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        var put: [(drive: Int, from: URL, media: Media, locked: Bool)] = [], at = size
        for (i, k) in (info["discs"] as? [JSON] ?? []).prefix(4).enumerated() {
            guard let n = k["size"] as? Int, let format = k["format"] as? String else { continue }
            guard n > 0, n <= d.count - at else { throw A2Error("That state’s damaged.") }
            let from = scratch.appendingPathComponent("\(i).\(format)")
            try Data(d[(d.startIndex + at)..<(d.startIndex + at + n)]).write(to: from)
            at += n
            let path = k["path"] as? String ?? "", file = URL(fileURLWithPath: k["file"] as? String ?? "")
            // (Its file might have gone, and then a new one's made when it's written to.)
            let there = FileManager.default.fileExists(atPath: file.path) && !Platform.isOurs(file)
            let name = path.isEmpty ? "Disc \(i + 1)" : URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            let to = there ? file : AppSettings.folder("Discs").appendingPathComponent(name + "." + format)
            put.append((i, from, Media(url: path.isEmpty ? to : URL(fileURLWithPath: path), file: to), k["protected"] as? Bool ?? false))
        }
        let hasDiscs = info["discs"] != nil, before = try h.ask { $0.saveState() }, all = put
        try h.ask { s in
            // (It says if it can't be, before anything's been taken out.)
            try s.loadState(state)
            guard hasDiscs else { return }
            do {
                for i in 0..<4 { try s.command("disc", ["drive": i + 1, "do": "eject"]); h.setFile(i, nil) }
                for p in all { try s.command("open", ["path": p.from.path, "drive": p.drive + 1, "start": false, "protected": p.locked]); h.setFile(p.drive, p.media.file) }
                try s.loadState(state)
            } catch { try? s.loadState(before); throw error }
        }
        if hasDiscs { discs = (0..<4).map { i in put.first { $0.drive == i }?.media } }
        if let p = info["program"] as? String { program = p.isEmpty ? nil : URL(fileURLWithPath: p) }
        mediaNumber += 1
        debugger.changed(follow: true)
    }

    func quickURL(_ slot: Int) -> URL { stateFolder(Self.key(program)).appendingPathComponent("Quick \(slot).\(Self.stateType)") }
    func quickSave(_ slot: Int = 1) { self.do { try saveState(quickURL(slot)); say("Saved\(slot > 1 ? " in slot \(slot)" : "")") } }
    func quickLoad(_ slot: Int = 1) {
        guard FileManager.default.fileExists(atPath: quickURL(slot).path) else { return say("Nothing’s been saved\(slot > 1 ? " in slot \(slot)" : "") yet") }
        self.do { try loadState(quickURL(slot)); say("Loaded") }
    }
    func saveStateAs() {
        guard host != nil else { return }
        Platform.save(as: "\(title).\(Self.stateType)") { [self] u in self.do { try saveState(u) } }
    }
    func loadStateFrom() { Platform.choose([Self.stateType], "Choose a state") { [self] u in open(u) } }

    // MARK: Pictures and movies

    private func newFile(_ kind: String, _ ext: String) -> URL {
        let f = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted)).replacingOccurrences(of: "T", with: " at ")
        let folder = AppSettings.isSelfTest ? AppSettings.folder : URL.picturesDirectory.appendingPathComponent("MacApple2")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("\(title.replacingOccurrences(of: "/", with: "-")) \(kind) \(f).\(ext)")
    }
    func screenshot() {
        guard let png = host?.published.picture.monitor?.png else { return }
        let u = newFile("Screenshot", "png")
        self.do { try png.write(to: u); say("Saved to Pictures ▸ MacApple2") }
    }
    func copyScreenshot() {
        guard let i = host?.published.picture.monitor else { return }
        Platform.copy(i)
        say("Copied")
    }
    func toggleRecording() {
        if let r = recorder {
            host?.setRecorder(nil)
            (recorder, recording) = (nil, nil)
            Task { do { try await r.finish(); say("Saved to Pictures ▸ MacApple2") } catch { self.error = error.localizedDescription } }
        } else {
            self.do {
                guard let p = host?.published else { return }
                let r = try VideoRecorder(url: newFile("Movie", "mp4"), like: p.picture, hz: p.hz)
                (recorder, recording) = (r, r.url)
                host?.setRecorder(r)
            }
        }
    }
}

/// The app's windows, opened from anywhere.
@MainActor
enum Windows {
    enum ID: String, CaseIterable {
        case welcome, console, library, disc, hardware, roms, printer, basic, debugger, graphics, agentSetup = "mcp-setup", agentLog = "mcp-log", whatsNew = "whats-new"
    }
    #if os(macOS)
    static var action: OpenWindowAction?
    static var dismiss: DismissWindowAction?
    static func adopt(_ open: OpenWindowAction, _ dismiss: DismissWindowAction) {
        let first = action == nil
        (action, self.dismiss) = (open, dismiss)
        if first { Task { AppDelegate.ready() } }
    }
    static func open(_ id: ID) {
        action?(id: id.rawValue)
        NSApp.activate()
    }
    #endif
}
