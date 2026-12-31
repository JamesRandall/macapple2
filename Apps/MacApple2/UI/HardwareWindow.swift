import A2Kit
import SwiftUI

/// Which Apple II it is, and what's plugged into it.
struct HardwareView: View {
    @State private var s = AppSettings.shared
    @State private var machine = Machine.shared
    @State private var needsROM = false

    var body: some View {
        let _ = s.romsNumber
        Form {
            Section {
                Picker(selection: Binding(get: { s.model }, set: { choose($0) })) { ForEach(Model.allCases) { Text($0.name).tag($0) } } label: { Text("Model"); Text(s.model.detail) }
                Picker(selection: change($s.pal)) { Text("NTSC, 60 frames a second").tag(false); Text("PAL, 50 frames a second").tag(true) } label: { Text("Video"); Text("Europe’s ran a little slower, at 50 frames a second.") }
                LabeledContent { Button("Choose…") { Windows.open(.roms) } } label: { Text("ROMs"); Text("BASIC and Monitor: \(ROMs.shared.summary(.machine))") }
            } footer: { Text("Any change to the machine or its slots switches the Apple II off and on again.").foregroundStyle(.secondary) }
            Section {
                Toggle(isOn: change($s.printer)) { Text("Printer"); Text("In slot 1, and its paper comes out in the Print Centre: PR#1, and PR#0 to stop.") }
                Toggle(isOn: change($s.mouseCard)) { Text("Mouse"); Text("A mouse card, in slot 2." + (ROMs.has("mouse") ? "" : " It hasn’t a ROM yet, so programs won’t find it.") + (s.mouse == .mouse ? "" : " Choose below that the Mac’s mouse works it.")) }
                Toggle(isOn: change($s.mockingboard)) { Text("Mockingboard"); Text("In slot 4: six more voices, in stereo, for the games and music that know of it.") }
                Toggle(isOn: change($s.clock)) { Text("Clock"); Text("In slot 5, so that ProDOS knows the date and time.") }
            } header: { Text("In the Slots") } footer: { Text("There are always two disc drives in slot 6, and slot 7’s for hard discs.").foregroundStyle(.secondary) }
            Section {
                Picker("Monitor", selection: Binding(get: { s.monitor }, set: { s.monitor = $0; machine.optionsChanged() })) { ForEach(Monitor.allCases) { Text($0.name).tag($0) } }
                Picker(selection: Binding(get: { s.mouse }, set: { s.mouse = $0; machine.releaseMouse() })) { ForEach(MouseMode.allCases) { Text($0.name).tag($0) } } label: { Text("The Mac’s mouse is"); Text("For the mouse, click the picture to give it to the Apple II, and ⌃⌘M takes it back.") }
            }
        }
        .formStyle(.grouped).frame(width: 540).fixedSize(horizontal: false, vertical: true)
        .alert("The first Apple II needs a ROM of yours", isPresented: $needsROM) { Button("OK") {} } message: { Text("MacApple2 hasn’t a free one with Integer BASIC. Add your own in the ROMs window, and choose it again.") }
    }

    private func choose(_ m: Model) {
        guard ROMs.shared.canBe(m) else { return needsROM = true }
        s.model = m
        machine.hardwareChanged()
    }
    private func change<T>(_ b: Binding<T>) -> Binding<T> { Binding(get: { b.wrappedValue }, set: { b.wrappedValue = $0; Machine.shared.hardwareChanged() }) }
}
