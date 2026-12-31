import A2Kit
import CGtk
import Foundation

/// Memory as the video would draw it: find the letters, shapes and pictures in a game.
@MainActor
final class GraphicsWindow {
    private typealias Kind = MemoryPicture.Kind
    private var m: Machine { .shared }
    private var what = MemoryPicture()
    private var image: CGImage?
    private var over: String? { didSet { if over != oldValue { under.text = over ?? "—" } } }
    private var settling = false

    private let picture = DotView(), under = Label("—", style: "numeric")
    private lazy var field = EntryRow("Address", text: "$0400")
    private lazy var kindRow = ComboRow("Show", items: Kind.allCases.map(\.rawValue), selected: 0) { [unowned self] in if !settling { choose(Kind.allCases[$0]) } }
    private lazy var colourRow = SwitchRow("In colour") { [unowned self] in if !settling { what.colour = $0 } }
    private lazy var acrossRow = SpinRow("Across", value: 16, range: 1...64) { [unowned self] in if !settling { what.across = Int($0) } }
    private lazy var downRow = SpinRow("Down", value: 16, range: 1...64) { [unowned self] in if !settling { what.down = Int($0) } }
    private lazy var bytesRow = SpinRow("Bytes wide", value: 2, range: 1...40) { [unowned self] in if !settling { what.bytes = Int($0) } }
    private lazy var linesRow = SpinRow("Lines tall", value: 16, range: 1...192) { [unowned self] in if !settling { what.lines = Int($0) } }

    static func make() -> Window {
        let g = GraphicsWindow(), w = g.window()
        w.keep(g)
        return w
    }

    private func window() -> Window {
        picture.zoom = 3
        picture.area.accessibleLabel("Memory as a picture").align(horizontal: GTK_ALIGN_START, vertical: GTK_ALIGN_START).margin(16)
        let spot = { [unowned self] (x: Double, y: Double) in picture.dot(x, y).flatMap { what.address(x: $0.x, y: $0.y) }.map { "$" + hex4($0) } }
        let motion = MotionController()
        motion.onMotion { [unowned self] x, y in over = spot(x, y) }
        motion.onLeave { [unowned self] in over = nil }
        picture.area.add(motion)
        picture.area.onClick { _, x, y in if let a = spot(x, y) { Clipboard.setText(a) } }

        adw_entry_row_set_show_apply_button(cast(field.widget), 1)
        field.object.on("apply") { [unowned self] in go() }
        field.object.on("entry-activated") { [unowned self] in go() }
        let zoom = Scale(value: 3, range: 1...8, step: 0.25) { [unowned self] in picture.zoom = $0 }.drawValue(false).expand(horizontal: true).accessibleLabel("Zoom")
        let settings = PreferencesPage {
            PreferencesGroup {
                kindRow
                ActionRow("").suffix(Button("What’s on the Screen") { [unowned self] in choose(nil) }.align(vertical: GTK_ALIGN_CENTER))
            }
            PreferencesGroup {
                field
                ActionRow("By a page").suffix(Box(.horizontal, spacing: 6) {
                    Button(icon: "go-previous-symbolic") { [unowned self] in move(-what.page) }.tooltip("Back a page")
                    Button(icon: "go-next-symbolic") { [unowned self] in move(what.page) }.tooltip("On a page")
                }.align(vertical: GTK_ALIGN_CENTER))
                ActionRow("By one").suffix(Box(.horizontal, spacing: 6) {
                    Button(icon: "list-remove-symbolic") { [unowned self] in move(-what.one) }.tooltip("Back one")
                    Button(icon: "list-add-symbolic") { [unowned self] in move(what.one) }.tooltip("On one")
                }.align(vertical: GTK_ALIGN_CENTER))
            }
            PreferencesGroup { colourRow; bytesRow; linesRow; acrossRow; downRow }
            PreferencesGroup { ActionRow("Zoom").suffix(zoom.size(width: 170)); ActionRow("Under the pointer").suffix(under) }
        }.size(width: 350)
        let split = Paned(.horizontal, start: ScrolledWindow(picture.area).expand().style("dark-view"), end: settings, position: 760).resizes(start: true, end: false).expand()
        let copy = Button(icon: "edit-copy-symbolic") { [unowned self] in if let image { Platform.copy(image) } }.tooltip("Copy the picture")
        let w = toolWindow("Graphics", 1110, 740, header: HeaderBar(title: WindowTitle("Graphics")).end(copy), split)
        w.minimumSize(width: 780, height: 460)
        w.track { [unowned self] in split.isEnabled = m.isOn }
        poll(split, { 100 }, { [unowned self] in let p = what; return { p.image($0) } }) { [unowned self] i in if let i { image = i; picture.show(i) } }
        w.track { [unowned self] in _ = m.timesOn; MainLoop.after(0) { [weak self] in self?.choose(nil) } }
        return w
    }

    private func move(_ n: Int) { put(UInt32(clamping: max(0, Int(what.address) + n))) }
    private func put(_ a: UInt32) { what.address = a; field.text = "$" + hex4(a) }
    private func go() {
        let e = field.text
        Task { if let v = try? await m.host?.answer({ u32($0.object("evaluate", ["expression": e])["value"]) }) { what.address = v } }
    }
    /// Goes to where the video finds such things now. With nothing said, whatever it's showing.
    private func choose(_ wanted: MemoryPicture.Kind?) {
        Task { @MainActor in
            guard let p = try? await m.host?.answer({ MemoryPicture.now($0, wanted) }) else { return }
            settling = true
            what = p
            put(p.address)
            picture.shape = p.kind.shape
            (kindRow.selected, colourRow.isOn, acrossRow.value, downRow.value, bytesRow.value, linesRow.value) = (Kind.allCases.firstIndex(of: p.kind)!, p.colour, Double(p.across), Double(p.down), Double(p.bytes), Double(p.lines))
            colourRow.isVisible = p.kind.canColour
            for r in [acrossRow, downRow] { r.isVisible = !p.kind.isScreen }
            for r in [bytesRow, linesRow] { r.isVisible = p.kind == .shapes }
            settling = false
        }
    }
}
