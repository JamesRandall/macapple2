import A2Kit
import SwiftUI

/// Memory as the video would draw it: find the letters, shapes and pictures in a game.
struct GraphicsView: View {
    @State private var machine = Machine.shared
    @State private var what = MemoryPicture()
    @State private var field = "$0400"
    @State private var zoom = 3.0
    @State private var image: CGImage?
    @State private var over: String?

    var body: some View {
        HSplitView {
            ScrollView([.horizontal, .vertical]) {
                if let image {
                    let dot = CGSize(width: zoom * what.kind.shape, height: zoom)
                    Image(decorative: image, scale: 1).resizable().interpolation(.none)
                        .frame(width: Double(image.width) * dot.width, height: Double(image.height) * dot.height)
                        .onContinuousHover { p in
                            guard case .active(let at) = p, at.x >= 0, at.y >= 0 else { return over = nil }
                            let x = Int(at.x / dot.width), y = Int(at.y / dot.height)
                            over = x < image.width && y < image.height ? what.address(x: x, y: y).map { "$" + hex4($0) } : nil
                        }
                        .onTapGesture { if let over { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(over, forType: .string) } }
                        .padding(16)
                        .accessibilityLabel("Memory from \(field) as a picture")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.12))
            Form {
                Section {
                    Picker("Show", selection: Binding(get: { what.kind }, set: { choose($0) })) { ForEach(MemoryPicture.Kind.allCases) { Text($0.rawValue).tag($0) } }
                    Button("What’s on the Screen") { choose(nil) }
                }
                Section {
                    TextField("Address", text: $field).onSubmit { go() }
                    HStack { Text("By a page"); Spacer(); Button("◀︎") { move(-what.page) }; Button("▶︎") { move(what.page) } }
                    HStack { Text("By one"); Spacer(); Button("−") { move(-what.one) }; Button("+") { move(what.one) } }
                }
                Section {
                    if what.kind.canColour { Toggle("In colour", isOn: $what.colour) }
                    if what.kind == .shapes {
                        Stepper("Bytes wide: \(what.bytes)", value: $what.bytes, in: 1...40)
                        Stepper("Lines tall: \(what.lines)", value: $what.lines, in: 1...192)
                    }
                    if !what.kind.isScreen {
                        Stepper("Across: \(what.across)", value: $what.across, in: 1...64)
                        Stepper("Down: \(what.down)", value: $what.down, in: 1...64)
                    }
                }
                Section { Slider(value: $zoom, in: 1...8) { Text("Zoom") }; LabeledContent("Under the pointer", value: over ?? "—") }
            }
            .formStyle(.grouped).frame(minWidth: 270, idealWidth: 290, maxWidth: 330)
        }
        .frame(minWidth: 740, minHeight: 460)
        .navigationTitle("Graphics")
        .toolbar { Button { if let image { Platform.copy(image) } } label: { Label("Copy", systemImage: "doc.on.doc") }.help("Copy the picture") }
        .disabled(!machine.isOn)
        .task(id: machine.timesOn) { choose(nil); while !Task.isCancelled { await draw(); try? await Task.sleep(for: .milliseconds(100)) } }
    }

    private func move(_ n: Int) { put(UInt32(clamping: max(0, Int(what.address) + n))) }
    private func put(_ a: UInt32) { what.address = a; field = "$" + hex4(a) }
    private func go() {
        let e = field
        Task { if let v = try? await machine.host?.answer({ u32($0.object("evaluate", ["expression": e])["value"]) }) { what.address = v } }
    }
    /// Goes to where the video finds such things now. With nothing said, whatever it's showing.
    private func choose(_ wanted: MemoryPicture.Kind?) {
        Task {
            guard let p = try? await machine.host?.answer({ MemoryPicture.now($0, wanted) }) else { return }
            what = p
            put(p.address)
        }
    }
    private func draw() async {
        let p = what
        guard let i = try? await machine.host?.answer({ p.image($0) }), !Task.isCancelled else { return }
        image = i
    }
}
