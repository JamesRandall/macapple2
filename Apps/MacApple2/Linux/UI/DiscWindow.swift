import A2Kit
import CGtk
import Foundation

/// What's on the discs: files to look at, copy out, and add.
@MainActor
final class DiscWindow {
    private struct File: Sendable, Equatable { var name: String, kind: String, blocks: Int, size: Int, load: Int?, readOnly: Bool }
    private struct Info: Sendable { var title: String?, system: String?, format: String?, free: Int?, size: Int?, tracks = 0, protected = false }
    private var m: Machine { .shared }
    private var drive = 0, files: [File] = [], info = Info()

    private let table = Table(), title = WindowTitle("Discs"), views = Stack(), line = Label("", style: "dim-label").xalign(0).ellipsize(), none = StatusPage(title: "No files").compact()
    private let empty = StatusPage(icon: "media-floppy-symbolic", title: "Drive 1’s empty")
    private let run = Button(icon: "media-playback-start-symbolic").tooltip("Run this file on the Apple II"), copy = Button(icon: "document-save-symbolic").tooltip("Save a copy of this file"), eject = Button(icon: "media-eject-symbolic").tooltip("Take the disc out")
    private lazy var protected = CheckButton("Write-protected") { [unowned self] in if $0 != info.protected { _ = ask("protect", ["on": $0]) } }

    /// The one that's open, for the self-test: which drops files on it, and runs one.
    private static weak var current: DiscWindow?
    static func drop(_ l: [URL]) -> Bool { current?.drop(l) ?? false }
    static func run(_ name: String) -> Bool {
        guard let d = current, let f = d.files.first(where: { $0.name == name }) else { return false }
        d.run(f)
        return true
    }

    static func make() -> Window {
        let d = DiscWindow(), w = d.window()
        w.keep(d)
        current = d
        return w
    }
    /// (DOS's letters, and ProDOS's.)
    static let kinds = ["T": "Text", "I": "Integer BASIC", "A": "BASIC", "B": "Binary", "R": "Relocatable", "TXT": "Text", "BAS": "BASIC", "INT": "Integer BASIC", "BIN": "Binary", "SYS": "System", "DIR": "Folder", "AWP": "AppleWorks words", "ASP": "AppleWorks sheet", "ADB": "AppleWorks data"]
    private var chosen: [File] { table.selectedRows.sorted().filter(files.indices.contains).map { files[$0] } }

    private func window() -> Window {
        table.column("Name", expand: true) { [unowned self] in files[$0].name }
        table.column("Kind", width: 130) { [unowned self] in Self.kinds[files[$0].kind] ?? files[$0].kind }
        table.column("Blocks", width: 64, alignRight: true) { [unowned self] in "\(files[$0].blocks)" }
        table.column("Bytes", width: 70, alignRight: true) { [unowned self] in "\(files[$0].size)" }
        table.column("Loads at", width: 84, monospace: true) { [unowned self] in files[$0].load.map { String(format: "$%04X", $0) } ?? "" }
        table.onSelectionChanged { [unowned self] _ in buttons() }
        table.onActivate { [unowned self] in read(files[$0]) }
        table.onContextClick { [unowned self] x, y in
            guard let f = chosen.first else { return }
            contextMenu(table, x, y, (Self.programs.contains(f.kind) ? [("Run on the Apple II", { self.run(f) })] : []) + [("Read It", { self.read(f) }), ("Copy to the Computer…", { self.extract(f) }), ("", nil), ("Delete", { _ = self.ask("delete", ["file": f.name]) })])
        }
        let put = Box(.horizontal, spacing: 8) {
            Button("Put In a Disc…") { [unowned self] in m.insertDisc(drive) }.style("pill")
            Button("New Disc…") { [unowned self] in m.newDisc(drive) }.style("pill")
        }.align(horizontal: GTK_ALIGN_CENTER)
        adw_status_page_set_child(empty.opaque, put.widget)
        views.add(empty, name: "empty").add(Box(.vertical) {
            Overlay(ScrolledWindow(table).expand()) { none }
            Separator()
            Box(.horizontal, spacing: 12) { line.expand(horizontal: true); protected }.margin(10)
        }, name: "files")
        run.onClicked { [unowned self] in if let f = chosen.first { run(f) } }
        copy.onClicked { [unowned self] in extract(chosen) }
        eject.onClicked { [unowned self] in m.ejectDisc(drive) }
        let which = ToggleGroup(["Drive 1", "Drive 2", "Hard 1", "Hard 2"]) { [unowned self] in drive = $0; load() }
        let w = toolWindow("Discs", 720, 480, header: HeaderBar(title: title).start(which).end(eject).end(copy).end(run), views)
        w.minimumSize(width: 640, height: 400)
        w.track { [unowned self] in
            _ = (m.mediaNumber, m.isOn, m.discs)
            load()
        }
        views.onDropFiles { [unowned self] u, _, _ in drop(u) }
        return w
    }
    private func buttons() {
        let n = chosen.count
        run.isEnabled = n == 1 && Self.programs.contains(chosen[0].kind)
        copy.isEnabled = n > 0
        eject.isEnabled = m.discs[drive] != nil
    }

    private func load() {
        let d = drive
        views.visible = m.discs[d] == nil ? "empty" : "files"
        empty.title = "\(Machine.driveNames[d])’s empty"
        empty.detail = m.isOn ? "Drag a disc image here, or start with a new disc." : "Switch the Apple II on first."
        empty.isEnabled = m.isOn
        Task { @MainActor in
            let r = try? await m.host?.answer { s -> ([File], Info) in
                let v = s.object("disc", ["drive": d + 1])
                return ((v["files"] as? [JSON] ?? []).map {
                    File(name: $0["name"] as? String ?? "", kind: $0["kind"] as? String ?? "", blocks: $0["blocks"] as? Int ?? 0, size: $0["size"] as? Int ?? 0, load: $0["load"] as? Int, readOnly: $0["readOnly"] as? Bool ?? false)
                }, Info(title: v["title"] as? String, system: v["system"] as? String, format: v["format"] as? String, free: v["free"] as? Int, size: v["size"] as? Int, tracks: v["tracks"] as? Int ?? 0, protected: v["protected"] as? Bool ?? false))
            }
            guard d == drive else { return }
            let old = files
            (files, info) = r ?? ([], Info())
            if files != old { table.reload(count: files.count) }
            none.isVisible = files.isEmpty
            none.detail = "Drag files here to put them on it. (Many games’ discs haven’t got files, and only start.)"
            title.subtitle = [m.discs[d]?.title, info.title.map { "“\($0)”" }].compactMap(\.self).joined(separator: " · ")
            line.text = [info.format, info.system, info.free.map { "\($0) \(info.system == "ProDOS" ? "blocks" : "sectors") free" }, info.size.map { "\($0)K" } ?? "\(info.tracks) tracks"].compactMap(\.self).joined(separator: " · ")
            protected.isOn = info.protected
            buttons()
        }
    }
    private func ask(_ what: String, _ a: JSON = [:]) -> Any? {
        do {
            guard let h = m.host else { return nil }
            let d = drive
            let r = try h.ask { try $0.command("disc", a.merging(["do": what, "drive": d + 1]) { x, _ in x }) }
            load()
            return r
        } catch { Ask.tell("Discs", error.localizedDescription); load(); return nil }
    }
    private static let programs: Set = ["A", "B", "BAS", "BIN", "SYS"]
    /// By the disc's own system, if that's what's running. If not (and there might be none on the disc) it's put straight into memory, as if it were a file of the computer's.
    private func run(_ f: File) {
        let slot = drive < 2 ? 6 : 7, unit = (drive & 1) + 1, prodos = info.system == "ProDOS"
        // (Either leaves a jump at $3D0.)
        if let h = m.host, (try? h.ask { $0.peek(0x3D0, 1).first == 0x4C && $0.object("listing")["current"] as? Int ?? 0 == 0 }) == true, m.program == m.discs[drive]?.url {
            m.type(prodos ? "-/\(info.title ?? "")/\(f.name)\n" : "\(f.kind == "A" ? "RUN" : "BRUN") \(f.name),S\(slot),D\(unit)\n")
            return Windows.open(.console)
        }
        let basic = f.kind == "A" || f.kind == "BAS", u = FileManager.default.temporaryDirectory.appendingPathComponent("MacApple2-\(UUID().uuidString).\(basic ? "bas" : f.kind == "SYS" ? "sys" : "bin")")
        defer { try? FileManager.default.removeItem(at: u) }
        guard ask("extract", ["file": f.name, "to": u.path]) != nil else { return }
        m.run(u, named: f.name, at: basic ? nil : f.load)
        Windows.open(.console)
    }
    private func read(_ f: File) {
        if let r = ask("extract", ["file": f.name, "text": true]) as? JSON { TextDialog.show(f.name, r["text"] as? String ?? "", over: Windows.existing(.disc)) }
    }
    private func extract(_ f: File) { Platform.save(as: f.name) { [self] u in _ = ask("extract", ["file": f.name, "to": u.path]) } }
    /// One after another.
    private func extract(_ l: [File]) {
        guard let f = l.first else { return }
        FileDialogs.save(FileKind(), suggestedName: f.name, title: nil) { [self] u in
            if let u { _ = ask("extract", ["file": f.name, "to": u.path]) }
            extract(Array(l.dropFirst()))
        }
    }
    private func drop(_ urls: [URL]) -> Bool {
        for u in urls {
            if (Machine.discTypes + Machine.hardDiscTypes).contains(u.pathExtension.lowercased()) { m.insert(u, drive: drive) } else if m.discs[drive] != nil {
                _ = ask("add", ["from": u.path])
            } else { return false }
        }
        return true
    }
}

/// A file, to read.
@MainActor
enum TextDialog {
    static func show(_ title: String, _ text: String, over w: Window?) {
        let t = TextView(text: text, monospace: true).margins(10), copy = Button("Copy") { Clipboard.setText(text) }
        let d = Dialog(title: title, content: ToolbarView(content: ScrolledWindow(t).expand().style("view")).top(HeaderBar().start(copy)), width: 640, height: 480)
        d.present(over: w)
    }
}
